# Talking Z-machine for the Apple II

This makes bootable 5.25" floppies for an enhanced Apple IIe with 128K that play a
version 3 Z-machine game, and speak it with Textalker 3.1.3 through an Echo II card. The
interpreter, boot loader and disk code were written from scratch, from the
[Z-Machine Standards Document](https://inform-fiction.org/zmachine/standards/). It's a
non-commercial hobby project.

## Making a disk

This needs Python 3, [cc65](https://cc65.github.io/), and `source-disks/textalker.dsk`
(see [Files not included](#files-not-included)).

    ./build.py STORY.z3

That writes `build/STORY.dsk`, a 143,360-byte image in DOS order. `-o` gives it another
name. It says how much of the disk is used, and how much of the story fits in memory.

Any version 3 story should fit, up to the limit of 128K. The interpreter, boot loader and
Textalker take 62 of the disk's 560 sectors. Dynamic memory is compressed, along with as
much after it as necessary, to make up the difference. The compressor is slow, so its
results are kept in `build/cache`.

The one other limit is that dynamic memory can't be more than 36K. Real games
are well below that.

## Playing

The Echo can be in any slot that the disk controller isn't in. Without an Echo, the game
runs silently. Control-Reset starts over from the disk.

At the start, it asks whether to use fast speech, loads the story, and begins.

- Any key but space stops the speech, and counts as input. Control-X stops it
  without doing that.
- At (MORE), any key goes on.
- Control-L enters Textalker's review mode, at a prompt, at (MORE), or after the game has
  ended. A letter reads a line of the screen; the status line is line A. Escape leaves it.
- Control-E starts a Textalker command.

### Saving

Saved games go on another disk, which holds seven (or three, for a game with more than 17K
of dynamic memory). It can be a blank disk, which will be formatted if necessary. The
game's "save" and "restore" commands ask for:

1. The drive. With one drive, this is the time to change disks. Then 1 or 2 says which drive
   the save disk is in, and Escape cancels.
2. The position on the disk, from 1 to 7.

It won't write on a game disk, and it asks before erasing anything else, or replacing a
saved game. After saving, it reads everything back to check it. Each saved game can only
be restored by the same story.

If the story is too big to fit in memory, it then asks for the game disk, and waits until
that's in drive 1. Otherwise, the game disk isn't needed again until the game is
restarted or verified, and it asks for it then.

### What's different from other interpreters

- There are no transcripts, or files of commands.
- The upper window, which hardly any version 3 games use, is shown but not spoken. Review
  mode can read it.
- Accented letters are shown without their accents.

## How it works

The top of `src/game.s` has a map of memory. Nearly 100K of the story fits. If there's more,
some of it is read from the disk as needed.

| File | What it is |
| --- | --- |
| `build.py` | Puts everything together; also reads Textalker from a DOS 3.3 disk, checks it, and patches it |
| `lz.py`, `src/unpack.s` | Compressor and decompressor |
| `src/game.s` | Memory map; includes the rest |
| `src/boot.s` | Startup, and reading the disk |
| `src/write.s` | Writing and formatting disks |
| `src/core.s`, `src/arith.s`, `src/lcread.s` | The Z-machine's memory, main loop, and most of its opcodes |
| `src/object.s` | Objects and properties |
| `src/input.s` | Reading commands, and looking up words |
| `src/text.s` | Printing, word wrap, (MORE), and the status line |
| `src/state.s` | Starting, restarting, verifying, saving and restoring |
| `src/speech.s` | Output, input, type-ahead, and deciding when to speak; the routines are listed at the top |
| `src/textalker.s` | Patches to Textalker that go with it |
| `src/demo.s` | A demo of the speech code without the interpreter |
| `test/` | See below |

## Files not included

These are copyrighted, so they aren't in this repository, and need to be
supplied separately:

| File | What it is |
| --- | --- |
| `source-disks/textalker.dsk` | Any DOS 3.3 disk containing Textalker 3.1.3, as `TEXTALKER.OBJ` (a 143,360-byte image in DOS order) |
| `roms/apple2e/` | MAME's ROMs for the enhanced Apple IIe, which only the tests need |

## Tests

These need MAME; some need Frotz (`dfrotz`), Inform 6 with PunyInform, or py65.

`test/run_mame.py` runs a disk, or BASIC, in MAME without a display. It follows a
script of keystrokes, and logs each thing that Textalker is given to say. In the
log, a lower case `f` is a mark that Textalker adds between syllables. MAME writes to
the disk image, so use a copy. `--wav` records the sound.

| File | What it checks |
| --- | --- |
| `test/play.py` | Plays any number of games, several at once, and checks that whatever they print in Frotz was also spoken. `test/commands.txt` is what it types, unless it's given something else |
| `test/compare_frotz.py` | Does that comparison for one game |
| `test/check_save.py` | Saving and restoring, with mistakes in changing disks: unformatted, write-protected, damaged and wrong disks |
| `test/check_write.py` | The exact timing of disk writing and formatting, in a 65C02 emulator |
| `test/check_unpack.py` | The decompressor, in a 6502 emulator |
| `test/extras.inf`, `test/extras.txt` | A game for what CZECH doesn't test: the parser, word wrap, windows, output stream 3 and random numbers |
| `test/make_stress.py`, `test/stress.txt`, `test/check_stress.py` | A game that fills the disk; the steps to play it; and whether each line that it spoke was right |

For example:

    test/play.py games/*.z3
    test/check_save.py games/minizork.z3 games/curses-r10.z3

Random events, prompts that run together, and Frotz's own warnings show up as missing in the
comparison with Frotz, so each of those needs a look.

[CZECH](https://ifarchive.org/if-archive/infocom/interpreters/tools/czech_0_8.zip) tests most
opcodes. Compiled for version 3, it should report 349 passed and none failed.

To compile the stress game, and play it:

    test/make_stress.py build/stress.inf 1240
    inform -v3 -~S +path/to/PunyInform/lib build/stress.inf build/stress.z3
    ./build.py build/stress.z3
    test/run_mame.py build/stress.dsk test/stress.txt build/stress.log
    test/check_stress.py build/stress.log

1240 strings make a story of about 124K. In zsh, put `-~S` in quotes.

To hear what the speech layer does by itself:

    ./build.py demo
    test/run_mame.py - test/demo.txt build/demo.log --wav build/demo.wav

It has only been tested in MAME so far, not on real hardware.

## License

The code in this repository is dedicated to the public domain under
[CC0 1.0](LICENSE). That doesn't cover Textalker or games, which belong to their
respective owners.
