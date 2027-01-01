#!/usr/bin/env python3
"""Build the speech demo (see README.md).  This doesn't make game disks yet.

usage: build.py demo [-v]
"""
import argparse, hashlib, pathlib, struct, subprocess, sys, tempfile
from lz import compress

HERE = pathlib.Path(__file__).resolve().parent
SECTOR = 256
TT_BASE = 0xD000
TT_SHA = "9bf638e0b2cdabc12cb681d8e4fb15e03fdf85aae494b1d47cd959415ce96579"


def fail(msg):
    sys.exit("build.py: " + msg)


def dos33_read(img, name):
    """Contents of a binary file on a DOS 3.3 disk (an image in DOS order)."""
    def ts(t, s):
        return img[(t * 16 + s) * SECTOR:][:SECTOR]
    vtoc = ts(17, 0)
    t, s = vtoc[1], vtoc[2]
    while t:
        cat = ts(t, s)
        for e in range(11, 256, 35):
            entry = cat[e:e + 35]
            if entry[0] in (0, 0xFF):
                continue
            if bytes(b & 0x7F for b in entry[3:33]).decode("ascii").rstrip() != name:
                continue
            data, lt, ls = b"", entry[0], entry[1]
            while lt:
                lst = ts(lt, ls)
                for i in range(12, 256, 2):
                    if lst[i]:
                        data += ts(lst[i], lst[i + 1])
                lt, ls = lst[1], lst[2]
            return data[4:4 + struct.unpack_from("<H", data, 2)[0]]
        t, s = cat[1], cat[2]
    fail(f"{name} not found on the Textalker disk")


def textalker(disk=HERE / "source-disks" / "textalker.dsk"):
    """Textalker as it comes: what goes at $D000-$FFFF."""
    tt = dos33_read(pathlib.Path(disk).read_bytes(), "TEXTALKER.OBJ")
    if hashlib.sha256(tt).hexdigest() != TT_SHA:
        fail(f"TEXTALKER.OBJ on {disk} is not version 3.1.3")
    return bytearray(tt.ljust(0x3000, b"\0"))


def assemble(source, listing=None):
    """Assemble a file in src to a list of (address, bytes)."""
    with tempfile.TemporaryDirectory() as tmp:
        obj, out = pathlib.Path(tmp, "a.o"), pathlib.Path(tmp, "a.bin")
        cmd = ["ca65", "-I", HERE / "src", HERE / "src" / source, "-o", obj]
        if listing:
            cmd += ["-l", listing]
        try:
            subprocess.run(cmd, check=True)
            subprocess.run(["ld65", "-t", "none", obj, "-o", out], check=True)
        except FileNotFoundError:
            fail("ca65 and ld65 are needed; install cc65")
        except subprocess.CalledProcessError:
            fail("assembly failed")
        data = out.read_bytes()
    records, pos = [], 0
    while pos < len(data):
        addr, n = struct.unpack_from("<HH", data, pos)
        records.append((addr, data[pos + 4:pos + 4 + n]))
        pos += 4 + n
    return records


def patch(tt, records, verbose=False):
    """Apply the records for $D000 and up to Textalker.  Returns the others."""
    rest = []
    for addr, new in records:
        if addr < TT_BASE:
            rest.append((addr, new))
            continue
        at = addr - TT_BASE
        if verbose:
            print(f"${addr:04X}: {tt[at:at + len(new)][:24].hex(' ')}\n    -> {new[:24].hex(' ')}")
        tt[at:at + len(new)] = new
    return rest


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("what", choices=["demo"])
    p.add_argument("-v", "--verbose", action="store_true", help="show each patch")
    a = p.parse_args()
    out = HERE / "build"
    out.mkdir(exist_ok=True)
    tt = textalker()
    (_, program), = patch(tt, assemble("demo.s", out / "demo.lst"), a.verbose)
    packed = compress(bytes(tt))
    (out / "demo.bin").write_bytes(program)
    (out / "textalker.lz").write_bytes(packed)
    print(f"demo: {len(program)} bytes; Textalker: {len(tt)} bytes, compressed to {len(packed)}")


if __name__ == "__main__":
    main()
