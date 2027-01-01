# Talking Z-machine for the Apple II

This will make bootable Apple II floppies that play a version 3 Z-machine game,
and speak it with Textalker 3.1.3 through an Echo II card. The interpreter, boot
loader and disk code are to be written from scratch.

So far, there's the speech layer, a compressor and decompressor, a small demo of
them, and a test harness. There's no interpreter or boot loader yet.
[CLAUDE.md](CLAUDE.md) says what's wanted, and where it may come from.

| File | What it is |
| --- | --- |
| `src/speech.s` | Output, input, type-ahead, and deciding when to speak; the routines are listed at the top |
| `src/textalker.s` | Patches to Textalker that go with it |
| `src/unpack.s`, `lz.py` | Decompressor and compressor |
| `src/demo.s` | The demo, which also shows how to use the above |
| `build.py` | Reads Textalker from a DOS 3.3 disk, checks it, patches it, and builds the demo |
| `test/` | See below |

## Files not included

These are copyrighted, so they aren't in this repository, and need to be
supplied separately:

| File | What it is |
| --- | --- |
| `source-disks/textalker.dsk` | Any DOS 3.3 disk containing Textalker 3.1.3, as `TEXTALKER.OBJ` (a 143,360-byte image in DOS order) |
| `roms/apple2e/` | MAME's ROMs for the enhanced Apple IIe |

## Tests

These need Python 3, cc65 and MAME; some need Frotz (`dfrotz`), Inform 6 with
PunyInform, or py65.

To hear what the speech layer does, without a disk:

    ./build.py demo
    test/run_mame.py - test/demo.txt build/demo.log --wav build/demo.wav

`test/run_mame.py` runs a disk, or BASIC, in MAME without a display. It follows a
script of keystrokes, and logs each thing that Textalker is given to say. In the
log, a lower case `f` is a mark that Textalker adds between syllables.

| File | What it checks |
| --- | --- |
| `test/check_unpack.py` | The decompressor, in a 6502 emulator |
| `test/compare_frotz.py` | That whatever a game prints in Frotz was also spoken |
| `test/make_stress.py`, `test/stress.txt`, `test/check_stress.py` | A game that fills the disk; the steps to play it; and whether each line that it spoke was right |

To compile the stress game:

    test/make_stress.py build/stress.inf 1240
    inform -v3 -~S +path/to/PunyInform/lib build/stress.inf build/stress.z3

1240 strings make a story of about 124K. In zsh, put `-~S` in quotes.

## License

The code in this repository is dedicated to the public domain under
[CC0 1.0](LICENSE). That doesn't cover Textalker or games, which belong to their
respective owners.
