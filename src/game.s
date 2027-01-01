; game.s - a version 3 Z-machine for an enhanced Apple IIe with 128K, that talks.
;
; This is the top file: it says what goes where in memory, and includes the rest.
; build.py assembles it to a list of pieces, each with its address and length (see
; textalker.s), and puts them on the disk with the story.
;
; Main memory
;   $0000   zero page; see below
;   $0200   Textalker's buffers, and the screen at $0400
;   $0800   boot.s: disk reading, decompression, and a few other things.  The disk
;           controller's ROM loads this.
;   then    disk writing, speech, starting and saving, and printing
;   then    tables, and the Z-machine's stack
;   STORY   the first MPAGES pages of the story, including all of dynamic memory
; Language card, main memory
;   $D000   bank 1: Textalker, which also has $E000-$FFFF
;   $D000   bank 2: the rest of the interpreter.  This is what's switched in, except
;           while something in the ROM or Textalker runs.
; Auxiliary memory
;   $0200-$BFFF, and all 16K of the language card: more pages of the story
;
; If the story is too big for all of that, the last part of it is read from the disk
; as it's needed.

        .setcpu "65C02"
        .feature string_escapes

; --- Hardware -------------------------------------------------------------------------
STORE80 = $C000                 ; (write) the switches below work normally
RDMAIN  = $C002                 ; (write) read $0200-$BFFF from main memory
RDAUX   = $C003                 ; (write)   ...from auxiliary memory
WRMAIN  = $C004                 ; (write) write $0200-$BFFF to main memory
WRAUX   = $C005                 ; (write)   ...to auxiliary memory
ZPMAIN  = $C008                 ; (write) main zero page, stack and language card
ZPAUX   = $C009                 ; (write) auxiliary ones
COL40   = $C00C                 ; (write) 40-column display
LCBANK2 = $C083                 ; read and (read twice) write language card, bank 2
PHASE0  = $C080                 ; disk controller; add 16 * slot to these
MOTOR   = $C088                 ; off; +1 for on
DRIVE1  = $C08A                 ; +1 for drive 2
Q6L     = $C08C
Q6H     = $C08D
Q7L     = $C08E
Q7H     = $C08F

; --- Monitor ROM ----------------------------------------------------------------------
WNDTOP  = $22
CV      = $25
RNDL    = $4E                   ; the ROM counts here while waiting for a key
BELL1   = $FBDD
VTAB    = $FC22
HOME    = $FC58

; --- Zero page ------------------------------------------------------------------------
src     = $08                   ; for unpack.s
dst     = $0A
from    = $0C
dist    = $0E
bits    = $10
slot    = $11                   ; 16 * slot of the disk controller
drive   = $12                   ; 0 or 1
rdsp    = $13                   ; stack pointer to return to after a disk error
temp    = $14
temp2   = $15
blk     = $16                   ; (2) sector of the disk: 16 * track + sector
nsecs   = $18                   ; how many
page    = $19                   ; where to put them
where   = $1A                   ; 0: main memory.  Otherwise see `rdsec`.
left    = $1B
tries   = $1C
sector  = $1D
track   = $1E
sum     = $1F

; The two places that the Z-machine is reading from, as code: see `getstream`
PC      = $50                   ; program counter
TX      = PC+STREAM             ; text
STREAM  = 20
ST_LO   = 4                     ; offsets in each
ST_HI   = 5
ST_PG   = 17                    ; page of the story (2 bytes)
ST_LOC  = 19                    ; where that is, if it's in auxiliary memory

opcode  = $78
types   = $79
nargs   = $7A
args    = $7B                   ; up to 4 operands, 2 bytes each, low byte first
a0      = args
a1      = args+2
a2      = args+4
a3      = args+6
val     = $83                   ; (2) value being read or written
sp      = $85                   ; (2) Z-machine stack: next free word
fp      = $87                   ; (2) current routine's variables, minus 2
gl0     = $89                   ; (2) globals, minus 32
gl1     = $8B                   ; (2) the same, plus 256
ptr     = $8D                   ; (2)
ptr2    = $8F                   ; (2)
obj     = $91                   ; (2) an object
prop    = $93                   ; (2) a property
objbase = $95                   ; (2) address of object 0, if there were one
rem     = $97                   ; (2) remainder
sign    = $99
num     = $9A
rnd     = $9B                   ; (2)
hand    = $9D                   ; where to look next for a page to replace

