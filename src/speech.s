; speech.s - the bridge between a program and Textalker 3.1.3: character output and
; input, type-ahead, and deciding when to speak.  Include this in the program's
; code, which has to be in main memory ($0200-$BFFF), because this switches the
; ROM and the language card in and out.
;
; The program uses these.  All of them keep X and Y, except spinit and getkey.
;
;   spinit  Hook up Textalker, which has to be in the language card already.  Set
;           `bootslot` first.
;   spfast  Switch to the faster speech (like Control-E C).
;   say     Show and speak the ASCII character in A.  Return ($0D) is the end of a
;           paragraph: Textalker speaks what it has, and pauses.
;   wrapnl  Start a new line on the screen because of word wrap.  For speech, this
;           is a space.  Don't also `say` the space that the line was broken at.
;   flush   Have Textalker speak what it has now.
;   quiet   After this, `say` only shows things, until...
;   aloud   ...this.
;   erasech Erase the character before the cursor, and speak it.  It's in A.
;   getkey  Wait for a key, showing a cursor: returns it in A, with bit 7 set.
;           Textalker first speaks what it has.  While this waits, Control-L enters
;           review mode, and Control-E starts a command.
;   forget  Flush, then drop any keys that have been typed.
;   poll    Look for a key and put it in the queue.  Call this often during long
;           computations, or keys typed then will be lost.  Changes A.

; --- Monitor ROM and hardware ----------------------------------------------
CH      = $24                   ; cursor column
BASL    = $28                   ; address of the cursor's line
CSWL    = $36                   ; character output vector
KSWL    = $38                   ; character input vector
KBD     = $C000                 ; bit 7 set: a key is waiting
KBDSTRB = $C010                 ; access to accept it
RDC3ROM = $C017                 ; bit 7 clear: 80-column firmware is present
ROMINWR = $C089                 ; read ROM, write language card (read twice)
ROMIN   = $C08A                 ; read ROM, language card protected
LCBANK1 = $C08B                 ; read and (read twice) write language card
ROMID   = $FBB3                 ; $EA = II Plus, $06 = IIe and later
RDKEY   = $FD0C
KEYIN   = $FD1B
COUT    = $FDED
COUT1   = $FDF0
IDROUT  = $FE1F                 ; returns carry clear on a IIGS

; --- Textalker ---------------------------------------------------------------
TTOUT   = $D006                 ; character output (after PHA, card switched in)
TTIN    = $D009                 ; character input (likewise)
TTFIND  = $FCD6                 ; find the speech hardware
TT80COL = $FD83                 ; nonzero: machine may be in 80-column mode
TTIIE   = $FD84                 ; nonzero: IIe or later
TTIIGS  = $FD85                 ; nonzero: IIGS
TTWORD  = $FD9C                 ; nonzero: in the middle of a word
TTCOUNT = $FD9E                 ; number of characters waiting to be spoken
TTWSTRT = $FDA6                 ; where that word starts
TTRATE  = $FFB1                 ; 0: expanded (slow), $FF: compressed (fast)
TTFRAME = $FFC9                 ; frames left in this phoneme

; Values for `route`, which says where output goes
BOTH    = $00
SCREEN  = $40                   ; don't speak it
SPEECH  = $80                   ; don't show it

FLUSH   = $80                   ; makes Textalker speak what it has; invisible

; --- Startup -----------------------------------------------------------------

spinit: lda     ROMINWR         ; set the flags that tell Textalker about this
        lda     ROMINWR         ; machine
        lda     ROMID
        cmp     #$EA
        beq     @find
        sta     TTIIE           ; any nonzero value will do
        sec
        jsr     IDROUT
        bcs     @notgs
        lda     #1
        sta     TTIIGS
@notgs: lda     RDC3ROM
        bmi     @find
        lda     #1
        sta     TT80COL
