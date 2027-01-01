#!/usr/bin/env python3
"""Check saving and restoring in MAME, with all sorts of mistakes while changing disks.

usage: check_save.py SMALL.z3 BIG.z3 [SCENARIO...]

SMALL has to fit in memory, and BIG must not (100K is enough).  Both have to understand
"save" and "restore", and say OK if it worked and "fail" if not, as Inform's and Infocom's
games do.  The logs are kept in build/save.
"""
import pathlib, random, re, shutil, struct, subprocess, sys, zlib
from concurrent.futures import ThreadPoolExecutor
HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "build" / "save"


def woz(data_for_track):
    """A WOZ 2 image, which can hold an unformatted disk, unlike a .dsk."""
    info = struct.pack("<BBBBB32sBBBHHH", 2, 1, 0, 0, 1, b"test".ljust(32), 1, 0, 32, 0, 0, 13)
    tmap, trks, data = bytearray(b"\xff" * 160), bytearray(1280), b""
    for t in range(35):
        for q in range(max(0, t * 4 - 1), t * 4 + 2):
            tmap[q] = t
        struct.pack_into("<HHI", trks, t * 8, 3 + t * 13, 13, 6392 * 8)
        data += data_for_track(t)[:6392].ljust(13 * 512, b"\0")
    body = b"".join(name + struct.pack("<I", len(d)) + d for name, d in
                    ((b"INFO", info.ljust(60, b"\0")), (b"TMAP", bytes(tmap)), (b"TRKS", bytes(trks) + data)))
    return b"WOZ2\xff\n\r\n" + struct.pack("<I", zlib.crc32(body)) + body


START = ["idle", "keys n", "idle", "more", "more", "more"]


def command(text, *then):
    return [f"type {text}\\r", "idle", "more", *then]


def press(key):
    return [f"keys {key}", "idle"]


def save(position="1", drive="1"):
    return command("save") + press(drive) + press(position)


def scenarios(small, big, disk):
    """Name: (story, steps, patterns that have to be spoken in order, what never should be)"""
    blank = lambda name: f"swap {disk(name, bytes(143360))}"
    r = random.Random(1)
    raw = lambda name, kind: f"swap {disk(name + '.woz', woz(kind))}"
    def read_only(path):                # this is how MAME knows that it's write-protected
        pathlib.Path(path.split()[1]).chmod(0o444)
        return path
    noise, silence = lambda t: r.randbytes(6392), lambda t: bytes(6392)
    formatted = [*press("y"), "idle 60"]
    yield "no swap", (small, START + save() + press("Esc") + command("look"),
                      ["THAT'S A GAME DISK", "PUT A SAVE DISK"], "SAVING")
    yield "blank", (small, START + [blank("b1")] + command("save") + press("1") + press("y") + press("7")
                    + command("restore") + press("1") + press("7"),
                    ["NOT A SAVE DISK", "ERASE EVERYTHING", "WHICH POSITION, FROM 1 TO 7", "SAVING", "SAVED", "OK",
                     "RESTORING", "RESTORED", "OK"], "FAIL")
    for name, kind in ("noise", noise), ("silence", silence):
        yield f"unformatted {name}", (
            small, START + [raw(f"u{name}", kind)] + command("save") + press("1") + formatted + press("7")
            + command("restore") + press("1") + press("7"),
            ["ISN'T FORMATTED", "FORMATTING", "SAVING", "SAVED", "OK", "RESTORED", "OK"], "FAIL")
    yield "say no", (small, START + [blank("b2")] + command("save") + press("1") + press("n")
                     + ["key Esc", "idle"] + command("save") + press("1") + press("y") + ["key Esc", "idle"],
                     ["ERASE", "PUT A SAVE DISK", "CANCELLED", "FAIL", "ERASE", "WHICH POSITION", "CANCELLED", "FAIL"], "SAVING")
    yield "write-protected", (
        small, START + [read_only(raw("wp", silence))] + command("save") + press("1") + press("y")
        + [read_only(blank("b7"))] + press("1") + press("y") + ["key Esc", "idle"],
        ["ISN'T FORMATTED", "WRITE-PROTECTED", "PUT A SAVE DISK", "ERASE", "WRITE-PROTECTED", "CANCELLED", "FAIL"], "SAVING")
    yield "replace", (small, START + [blank("b3")] + command("save") + press("1") + press("y") + press("2")
                      + save("2") + press("n") + save("2") + press("y") + command("restore") + press("1") + press("2"),
                      ["SAVED", "THERE'S A SAVED GAME THERE", "CANCELLED", "FAIL", "THERE'S A SAVED", "SAVED", "OK", "RESTORED", "OK"], None)
    yield "drive 2", (small, START + command("save") + press("2") + press("y") + press("1")
                      + command("restore") + press("2") + press("1"),
                      ["NOT A SAVE DISK", "SAVED", "OK", "RESTORED", "OK"], "GAME DISK")
    game, other = disk("big-copy", None, big), disk("small-copy", None, small)
    yield "swap back", (big, START + [blank("b4")] + command("save") + press("1") + press("y") + press("1")
                        + press("\\r") + [f"swap {other}"] + press("\\r") + [f"swap {game}"] + press("\\r")
                        + command("look") + command("inventory"),
                        ["SAVED", "PUT THE GAME DISK IN DRIVE 1", "PUT THE GAME DISK", "PUT THE GAME DISK", "OK", "CARRYING|HOLDING|HAVE"], "FAIL")
    yield "restart needs the disk", (
        small, START + [blank("b5")] + command("restart") + command("y") + [f"swap {disk('small-copy2', None, small)}"]
        + press("\\r") + ["more", "more"] + command("look"), ["LOADING", "PUT THE GAME DISK", "RELEASE"], "FAIL")
    yield "other story", (small, START + [f"swap {disk('foreign', saved(other_id=True))}"] + command("restore") + press("1") + press("1"),
                          ["SAVED BY A DIFFERENT STORY", "FAIL"], "RESTORED")
    yield "not a save disk", (small, START + [blank("b6")] + command("restore") + press("1") + ["key Esc", "idle"],
                              ["NOT A SAVE DISK", "PUT A SAVE DISK", "CANCELLED", "FAIL"], "ERASE")


