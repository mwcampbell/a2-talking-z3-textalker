; text.s - printing: Z-strings, numbers, word wrap, (MORE), the status line and the
; upper window.  This is in main memory, and calls speech.s.

; --- Calling speech.s -----------------------------------------------------------------
;
; The rest of the interpreter needs bank 2 of the language card, but speech.s needs the
; ROM, and leaves that switched in.  Also, Textalker leaves 80STORE on, which would keep us
; from using $0400-$07FF in auxiliary memory.  So everything in speech.s but `poll` has to
; be called through one of these.

psay:   bit     ROMIN           ; say A
        jsr     say
core:   bit     LCBANK2
        bit     LCBANK2
        sta     STORE80
        rts

pkey:   bit     ROMIN           ; get a key in A, without bit 7
        jsr     getkey
        and     #$7F
        pha
        jsr     clrsay          ; Textalker has spoken everything now
        pla
        bra     core

perase: bit     ROMIN           ; erase the character in A
        jsr     erasech
        bra     core

pforget:
        bit     ROMIN           ; drop any keys typed until now
        jsr     forget
        bra     core

beep:   bit     ROMIN
        jsr     BELL1
        bra     core

; Start a new line on the screen without a pause in the speech.  `wrapnl` is for when
; this is between words, and `pbreak` for when it's inside one.
pwrap:  bit     ROMIN
        jsr     wrapnl
        bra     newline
pbreak: bit     ROMIN
        jsr     quiet
        lda     #$0D
        jsr     say
        jsr     aloud
newline:
        stz     col
        inc     lines
        bra     core

; --- Output ---------------------------------------------------------------------------
;
; Where text goes: `outmode` is one of these.
OUTSCR  = 0                     ; the lower window, and speech
OUTUP   = 1                     ; the upper window
OUTBUF  = 2                     ; `sbuf`, for the status line
OUTMEM  = 3                     ; the table that's on top of `tables3`

WIDTH   = 39                    ; the ROM starts a new line by itself after column 40

; Print the ZSCII character in A.  Uses A, X and Y.
zout:   ldx     outmode
        bne     zother
        cmp     #$0D
        beq     @nl
        cmp     #$7F
        bcs     accent
        cmp     #' '
        bcc     zrts
        beq     zspace
        bra     addword
@nl:    jmp     znl
addword:
        ldx     wlen            ; collect a word
        sta     wbuf,x
        inc     wlen
        cpx     #WIDTH-1
        bcc     zrts
        jsr     putword         ; it's wider than the screen
        jmp     pbreak
zspace: jsr     putword
        inc     spaces
zrts:   rts
zother: dex
        bne     :+
        jmp     upout
:       dex
        bne     memout
        ldx     sbufn
        cpx     #SBUFMAX
        bcs     zrts
        sta     sbuf,x
        inc     sbufn
        rts

; Accented letters and other symbols in ZSCII, as the nearest thing that there is
accent: sbc     #155
        cmp     #accentn
        bcs     none
        tax
        lda     accents,x
        bra     addword
accents: .byte  "aouAOUs\"\"eiyEIaeiouyAEIOUYaeiouAEIOUaeiouAEIOUaAoOanoANOaAcCtdTDLoO!?"
accentn = * - accents

; Output stream 3
memout: pha
        jsr     top3            ; the table starts with the count
        ldy     #1
        lda     (ptr),y
        clc
        adc     #1
        sta     (ptr),y
        tax
        lda     (ptr)
        adc     #0
        sta     (ptr)
        adc     ptr+1           ; and the count is where the next character goes
        sta     ptr+1
        txa
        tay
        iny
        bne     :+
        inc     ptr+1
:       pla
        sta     (ptr),y
none:   rts

; ptr = address of the table that output stream 3 is writing to
top3:   lda     strm3
        asl
        tax
        lda     tables3-2,x
        sta     ptr
        lda     tables3-1,x
        sta     ptr+1
        rts

; Print a new line
znl:    jsr     putword
        stz     spaces
        jsr     more
        lda     #$0D
        jsr     psay
        jmp     newline