@find:  lda     LCBANK1
        lda     LCBANK1
        jsr     TTFIND
        lda     ROMIN
        lda     #<ttout
        sta     CSWL
        lda     #>ttout
        sta     CSWL+1
        lda     #<ttin
        sta     KSWL
        lda     #>ttin
        sta     KSWL+1
        rts

spfast: lda     LCBANK1         ; sending Control-E C would be ignored if more
        lda     LCBANK1         ; keys have been typed
        lda     #$FF
        sta     TTRATE
        lda     ROMIN
        rts

; --- Type-ahead --------------------------------------------------------------
;
; The Apple II remembers only the last key pressed.  As it comes, Textalker
; looks at the keyboard once per phoneme while it's speaking, so anyone typing
; at a normal speed, and having each character spoken, would lose some.  So
; keys that are typed during speech are put in a queue.
;
; As usual with Textalker, pressing a key stops the speech, except for the
; space bar.  Control-X stops it without being taken as input.  Once stopped,
; it stays silent until the next time that the program wants a key.
;
; Other control keys stay where they are for Textalker to find.

QMAX    = 32

poll:   bit     noqueue
        bmi     @none
        lda     KBD
        bpl     @none
        cmp     #$98            ; Control-X
        beq     @stop
        cmp     #$A0
        bcs     @add
        cmp     #$8D
        beq     @add
        cmp     #$88            ; left arrow
        bne     @none
@add:   stx     pollx
        ldx     queued
        cpx     #QMAX
        bcs     @full
        sta     queue,x
        inc     queued
        bit     KBDSTRB
        ldx     pollx
        cmp     #$A0
        beq     @none
@stop:  bit     KBDSTRB
        lda     #$80
        sta     hush
@none:  rts
@full:  ldx     pollx
        rts

; The rest of `ttin`, for when speech was stopped or keys are in the queue.
; The character to put back on the screen at the cursor is on the stack.
ttin2:  lda     #0
        sta     hush
        ldx     queued
        bne     @key
        jmp     TTIN            ; no key: it was Control-X
@key:   lda     ROMIN
        pla
        ldy     CH
        sta     (BASL),y
        lda     queue
        pha
        ldx     #0
@shift: lda     queue+1,x
        sta     queue,x
        inx
        cpx     queued
        bcc     @shift
        dec     queued
        beq     @last
        ldx     queued          ; stay quiet if there's more than spaces left
@look:  lda     queue-1,x
        cmp     #$A0
        bne     @more
        dex
        bne     @look
        beq     @last
@more:  lda     #$80
        sta     hush
@last:  pla
        rts

forget: jsr     flush
        bit     KBDSTRB
        lda     #0
        sta     queued
        sta     hush
        rts

getkey  = RDKEY

; --- Output and input vectors --------------------------------------------------
; These, and the exits below, do the same job as the routines that TEXTALKER.RAM
; patches into DOS.

ttout:  pha                     ; CSWL points here
        jsr     poll
        bit     hush
        bmi     @quiet
        bit     route
        bvs     @show
        lda     LCBANK1
        jmp     TTOUT
@quiet: bit     route           ; was it only for speech?
        bmi     @drop
@show:  pla
        jmp     COUT1
@drop:  pla
        rts

ttin:   pha                     ; KSWL points here
        jsr     poll
        lda     LCBANK1
        lda     LCBANK1
        lda     queued
        ora     hush
        beq     @wait
        lda     #0              ; don't say what hasn't been said yet
        sta     TTCOUNT
        sta     TTWORD
        sta     TTWSTRT
        jmp     ttin2
@wait:  jmp     TTIN

ttscr:  lda     ROMIN           ; Textalker exits here to show a character
        pla
        bit     route
        bmi     @hide
        jmp     COUT1
@hide:  rts

ttdone: lda     ROMIN           ; Textalker exits here if it's not to be shown
        pla
        rts

ttkey:  lda     ROMIN           ; Textalker exits here to get a key
        pla
        jmp     KEYIN

