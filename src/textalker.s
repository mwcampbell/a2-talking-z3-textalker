; textalker.s - patches to Textalker 3.1.3 (TEXTALKER.OBJ, at $D000-$FFFF in bank 1
; of the language card).  Include this last; it needs speech.s.
;
; This assembles to a list of records.  Each is
;       .word address, length       followed by `length` bytes
; and build.py applies them to a pristine copy, which it checks by hash first, so
; the addresses below can be trusted.

; Replace everything from `start` up to (not including) `end`.  Space left
; over is filled with NOPs, or with zeros for free-space areas.
.macro  PATCH   start, end
        .word   start, end-start
        .org    start
        .define PATCH_END end
.endmacro
.macro  ENDPATCH fill
        .assert * <= PATCH_END, error, "patch does not fit"
        .ifblank fill
        .res    PATCH_END - *, $EA
        .else
        .res    PATCH_END - *, fill
        .endif
        .undefine PATCH_END
.endmacro

; Helpers for the keyboard patches below.  They take the place of Textalker's
; PR#0 handler ($D003), which must never be called.
        PATCH   $D682, $D6E0
; Textalker calls this before each phoneme, in place of LDA KBD.  Returns with
; the key in A, or a positive number if there isn't one.
ttstop: jsr     poll
        bit     hush
        bpl     :+
        lda     #$98            ; any key that means stop
        rts
:       lda     KBD
        rts

; This is called for each frame of a phoneme (25 milliseconds), in place of
; $E893.  It cuts the phoneme short if the speech should stop.
ttfram: jsr     $E893
        bit     hush
        bpl     :+
        lda     #0
        sta     TTFRAME
:       rts

; Textalker's "get status of speech chip", where it spends most of its time
ttstat: jsr     poll
        lda     $FD87           ; what we replaced
        jmp     $FCB6

; This is called for each character while converting text to phonemes, which
; takes a while for a long sentence.
ttconv: pha
        jsr     poll
        pla
        jmp     $E256

; This comes after Textalker's input routine has spoken what was left, and
; before it waits for a key.  Some may have been queued in the meantime.
ttnext: lda     queued
        ora     hush
        beq     :+
        jmp     ttin2
:       jmp     $D08E

; Textalker's review mode reads the keyboard by itself.
review: lda     #$80
        sta     noqueue
        jsr     $D0CA
        lda     #0
        sta     noqueue
        rts

; Textalker calls this with $80 + 16 * slot, to try each slot in turn.  Don't
; try the disk controller: it can look like an Echo.
ttslot: pha
        eor     #$80
        cmp     bootslot
        beq     @skip
        pla
        sta     $FCB0           ; what we replaced
        rts
@skip:  pla
        pla
        pla
        rts
        ENDPATCH

; Before waiting for a key, see `ttnext`.  What was here discards Control-X,
; which `poll` has already done.  This also skips the code that says the
; character under the cursor after a backspace: here that would always be a
; blank, and `erase` has already said the right thing.
        PATCH   $D056, $D063
        jmp     ttnext
        ENDPATCH

; A review mode command stores the cursor column in a DOS variable ($AA5B).
; There's no DOS here, so that address could be used for anything.
        PATCH   $D389, $D38C
        ENDPATCH

; Keyboard handling; see `poll`.
        PATCH   $D0BF, $D0C2
        jsr     review
        ENDPATCH
        PATCH   $D5F4, $D5F7
        jsr     review
        ENDPATCH
        PATCH   $E211, $E214
        jsr     ttconv
        ENDPATCH
        PATCH   $E763, $E766
        jsr     ttstop
        ENDPATCH
        PATCH   $E793, $E795    ; always stop when told to
        ENDPATCH
        PATCH   $E7DA, $E7DD
        jsr     ttfram
        ENDPATCH
        PATCH   $FCB3, $FCB6
        jmp     ttstat
        ENDPATCH

        PATCH   $FD3A, $FD3D
        jsr     ttslot
        ENDPATCH

; The exits that used to go to the routines TEXTALKER.RAM put in DOS.
        PATCH   $D3B7, $D3BA
        jmp     ttkey
        ENDPATCH
        PATCH   $D66F, $D675
        jmp     ttdone
        jmp     ttscr
        ENDPATCH

; Textalker bug: it saves $EB and $EC but restores both into $EC.  With this
; fixed, a program can use both.
        PATCH   $D8AA, $D8AB
        .byte   $EB
        ENDPATCH

        PATCH   $FFFA, $10000
        .word   ttint, ttreset, ttint
        ENDPATCH