; Print the word that's been collected, and the spaces before it
putword:
        lda     wlen
        beq     none
        clc
        adc     spaces
        bcs     @wrap
        adc     col
        bcs     @wrap
        cmp     #WIDTH+1
        bcc     @spaces
@wrap:  stz     spaces
        lda     col
        beq     @spaces
        jsr     more
        jsr     pwrap
@spaces:
        jsr     more
        jsr     putspc
        ldx     #0
@next:  lda     wbuf,x
        jsr     psay
        inc     col
        inx
        cpx     wlen
        bcc     @next
        stz     wlen
        rts

putspc: lda     spaces          ; print the spaces
        beq     @rts
@next:  lda     #' '
        jsr     psay
        inc     col
        dec     spaces
        bne     @next
@rts:   rts

; Show everything that's been printed so far.  (Textalker speaks the last of it when
; a key is asked for.)
showall:
        jsr     putword
        lda     spaces
        cmp     #10             ; don't get carried away
        bcc     putspc
        lda     #1
        sta     spaces
        bra     putspc

; If the screen is full of text that the player hasn't had time to read, wait.
more:   lda     lines
        cmp     maxline
        bcc     @rts
        ldx     #<moremsg
        ldy     #>moremsg
        jsr     puts
        jsr     pkey
        stz     CH
        lda     #$A0
        ldy     #39
:       sta     (BASL),y
        dey
        bpl     :-
        stz     lines
@rts:   rts
moremsg: .byte  "(MORE)", 0

; Say the message at Y:X as it is, up to a 0.  "|" makes a new line on the screen only,
; and a Return makes one for both.
puts:   stx     msg
        sty     msg+1
        ldy     #0
@next:  lda     (msg),y
        beq     @rts
        iny
        cmp     #'|'
        beq     @wrap
        jsr     psay
        bra     @next
@wrap:  jsr     pwrap
        bra     @next
@rts:   rts

; Say the message at Y:X on a line of its own.  This is for the interpreter's own
; messages, and can happen in the middle of the game's output.
report: jsr     ask
endline:
        lda     #$0D
        jsr     psay
        stz     col
        stz     lines
        rts

; The same, but stay on that line
ask:    phx
        phy
        lda     col
        beq     :+
        jsr     endline
:       ply
        plx
        jmp     puts

; --- Numbers --------------------------------------------------------------------------
;
; Print `val` as a signed number
pnum:   lda     val+1
        bpl     punum
        lda     #'-'
        jsr     zout
        sec
        lda     #0
        sbc     val
        sta     val
        lda     #0
        sbc     val+1
        sta     val+1
punum:  ldy     #8              ; each power of 10
        stz     num             ; nonzero once there's been a digit
@power: ldx     #'0'
@sub:   lda     val
        cmp     tens,y
        lda     val+1
        sbc     tens+1,y
        bcc     @digit
        sta     val+1
        lda     val
        sbc     tens,y
        sta     val
        inx
        bra     @sub
@digit: cpx     #'0'
        bne     @print
        lda     num
        bne     @print
        tya
        bne     @skip           ; but always print the last one
@print: inc     num
        phy
        txa
        jsr     zout
        ply
@skip:  dey
        dey
        bpl     @power
        rts
tens:   .word   1, 10, 100, 1000, 10000

; --- Z-strings ------------------------------------------------------------------------
;
; Print the string that the TX stream is at, and leave that after the end.  This calls
; itself to print an abbreviation.
ztext:  stz     shift
        stz     zstate
@word:  jsr     TX
        sta     zword+1
        jsr     TX
        sta     zword
        lda     zword+1
        lsr
        lsr
        and     #31
        jsr     zchar
        lda     zword+1
        sta     temp2
        lda     zword
        asl
        rol     temp2
        asl
        rol     temp2
        asl
        rol     temp2
        lda     temp2
        and     #31
        jsr     zchar
        lda     zword
        and     #31
        jsr     zchar
        bit     zword+1
        bpl     @word
        rts

; Values of `zstate`, besides 0, and 1-3 for an abbreviation
ESC1    = 4                     ; the high part of a ZSCII character is next
ESC2    = 5                     ; the low part

