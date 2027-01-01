#!/usr/bin/env python3
"""Play games in MAME, several at once, and check that everything they print in Frotz was
spoken (see compare_frotz.py).

usage: play.py [--commands FILE] [--keep DIR] [-j JOBS] STORY...

FILE has one command per line; by default it's commands.txt.  The logs, and the disks, which
are built for this, are kept in DIR, or else in build/play.
"""
import argparse, os, pathlib, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
HERE = pathlib.Path(__file__).resolve().parent


def run(*cmd):
    return subprocess.run([sys.executable, *map(str, cmd)], capture_output=True, text=True)


def play(story, commands, out):
    name = pathlib.Path(story).stem
    disk, log, steps = (out / (name + ext) for ext in (".dsk", ".log", ".steps"))
    r = run(HERE.parent / "build.py", story, "-o", disk)
    if r.returncode:
        return f"{name}: {r.stderr}"
    steps.write_text(run(HERE / "compare_frotz.py", "--steps", commands).stdout + "idle\nscreen\n")
    r = run(HERE / "run_mame.py", disk, steps, log)
    if r.returncode:
        return f"{name}: {r.stderr}"
    r = run(HERE / "compare_frotz.py", story, commands, log)
    disk.unlink()
    return f"{name}: {r.stdout.rstrip()}{r.stderr}"


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("stories", nargs="+")
    p.add_argument("--commands", default=HERE / "commands.txt")
    p.add_argument("--keep", default=HERE.parent / "build" / "play")
    p.add_argument("-j", "--jobs", type=int, default=max(1, (os.cpu_count() or 2) * 3 // 4))
    a = p.parse_args()
    out = pathlib.Path(a.keep)
    out.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(a.jobs) as pool:
        for line in pool.map(lambda s: play(s, a.commands, out), a.stories):
            print(line, flush=True)
