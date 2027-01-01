#!/usr/bin/env python3
"""Run the decompressor in a 6502 emulator, on Textalker and on made-up data, and
compare.  Needs py65 (pip install py65).  usage: check_unpack.py"""
import multiprocessing, pathlib, random, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import build
from lz import compress
from py65.devices.mpu6502 import MPU

def unpack(code, packed):
    m = MPU(); m.memory = [0xA5] * 65536
    m.memory[0x0800:0x0800 + len(code)] = code
    m.memory[0x4000:0x4000 + len(packed)] = packed
    m.memory[0x1FE:0x200] = [0xFF, 0x02]      # return to $0300
    m.sp, m.pc = 0xFD, 0x0800
    while m.pc != 0x300:
        m.step()
        assert m.processorCycles < 20_000_000, "runs forever"
    return bytes(m.memory), m.processorCycles

def made_up(r, size):
    out = bytearray()
    while len(out) < size:
        k = r.random()
        if k < .3: out += r.randbytes(r.choice([1, 3, 20, 100, 200]))
        elif k < .5: out += bytes([r.randrange(3)]) * r.choice([2, 5, 255, 256, 257, 511, 512, 700])
        elif out:
            at = r.randrange(len(out)); out += out[at:at + r.choice([2, 3, 4, 100, 256, 300])]
            if r.random() < .5: out += r.randbytes(1) + out[at:at + 9]
    return bytes(out[:size])

def case(args):
    seed, code = args
    r = random.Random(seed)
    a, b = made_up(r, r.choice([1, 2, 200, 256, 0x1100])), made_up(r, r.choice([1, 2, 300, 0x1800]))
    try:
        packed = compress(a) + compress(b)
    except ValueError:              # too random; see lz.py
        return 0
    mem, _ = unpack(code, packed)
    assert mem[0x1000:0x1000 + len(a)] == a and mem[0xD000:0xD000 + len(b)] == b, f"case {seed} is wrong"
    return 1

if __name__ == "__main__":
    (_, code), = build.assemble(build.HERE / "test" / "check_unpack.s")
    tt = bytes(build.textalker())
    mem, cycles = unpack(code, compress(b"x") + compress(tt))
    assert mem[0xD000:] == tt, "Textalker is wrong"
    assert mem[0x1001:0x4000] == b"\xa5" * 0x2FFF, "wrote somewhere else"
    print(f"Textalker: right, {cycles / 1020484:.2f} seconds")
    with multiprocessing.Pool(8) as pool:
        print(f"made-up data: {sum(pool.map(case, [(n, code) for n in range(80)], 1))} cases right")