def saved(other_id):
    """A disk with a header for a game saved by some other story."""
    return b"\x01\x4c\x00\xe0ZTALK SAVE" + b"what" + b"\x01".ljust(238, b"\0") + bytes(143360 - 256)


def spoken(log):
    """What was said, with a * at the start of each speech."""
    said = ""
    for l in log.split("\n"):
        m = re.match(r"\s*[\d.]+ SAY\s+\[(.*)\]$", l)
        if m:
            said += "*" + re.sub(r"<[0-9A-F]{2}>", " ", m[1]).replace("f", "")
    return said


def run(name, story, steps, want, never, disks):
    slug = name.replace(" ", "-")
    disk, script, log = (OUT / (slug + e) for e in (".dsk", ".txt", ".log"))
    shutil.copy(disks[story], disk)
    script.write_text("\n".join(steps).replace("keys Esc", "key Esc") + "\nidle\nscreen\n")
    extra = ["--disk2", str(OUT / "second.dsk")] if name == "drive 2" else []
    if extra:
        (OUT / "second.dsk").write_bytes(bytes(143360))
    subprocess.run([sys.executable, HERE / "run_mame.py", disk, script, log, *extra], capture_output=True)
    text = log.read_text()
    said, problems = spoken(text).replace("*", " "), re.findall(r"FAIL .*", text)
    at = 0
    for w in want:
        m = re.compile(w).search(said, at)
        if m:
            at = m.end()
        else:
            problems.append(f"never said {w}")
    if never and never in said:
        problems.append(f"said {never}")
    if disk.read_bytes() != disks[story].read_bytes():
        problems.append("WROTE TO THE GAME DISK")
    return f"{name}: " + ("; ".join(problems) or "right")


def damaged(disks, story):
    """Save, change one byte of that, and restore; then the same story must be unharmed."""
    disk = OUT / "damaged.dsk"
    disk.write_bytes(bytes(143360))
    first = run("damaged save, part 1", story, START + [f"swap {disk}"] + command("save") + press("1") + press("y")
                + press("1") + [f"swap {OUT / 'empty.dsk'}"], ["SAVED"], "FAIL", disks)
    if not first.endswith("right"):
        return first
    data = bytearray(disk.read_bytes())
    data[2 * 4096 + 300] ^= 0x10        # MAME works out a good checksum for the sector itself
    disk.write_bytes(data)
    return run("damaged save", story, START + [f"swap {disk}"] + command("restore") + press("1") + press("1")
               + command("inventory"), ["RESTORING", "CAN'T BE READ", "FAIL", "CARRYING|HOLDING|HAVE|EMPTY"], "RESTORED", disks)


if __name__ == "__main__":
    small, big, *only = sys.argv[1:]
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "empty.dsk").write_bytes(bytes(143360))
    disks = {}
    for s in small, big:
        disks[s] = OUT / (pathlib.Path(s).stem + "-game.dsk")
        subprocess.run([sys.executable, HERE.parent / "build.py", s, "-o", disks[s]], check=True, capture_output=True)

    def disk(name, data, story=None):
        path = OUT / (name if "." in name else name + ".dsk")
        path.unlink(missing_ok=True)
        path.write_bytes(data if data is not None else disks[story].read_bytes())
        return path

    jobs = [(name, *s) for name, s in scenarios(small, big, disk) if not only or name in only]
    with ThreadPoolExecutor(12) as pool:
        results = [pool.submit(run, *j, disks) for j in jobs]
        if not only or "damaged save" in only:
            results.append(pool.submit(damaged, disks, small))
        results = [r.result() for r in results]
    print("\n".join(results))
    sys.exit(not all(r.endswith("right") for r in results))