zword   = $9E                   ; (2) text being decoded
shift   = $A0                   ; alphabet for the next character
zstate  = $A1                   ; what the next Z-character means
zesc    = $A2
outmode = $A3                   ; where text goes
wlen    = $A4                   ; length of the word being collected
spaces  = $A5                   ; spaces that come before it
col     = $A6                   ; column
lines   = $A7                   ; lines printed since the last key
maxline = $A8                   ; lines that fit
msg     = $A9                   ; (2)
strm3   = $AB                   ; how many tables text is going to
sbufn   = $AC
window  = $AD                   ; nonzero: upper window
upmax   = $AE                   ; height of the upper window
uprow   = $AF
upcol   = $B0
scr     = $B1                   ; (2) a line of the screen
tbuf    = $B3                   ; (2) text buffer
pbuf    = $B5                   ; (2) parse buffer
tpos    = $B7
tend    = $B8
tmax    = $B9
wstart  = $BA
words   = $BC
dicsep  = $BD                   ; (2) dictionary: word separators
dicent  = $BF                   ; (2)   first entry
dicsize = $C1                   ;       length of an entry
dicn    = $C2                   ; (2)   number of entries
lo      = $C4                   ; (2) binary search
hi      = $C6                   ; (2)
key     = $C8                   ; (4) word being looked up
zchars  = $CC                   ; (6) its Z-characters
position = $D2                  ; saved game: which one
cksum   = $D3                   ; (2)
want    = $D6
steps   = $D7
writing = $D8                   ; bit 7: saving, not restoring
nib0    = $D9                   ; nibbles of a sector being written: the first,
lastnib = $DA                   ;   and the last
fsec    = $DB
mark    = $DC
lcy     = rdsp                  ; for lcread.s, which isn't used at the same time

; --- Boot -----------------------------------------------------------------------------
        .word   $0800, bootend - $0800
        .org    $0800
        .include "boot.s"
        .res    ($100 - (* & $FF)) & $FF
bootend:

; --- Main memory ----------------------------------------------------------------------
        .word   bootend, mainend - bootend
        .org    bootend
main    = *
        .include "write.s"
        .include "speech.s"
        .include "state.s"
        .include "text.s"
mainend:

; --- Tables, which aren't on the disk -------------------------------------------------
        .bss
        .org    (mainend + 255) & $FF00
; This page has the table for reading nibbles at $96-$FF, and other things below
; that.  `twos` must be at $2A or more, and before $80.
sixtab: .res    $2A
twos:   .res    86              ; the low two bits of each byte in a sector
want16: .res    16              ; for each sector of a track, where to put it
        .assert * <= sixtab + $96, error, "too much in this page"
        .res    $100 - (* & $FF)
bitstab: .res   256             ; see `mktabs`
secbuf: .res    256             ; a sector
nibbuf: .res    256             ; a sector as it's written
STKPGS  = 12
stack:  .res    STKPGS*256      ; the Z-machine's stack.  It gets saved with...
STORY:                          ; ...this, which has to come right after it.
STPAGE  = >STORY
MPAGES  = $C0 - STPAGE          ; pages of the story in main memory
        .assert <STORY = 0, error, "the story has to start on a page"

; --- Language card, bank 2 ------------------------------------------------------------
        .code
        .word   $D000, coreend - $D000
        .org    $D000
        .include "core.s"
        .include "object.s"
        .include "input.s"
coreend:
        .bss
        .org    (coreend + 255) & $FF00
pgtab:  .res    256             ; for page 256 on of the story: where it is, or 0
frpage: .res    256             ; for each place, which page is there (minus 256)
used:   .res    256             ; for each place, nonzero if used lately
        .assert * <= $E000, error, "bank 2 is full"

        .code
        .include "textalker.s"
