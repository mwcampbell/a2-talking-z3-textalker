#!/usr/bin/env python3
"""Run a disk image in headless MAME, following a script of steps.  It logs what
Textalker is given to say: in SAY lines, each lower case f is a mark that Textalker
adds to some words.  MAME writes to the disk image, so use a copy.

Without a disk (DISK is -), the Apple II starts in BASIC.

usage: run_mame.py DISK STEPSFILE LOGFILE [--disk2 DISK] [--wav FILE] [--slot N] [--no-echo]
Step language (one per line): idle [timeout] | type TEXT | keys TEXT (waits for idle
before each key; \\r = Return in both) |
ctrl LETTER | key NAME (see ports) | wait SECONDS | screen | swap IMAGE | peek ADDR N |
save FILE | load ADDR FILE | ports | more (press a key at each MORE; use after
idle) | fast MILLISECONDS TEXT
"""
import argparse, os, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
p = argparse.ArgumentParser()
p.add_argument("disk"); p.add_argument("steps"); p.add_argument("log")
p.add_argument("--disk2", help="a disk for drive 2"); p.add_argument("--wav"); p.add_argument("--slot", default="5"); p.add_argument("--no-echo", action="store_true")
p.add_argument("--timeout", type=int, default=600); p.add_argument("--machine", default="apple2ee")
a = p.parse_args()
mame = shutil.which("mame") or "/usr/games/mame"
tmp = tempfile.TemporaryDirectory()      # so that several can run at once
cmd = [mame, a.machine, "-rompath", os.path.join(here, "..", "roms"), "-sl4", "",
       *(["-sl6", ""] if a.disk == "-" else ["-flop1", a.disk]), *(["-flop2", a.disk2] if a.disk2 else []),
       "-video", "none", "-nothrottle", "-skip_gameinfo", "-seconds_to_run", "3000",
       "-sound", "none", "-autoboot_delay", "0", "-autoboot_script", os.path.join(here, "harness.lua"),
       "-nvram_directory", tmp.name, "-cfg_directory", tmp.name]
if not a.no_echo: cmd += ["-sl" + a.slot, "echoii"]
if a.wav: cmd += ["-wavwrite", os.path.abspath(a.wav)]
env = dict(os.environ, A2_SCRIPT=os.path.abspath(a.steps), A2_LOG=os.path.abspath(a.log), SDL_VIDEODRIVER="dummy")
r = subprocess.run(cmd, env=env, timeout=a.timeout, capture_output=True, text=True)
if r.returncode or "rror" in r.stderr: sys.stderr.write(r.stdout[-2000:] + r.stderr[-2000:])
print(open(a.log).read(), end="")
