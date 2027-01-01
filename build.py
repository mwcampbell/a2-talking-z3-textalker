#!/usr/bin/env python3
"""Turn a version 3 story file into a bootable disk that talks (see README.md).

usage: build.py STORY.z3 [-o DISK.dsk] [-v]
       build.py demo [-v]                     build the speech demo instead
"""
import argparse, hashlib, pathlib, struct, subprocess, sys, tempfile, zlib
from lz import compress, in_place

HERE = pathlib.Path(__file__).resolve().parent
SECTOR = 256
TT_BASE = 0xD000
TRACKS = 35
# The place in a track of a disk image (in DOS order) for each physical sector
DOS_ORDER = [0, 7, 14, 6, 13, 5, 12, 4, 11, 3, 10, 2, 9, 1, 8, 15]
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


def packed(data):
    """compress(data), which is slow, so keep the results in build/cache."""
    key = hashlib.sha256((HERE / "lz.py").read_bytes() + data).hexdigest()
    cache = HERE / "build" / "cache" / key
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        tmp = tempfile.NamedTemporaryFile(dir=cache.parent, delete=False)
        with tmp:
            tmp.write(compress(data))
        pathlib.Path(tmp.name).rename(cache)
    return cache.read_bytes()


def sectors(n):
    return (n + SECTOR - 1) // SECTOR


def load_story(path):
    story = pathlib.Path(path).read_bytes()
    if len(story) < 64 or story[0] != 3:
        fail(f"{path} is not a version 3 story file")
    size = struct.unpack_from(">H", story, 0x1A)[0] * 2
    if size > len(story):
        fail(f"{path} is cut short: it should have {size} bytes, not {len(story)}")
    return story[:size or len(story)]


def game_disk(story, verbose=False):
    """Make a disk image.  See src/game.s and src/boot.s for what goes where."""
    boot, main, core, *patches = assemble("game.s", HERE / "build" / "game.lst")
    tt = textalker()
    if patch(tt, patches, verbose):
        fail("there's something that isn't a patch")
    system = b"".join(packed(bytes(d)) for d in (tt, main[1], core[1]))

    params = struct.Struct("<4s B H BBBB H H H BBB 3B")
    at = boot[1].index(b"ZTALK GAME") + 10
    first_page, main_pages, stack_pages = params.unpack_from(boot[1], at)[-3:]

    length = len(story)
    pages = sectors(length)
    story = story.ljust(pages * SECTOR, b"\0")
    dynamic = sectors(struct.unpack_from(">H", story, 0x0E)[0])
    save_pages = stack_pages + dynamic
    if dynamic > main_pages or save_pages >= 10 * 16:
        fail(f"this story has too much dynamic memory: {dynamic} pages of 256 bytes")
    used = sectors(len(boot[1])) + sectors(len(system))
    room = TRACKS * 16 - used
    # Dynamic memory gets compressed, and as much after it as we have to
    for front in range(dynamic, min(pages, main_pages) + 1, 8):
        pack = packed(story[:front * SECTOR])
        if sectors(len(pack)) + pages - front <= room:
            break
    else:
        fail(f"this story is too big: {pages} sectors, and there's room for about {room}")
    pack_sectors = sectors(len(pack))
    # It gets unpacked from the end of main memory to the first page of the story
    if not in_place(pack, (0xC0 - pack_sectors - first_page) * SECTOR):
        fail("the start of this story can't be unpacked in place")

    raw = story[front * SECTOR:]
    pack = pack.ljust(pack_sectors * SECTOR, b"\0")
    # What to add to the sum of the sectors to get what the checksum should be
    difference = sum(story[0x40:length]) - sum(pack) - sum(raw)
    tracks = 5 if save_pages < 5 * 16 else 10
    first = bytearray(boot[1])
    params.pack_into(
        first, at, struct.pack("<I", zlib.crc32(story)), sectors(len(system)),
        used, pack_sectors, front, max(min(pages, main_pages) - front, 0),
        min(max(pages - main_pages, 0), 254), used + pack_sectors - front, pages,
        difference & 0xFFFF, save_pages, tracks, TRACKS // tracks,
        first_page, main_pages, stack_pages)

    data = bytes(first) + system.ljust(sectors(len(system)) * SECTOR, b"\0") + pack + raw
    disk = bytearray(TRACKS * 16 * SECTOR)
    for n in range(sectors(len(data))):
        where = n // 16 * 16 + DOS_ORDER[n % 16]
        disk[where * SECTOR:(where + 1) * SECTOR] = data[n * SECTOR:(n + 1) * SECTOR]
    memory = main_pages + 254
    print(f"story: {pages} sectors, of which the first {front} are compressed to {pack_sectors};",
          "all of it" if pages <= memory else f"{memory * 100 // pages}%", "fits in memory")
    print(f"everything else: {used} sectors; free: {TRACKS * 16 - sectors(len(data))}")
    if verbose:
        print(f"boot: {len(boot[1])} bytes; main: {len(main[1])} at ${main[0]:04X};",
              f"core: {len(core[1])}; the story starts at ${first_page:02X}00")
    return bytes(disk)


def demo(verbose):
    out = HERE / "build"
    tt = textalker()
    (_, program), = patch(tt, assemble("demo.s", out / "demo.lst"), verbose)
    lz = packed(bytes(tt))
    (out / "demo.bin").write_bytes(program)
    (out / "textalker.lz").write_bytes(lz)
    print(f"demo: {len(program)} bytes; Textalker: {len(tt)} bytes, compressed to {len(lz)}")


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("story", help='a version 3 story file, or "demo" for the speech demo')
    p.add_argument("-o", "--output", help="the disk image; by default it goes in build/")
    p.add_argument("-v", "--verbose", action="store_true", help="show more, and each patch")
    a = p.parse_args()
    (HERE / "build").mkdir(exist_ok=True)
    if a.story == "demo":
        return demo(a.verbose)
    out = pathlib.Path(a.output or HERE / "build" / (pathlib.Path(a.story).stem + ".dsk"))
    out.write_bytes(game_disk(load_story(a.story), a.verbose))
    print("wrote", out)


if __name__ == "__main__":
    main()