; Take the next Z-character, in A
zchar:  ldx     zstate
        bne     @state
        cmp     #6
        bcc     @low
        ldx     shift
        bne     @shift
        adc     #'a'-6-1        ; (the carry is set)
@out:   jmp     zout
@shift: stz     shift
        dex
        bne     @a2
        adc     #'A'-6-1
        jmp     zout
@a2:    tax
        lda     alpha2-6,x
        bne     @out
        lda     #ESC1
        sta     zstate
        rts

@low:   tax
        beq     @space
        cmp     #4
        bcs     @sh
        sta     zstate
        rts
@sh:    sbc     #3              ; 4 is for capitals, and 5 for symbols
        sta     shift
        rts
@space: stz     shift
        lda     #' '
        jmp     zout

@state: cpx     #ESC1
        bcc     @abbr
        bne     @esc2
        sta     zesc
        inc     zstate
        rts
@esc2:  sta     temp
        stz     zstate
        lda     zesc
        asl
        asl
        asl
        asl
        asl
        ora     temp
        jmp     zout

; An abbreviation: number 32 * (X - 1) + A
@abbr:  stz     zstate
        stz     shift
        dex
        beq     @index
        clc
:       adc     #32
        dex
        bne     :-
@index: asl                     ; each entry in the table is a word address
        adc     STORY+$19
        sta     ptr2
        lda     #0
        adc     STORY+$18
        sta     ptr2+1
        jsr     rdword
        sta     temp
        stx     temp2
        ldy     #4              ; put the place we're at on the stack
@push:  ldx     savetx,y
        lda     0,x
        pha
        dey
        bpl     @push
        lda     temp
        ldx     temp2
        jsr     settx2
        jsr     ztext
        ldy     #0
@pull:  ldx     savetx,y
        pla
        sta     0,x
        iny
        cpy     #5
        bcc     @pull
        stz     shift           ; it may have ended with shifts, for padding
        stz     zstate
        ldx     #TX
        jmp     getstream
savetx: .byte   zword, zword+1, TX+ST_LO, TX+ST_PG, TX+ST_PG+1

; The third alphabet; 0 introduces a ZSCII character
alpha2: .byte   0, $0D, "0123456789.,!?_#'\"/\\-:()"

; Start TX at the packed address (or word address) X:A
settx2: sta     TX+ST_LO
        txa
        ldx     #0
        asl     TX+ST_LO
        rol
        bcc     :+
        inx
:       stx     TX+ST_PG+1
        sta     TX+ST_PG
        ldx     #TX
        jmp     getstream

; ...or at the byte address X:A
settx:  sta     TX+ST_LO
        stx     TX+ST_PG
        stz     TX+ST_PG+1
        ldx     #TX
        jmp     getstream

; Print the name of object A
pobj:   tax
        beq     noname
        jsr     objprop
        lda     (prop)
        beq     noname
        lda     prop
        sec
        sbc     #<STORY
        tay
        lda     prop+1
        sbc     #>STORY
        tax
        tya
        inc
        bne     settx1
        inx
settx1: jsr     settx
        jmp     ztext
noname: rts

; --- The screen -----------------------------------------------------------------------
;
; scr = address of line A
line:   pha
        and     #7
        lsr
        ora     #4
        sta     scr+1
        lda     #0
        ror
        sta     scr
        pla
        and     #$18            ; + 40 for each 8 lines
        sta     temp
        asl
        asl
        ora     temp
        ora     scr
        sta     scr
        rts

; Show the status line: line A, in inverse, without speaking it.
status: lda     outmode
        pha
        lda     #OUTBUF
        sta     outmode
        stz     sbufn
        lda     STORY+1         ; the right side: is it a score or a time?
        and     #2
        bne     @time
        ldx     #0
@score: lda     scoremsg,x
        phx
        jsr     zout
        plx
        inx
        cpx     #scoren
        bcc     @score
        ldy     #34
        jsr     gword
        jsr     pnum
        lda     #'/'
        jsr     zout
        ldy     #36
        jsr     gword
        jsr     punum
        bra     @right
@time:  ldy     #34
        jsr     gword
        lda     val
        cmp     #12
        php                     ; carry set: pm
        bcc     :+
        sbc     #12
