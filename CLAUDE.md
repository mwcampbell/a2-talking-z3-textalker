# Talking Z-machine for the Apple II

## Goal

Write a version 3 Z-machine interpreter, a boot loader, and disk routines in 6502
assembly (ca65), and extend `build.py` to turn a `.z3` file into a bootable 5.25"
disk image that speaks the game with Textalker through an Echo II card.

It's a non-commercial hobby project. An earlier version patched Infocom's own
interpreter. This one replaces it, and mustn't have any Infocom code in it.

## Where code and knowledge may come from

Allowed:
- The Z-Machine Standards Document
- Apple II hardware and ROM documentation, and general knowledge of the machine
- 6502 code that's freely available under a license that allows this use. Say in
  the source where it came from. The rest of this repository is CC0, so check
  with the user before adding anything with conditions attached.
- Everything in this repository

Never read, search for, fetch, run, disassemble or quote:
- Infocom's interpreters, for any machine, or disassemblies or source code of
  them. That includes `a2zip`, the `infocom-zcode-terps` and `historicalsource`
  repositories, the interpreters in 4am's Pitch Dark, and any Infocom disk image.

If some of that turns up by accident, stop reading and tell the user. Story files
are fine to use for testing, including Infocom's free demos; they're data, not
interpreter code. If the code resembles something known from Infocom's
interpreters, prefer another way of doing it.

## Requirements

Target: an enhanced Apple IIe with 128K, tested in MAME (`apple2ee`).

- Boots straight into the game from a 35-track, 16-sector disk, with no DOS.
- **Size**: 560 sectors in all, and the largest version 3 story is 512 (128K).
  So if everything else, including Textalker, fits in 48 sectors, any version 3
  game fits. That's the hope, not a requirement. 64 sectors (a 124K story) is
  what the earlier version managed. Textalker alone is 33 sectors, compressed.
- Preprocessing the story file into a better format at build time is fine.
- All the version 3 opcodes, as in the Standard. Extra arguments in a routine call
  are ignored (6.4.4.1); ZILF's library depends on it. Object 0 should be harmless:
  several old Inform games use it where they shouldn't.
- Save and restore, which must work on a machine with one drive. Don't let a slip
  while changing disks destroy the game disk. Check that a saved game belongs to
  the same story.
- Restart and verify.
- With no Echo in the machine, the game runs silently.

### How it should talk

The user relies on hearing everything. Most of this is done by `src/speech.s`.

- There's no question about 80 columns: it's a 40-column display.
- At boot, it asks "Fast speech? (Y/N)", and accepts only those keys. Restarting
  the game doesn't ask again. Then it says "The story is loading".
- Keys typed while the story loads are dropped. Otherwise, pressing Return after
  Y or N would silence the introduction.
- Word wrap isn't audible. It speaks sentence by sentence.
- The status line is shown, but not spoken. Review mode can read it: it's line A.
- When the screen is full, it says "(MORE)" and waits for a key. Textalker reads
  square brackets aloud, so use parentheses.
- It speaks each key as it's typed, and the erased character for Delete and left
  arrow.
- Review mode (Control-L) works wherever it waits for a key: at a prompt, at
  (MORE), and after the game has ended.
- No keys are lost, even when typed quickly during speech or computation. Any key
  but space stops the speech.

## Textalker

`build.py` gets it from `source-disks/textalker.dsk`. It occupies $D000-$FFFF in
bank 1 of the language card. `src/speech.s` and `src/textalker.s` have the entry
points and patches.

- It saves and restores what it uses in zero page ($00, $01, $04-$07, $EB, $EC),
  apart from the monitor's own locations.
- It uses the screen holes $047B and $057B, and writes to $02F0-$02F6, at the end of
  the usual input buffer.
- The screen and keyboard go through the monitor ROM (COUT1, KEYIN).
- It speaks what it has when it gets a Return, the invisible character $80, or 240
  characters, or when a key is asked for. A single character is spoken as a letter.
- It looks for the Echo in every slot except `bootslot`. A disk controller can look
  like one.

## Testing

See README.md. Also:

- Run the disk in MAME and read the SAY lines; don't rely on the screen alone.
  Use a copy of the disk, because MAME writes to it.
- MAME puts a Mockingboard in slot 4 that needs a ROM that isn't here. Use
  `-sl4 ""` or `-sl4 echoii`. The Echo's default slot in the harness is 5.
- The harness waits until something polls the keyboard from Textalker's input
  routine or the ROM. A loop in the interpreter that reads $C000 doesn't count.
- CZECH tests most opcodes. Compile it for version 3:
  https://ifarchive.org/if-archive/infocom/interpreters/tools/czech_0_8.zip
- These were played for about 15 commands with the earlier version, and matched
  Frotz: Curses releases 7 and 8, Adventure (PunyInform and ZILF versions),
  Submarine Sabotage, The Fantasy Dimension, Ghost Mountain, Guss's Death,
  Buccaneer's Cache, Dark Pit, Deja Vu, Cat's Eye, Moonglow, "Duck! Me?", The
  Library of Horror, and Mini-Zork. They're on the IF Archive, in
  `games/zcode` and `infocom/demos`.
- Madman (also there) hung the earlier version, but plays in Frotz. Curses releases
  9 and 10 only fit if everything else is 48 sectors.

## Style

Plain words in the README and comments. Don't address the reader as "you" in the
README. Don't commit or push unless asked.