ttreset:                        ; reset vector for the language card.  Only a
        lda     ROMIN           ; II Plus would use it; a IIe resets to ROM.
        jmp     ($FFFC)

ttint:  rti                     ; NMI and IRQ vectors for the language card

; --- When to speak -------------------------------------------------------------
;
; Textalker speaks whenever it gets a carriage return, and pauses there, so it
; mustn't see the ones that come from word wrap.  Instead, it's told to speak at
; the end of each sentence.

say:    bit     route
        bvc     :+
        jmp     putc            ; it isn't being spoken
:       cmp     #$0D
        bne     @char
        jsr     putc
        jmp     clrsay

@char:  cmp     #' '
        bne     @put
        lda     count           ; Textalker speaks a character by itself as a
        beq     @lead           ; letter, so don't start with a space: the
        lda     #' '            ; prompt "> " would be "greater than, space"
@put:   sta     char
        jsr     putc
        inc     count
        lda     char
        cmp     #' '
        beq     @space
        cmp     #'>'            ; Textalker speaks these two right away if
        beq     @prompt         ; they come first
        cmp     #']'
        beq     @prompt
@other: stx     savex
        ldx     #punctn-1
@find:  cmp     punct,x
        beq     @found
        dex
        bpl     @find
        bmi     @plain          ; always
@found: cpx     #closers
        bcc     @x              ; closing quote etc.: no change
        cpx     #enders
        bcs     @end            ; end of sentence
        lda     count           ; comma etc.: a good place to break up a
        cmp     #100            ; sentence, but only if it's a long one
        bcs     @end
@plain: lda     #0
        beq     @set            ; always
@end:   lda     #$FF
@set:   sta     ended
@x:     ldx     savex
        rts

@lead:  bit     route
        bmi     @rts            ; it was only for Textalker
        jsr     quiet
        lda     #' '
        jsr     putc
        jmp     aloud
@rts:   rts

@prompt:
        lda     count
        cmp     #1
        beq     clrsay
        bne     @other          ; always (the character no longer matters)

@space: bit     ended
        bmi     flush
        lda     count           ; Textalker's buffer holds 240, including marks
        cmp     #160            ; that it adds to some words.  Don't let it
        bcs     flush           ; fill up in the middle of a word.
        rts

punct:  .byte   "\"')"
closers = * - punct
        .byte   ",;:-"
enders  = * - punct
        .byte   ".!?"
punctn  = * - punct

flush:  lda     #FLUSH
        jsr     COUT
clrsay: lda     #0
        sta     count
        sta     ended
        rts

wrapnl: bit     route
        bvs     @quiet          ; nothing is being spoken anyway
        jsr     quiet
        lda     #$0D
        jsr     putc
        lda     #SPEECH
        sta     route
        lda     #' '
        jsr     say
        jmp     aloud
@quiet: lda     #$0D

putc:   ora     #$80            ; show and speak the character in A
        jmp     COUT

; (A single character is spoken when the next key is asked for.)
erasech:
        pha
        jsr     quiet
        lda     #$08
        jsr     putc
        lda     #' '
        jsr     putc
        lda     #$08
        jsr     putc
        lda     #SPEECH
        sta     route
        pla
        jsr     putc
aloud:  lda     #BOTH
        beq     setrt           ; always
quiet:  lda     #SCREEN
setrt:  sta     route
        rts

; --- Variables -----------------------------------------------------------------
bootslot: .byte $60             ; 16 * slot of the disk controller
route:  .byte   BOTH            ; where output goes
queued: .byte   0               ; number of keys in the queue
hush:   .byte   0               ; bit 7: no speech until the next input
noqueue: .byte  0               ; bit 7: leave the keyboard alone (review mode)
pollx:  .byte   0
char:   .byte   0
ended:  .byte   0               ; bit 7: speak at the next space
count:  .byte   0               ; characters since Textalker last spoke
savex:  .byte   0
queue:  .res    QMAX