:       bne     :+
        lda     #12
:       sta     val
        jsr     pnum
        lda     #':'
        jsr     zout
        ldy     #36
        jsr     gword
        lda     val
        cmp     #10
        bcs     :+
        lda     #'0'
        jsr     zout
:       jsr     pnum
        lda     #' '
        jsr     zout
        lda     #'p'
        plp
        bcs     :+
        lda     #'a'
:       jsr     zout
        lda     #'m'
        jsr     zout

@right: lda     #0
        jsr     line
        ldy     #39             ; copy it to the right edge
        lda     #' '
        sta     (scr),y
        dey
        ldx     sbufn
@copy:  dex
        bmi     @left
        lda     sbuf,x
        jsr     inverse
        sta     (scr),y
        dey
        bra     @copy
@left:  sty     left            ; the last column for the name, with a space after it
        stz     sbufn
        ldy     #32
        jsr     gword
        lda     val+1
        bne     @name           ; not an object
        lda     val
        jsr     pobj
@name:  ldx     sbufn
        cpx     left
        bcc     @show
        lda     left            ; too long: end it at a space, with dots after it
        sbc     #4
        tax
@cut:   ldy     sbuf,x
        cpy     #' '
        beq     @dots
        dex
        bne     @cut
        tax                     ; there's no space
@dots:  lda     #'.'
        sta     sbuf,x
        sta     sbuf+1,x
        sta     sbuf+2,x
        inx
        inx
        inx
@show:  stx     sbufn
        lda     #' '
        sta     (scr)
        ldy     #1
        ldx     #0
@next:  cpy     left
        beq     :+
        bcs     @done
:       lda     #' '
        cpx     sbufn
        bcs     :+
        lda     sbuf,x
        inx
:       jsr     inverse
        sta     (scr),y
        iny
        bra     @next
@done:  pla
        sta     outmode
        rts
scoremsg: .byte "Score: "
scoren  = * - scoremsg

; Make the character in A inverse.  There's no inverse lower case, unless we give up the
; flashing cursor.
inverse:
        cmp     #$40
        bcc     :+
        and     #$1F
:       rts

; val = a word of the globals, counting from `gl0`
gword:  lda     (gl0),y
        sta     val+1
        iny
        lda     (gl0),y
        sta     val
        rts

; --- The upper window, which is shown but not spoken ----------------------------------
;
; Give it A lines, and clear them.  It's below the status line.
split:  cmp     #20
        bcc     :+
        lda     #20
:       sta     upmax
        pha
        jsr     showall
        pla
        inc
        sta     WNDTOP
        eor     #$FF            ; 22 - upmax
        clc
        adc     #24
        sta     maxline
@clear: lda     upmax
@next:  beq     @moved
        pha
        jsr     line
        ldy     #39
        lda     #$A0
:       sta     (scr),y
        dey
        bpl     :-
        pla
        dec
        bra     @next
@moved: lda     CV              ; keep the cursor out of it
        cmp     WNDTOP
        bcs     @count
        lda     WNDTOP
        sta     CV
        stz     CH
        stz     col
        bit     ROMIN
        jsr     VTAB
        jsr     core
@count: sec                     ; no more than this many lines are still on the screen
        lda     CV
        sbc     WNDTOP
        cmp     lines
        bcs     @rts
        sta     lines
@rts:   rts

; Print A there
upout:  cmp     #$0D
        beq     @nl
        cmp     #' '
        bcc     @rts
        cmp     #$7F
        bcs     @rts
        ldy     upcol
        cpy     #40
        bcs     @rts
        pha
        lda     uprow
        cmp     upmax
        bcs     @full
        inc
        jsr     line
        pla
        ora     #$80
        sta     (scr),y
        inc     upcol
@rts:   rts
@full:  pla
        rts
@nl:    stz     upcol
        inc     uprow
        rts

; --- Variables ------------------------------------------------------------------------
SBUFMAX = 60
sbuf    = $0200                 ; text for the status line
wbuf    = $0240                 ; the word being collected
tables3 = $0270                 ; (32) addresses of the tables for output stream 3
TABLES3 = 16
