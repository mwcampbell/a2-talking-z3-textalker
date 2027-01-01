#!/usr/bin/env python3
"""Check the disk writing code in a 65C02 emulator: that each nibble comes exactly 32 cycles
after the last, or 40 for a sync nibble; and that what it writes is right.  Needs py65
(pip install py65).  usage: check_write.py"""
import pathlib, random, re, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import build
from py65.devices.mpu65c02 import MPU

NIBBLES = [n for n in range(0x96, 256) if n & 127 & n << 1
           and not (lambda z: z & z - 1)(~(n | n << 1) & 0x7E)]


def symbols(listing):
    """Addresses of the labels in the listing."""
    out = {}
    for l in listing.read_text().split("\n"):
        m = re.match(r"([0-9A-F]{6})  \d+ [0-9A-Fx ]{13} (\w+):", l)
        if m:
            out.setdefault(m[2], int(m[1], 16))
    return out


class Disk:
    """Memory that records when nibbles are written to slot 6."""
    def __init__(self, parts):
        self.ram = bytearray(65536)
        for addr, data in parts:
            self.ram[addr:addr + len(data)] = data
        self.log, self.cpu, self.read = [], None, iter(())

    def __getitem__(self, a):
        if isinstance(a, slice):
            return self.ram[a]
        if a == 0xC0EC:
            return next(self.read, 0x80)
        if a & 0xFF00 == 0xC000:
            return 0
        return self.ram[a]

    def __setitem__(self, a, v):
        if a in (0xC0ED, 0xC0EF):
            self.log.append((self.cpu.processorCycles, v, self.cpu.pc))
        elif a & 0xFF00 != 0xC000:
            self.ram[a] = v


def call(disk, addr, x=0x60, a=0, stop=None):
    cpu = MPU(memory=disk)
    disk.cpu = cpu
    cpu.sp, cpu.pc, cpu.x, cpu.a = 0xFD, addr, x, a
    disk.ram[0x1FE:0x200] = bytes([0xFF, 0x02])
    while cpu.pc not in (0x300, stop):
        if disk.ram[cpu.pc] == 0x80:    # BRA takes 3 cycles, but py65 says 2
            cpu.processorCycles += 1
        cpu.step()
        assert cpu.processorCycles < 5_000_000, "runs forever"
    return cpu


def check_timing(log, what):
    bad = 0
    for (t0, v0, _), (t1, v1, pc) in zip(log, log[1:]):
        ok = (32, 40) if v0 == 0xFF else (32,)
        if t1 - t0 not in ok:
            bad += 1
            print(f"{what}: {t1 - t0} cycles from {v0:02X} to {v1:02X}, before ${pc:04X}")
    assert not bad, f"{what}: {bad} of {len(log)} are wrong"


def decode(nibs):
    """The 256 bytes in 343 nibbles."""
    vals, prev = [], 0
    for n in nibs:
        prev ^= NIBBLES.index(n)
        vals.append(prev)
    assert vals[342] == 0, "wrong checksum"
    vals = [v for v in vals]
    flip = lambda b: (b & 1) << 1 | b >> 1
    return bytes(vals[86 + i] << 2 | flip(vals[i % 86] >> i // 86 * 2 & 3) for i in range(256))


def main():
    assert len(NIBBLES) == 64
    with tempfile.TemporaryDirectory() as tmp:
        listing = pathlib.Path(tmp, "game.lst")
        boot, program, *_ = build.assemble("game.s", listing)
        sym = symbols(listing)
    d = Disk([boot, program])
    slot, temp = 0x11, 0x14
    d.ram[slot] = 0x60
    call(d, sym["mktabs"])
    r = random.Random(1)
    for what, data in ("random", r.randbytes(256)), ("zeros", bytes(256)), ("ones", b"\xff" * 256):
        d.ram[0x6000:0x6100] = data
        call(d, sym["encode"], a=0x60)
        d.log = []
        call(d, sym["wrdata"])
        check_timing(d.log, "data")
        nibs = bytes(v for _, v, _ in d.log)
        at = nibs.index(b"\xd5\xaa\xad")
        assert nibs[:at].count(0xFF) == at >= 5
        assert decode(nibs[at + 3:at + 346]) == data, f"{what}: wrong data"
        assert nibs[at + 346:at + 349] == b"\xde\xaa\xeb" and len(nibs) == at + 350
    print("sectors: right")

    # One whole track; it finds the next one by calling `seek`
    d.ram[sym["curtrk"]] = 17
    start = sym["format"]
    # start at the code that works out the address fields, after the JSR to recal
    jsr = bytes([0x20]) + sym["recal"].to_bytes(2, "little")
    track = bytes(d.ram).index(jsr, start) + 3
    d.log = []
    call(d, track, stop=sym["seek"])
    check_timing(d.log, "format")
    nibs = bytes(v for _, v, _ in d.log)
    found = [m.start() for m in re.finditer(b"\xd5\xaa\x96", nibs)]
    assert len(found) == 16
    for n, at in enumerate(found):
        f = [(nibs[i] << 1 | 1) & nibs[i + 1] for i in range(at + 3, at + 11, 2)]
        assert f == [254, 17, n, 254 ^ 17 ^ n], f
        mark = nibs.index(b"\xd5\xaa\xad", at)
        assert nibs[at + 11:at + 14] == b"\xde\xaa\xeb" and mark - at < 24
        assert decode(nibs[mark + 3:mark + 346]) == bytes(256)
        assert nibs[mark + 346:mark + 349] == b"\xde\xaa\xeb"
    gap, length = found[0] * 40, d.log[-1][0] - d.log[0][0]
    turn = 1020484 / 5
    over = length - turn
    print(f"formatting: right; {length / turn * 100 - 100:.1f}% longer than a turn, with a gap of {gap / turn * 100:.1f}%")


if __name__ == "__main__":
    main()
