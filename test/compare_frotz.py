#!/usr/bin/env python3
"""Check that whatever a game prints in Frotz was also spoken.  Needs dfrotz.

usage: compare_frotz.py GAME.z3 COMMANDS LOG      check a log of a run in MAME
       compare_frotz.py --steps COMMANDS          print steps for run_mame.py

COMMANDS has one game command per line.  Random events, prompts that run
together, and Frotz's own warnings show up as missing; look at each.
"""
import os, re, shutil, subprocess, sys, tempfile
if sys.argv[1] == "--steps":
    print("idle\nkeys y\nidle\nmore\nmore")
    for c in open(sys.argv[2]).read().split("\n"):
        if c: print(f"type {c}\\r\nidle\nmore")
    sys.exit()
game, cmds, log = sys.argv[1:]
frotz = shutil.which("dfrotz") or "/usr/games/dfrotz"
with tempfile.TemporaryDirectory() as tmp:       # in case the game makes a transcript
    out = subprocess.run([frotz, "-m", "-p", "-s", "1", "-w", "255", "-h", "255", os.path.abspath(game)],
                         input=open(cmds, "rb").read(), capture_output=True, timeout=20, cwd=tmp).stdout.decode("latin1")
letters = lambda s: re.sub("[^A-Z0-9]", "", s.upper())
said, text = "", open(log, errors="replace").read()
for l in text.split("\n"):
    m = re.match(r"\s*[\d.]+ SAY\s+\[(.*)\]$", l)
    if m: said += re.sub(r"<[0-9A-F]{2}>", " ", m[1]).replace("f", "")
said = letters(said.replace("(MORE)", ""))
status = r"(Score:|Moves:|Turns:|Time:|\d+/\d+\s*$|\d+:\d\d [ap]m)"
lines = [x.strip(" >") for x in out.split("\n")]
lines = [x for x in lines if len(letters(x)) > 3 and not re.search(status, x) and not x.startswith(("Using", "Loading"))]
missing = [x for x in lines if letters(x) not in said]
print(f"{len(lines) - len(missing)} of {len(lines)} passages spoken", "TIMED OUT" if " FAIL " in text else "",
      "" if " END" in text else "UNFINISHED")
for x in missing: print("   missing:", x[:150])
