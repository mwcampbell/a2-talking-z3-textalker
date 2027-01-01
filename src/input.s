; input.s - reading a command, and finding its words in the dictionary

; sread: operand 0 is where to put the text, and operand 1 is where to put the words
opread: jsr     showall
        jsr     status
        jsr     stir
        clc
        lda     a0
        sta     tbuf
        lda     a0+1
        adc     #STPAGE
        sta     tbuf+1
        clc
        lda     a1
        sta     pbuf
        lda     a1+1
        adc     #STPAGE
        sta     pbuf+1

; The text buffer has the longest length it can hold, plus 1, and then the text, with 0 after
; it
        lda     (tbuf)
        dec
        sta     tmax
        stz     tend            ; the last character is at (tbuf),tend
@key:   stz     lines
        jsr     pkey
        cmp     #$0D
        beq     @done
        cmp     #$08
        beq     @erase
        cmp     #$7F
        beq     @erase
        cmp     #' '
        bcc     @key
        ldy     tend
        cpy     tmax
        bcs     @key
        iny
        sty     tend
        pha
        jsr     lower
        sta     (tbuf),y
        pla
        jsr     psay
        bra     @key
@erase: ldy     tend
        beq     @key
        lda     (tbuf),y
        dec     tend
        jsr     perase
        bra     @key
@done:  jsr     endline
        ldy     tend
        iny
        lda     #0
        sta     (tbuf),y

; Now split it into words
        lda     STORY+8         ; the dictionary: a list of separators with its length, and
        sta     ptr2+1          ; then the length of each entry, and how many there are
        lda     STORY+9
        sta     ptr2
        jsr     rdnext
        sta     num
        lda     ptr2
        sta     dicsep
        lda     ptr2+1
        sta     dicsep+1
        ldx     num
        beq     @size
:       jsr     rdnext
        sta     seps-1,x
        dex
        bne     :-
@size:  jsr     rdnext
        sta     dicsize
        jsr     rdword
        sta     dicn
        stx     dicn+1
        inc     ptr2
        bne     :+
        inc     ptr2+1
:       lda     ptr2
        sta     dicent
        lda     ptr2+1
        sta     dicent+1

        stz     words
        ldy     #1
@word:  cpy     tend
        beq     :+
        bcs     @end
:       lda     (tbuf),y
        cmp     #' '
        bne     @start
        iny
        bra     @word
@start: sty     wstart
        jsr     issep           ; a separator is a word by itself
        bcs     @one
@more:  iny
        cpy     tend
        beq     :+
        bcs     @got
:       lda     (tbuf),y
        cmp     #' '
        beq     @got
        jsr     issep
        bcc     @more
        bra     @got
@one:   iny
@got:   lda     words           ; is there room for another?
        cmp     (pbuf)
        bcs     @end
        inc     words
        sty     tpos
        jsr     encode6
        jsr     lookup
        lda     words           ; each has its address, length and position
        asl
        bcs     @far
        asl
@far:   tay                     ; 4 * words - 2
        bcs     @end
        dey
        dey
        lda     ptr2+1
        sta     (pbuf),y
        iny
        lda     ptr2
        sta     (pbuf),y
        iny
        sec
        lda     tpos
        sbc     wstart
        sta     (pbuf),y
        iny
        lda     wstart
        sta     (pbuf),y
        ldy     tpos
        bra     @word
@end:   ldy     #1
        lda     words
        sta     (pbuf),y
        jmp     next

; Get the next byte at `ptr2`.  Keeps X and Y.
rdnext: jsr     rdbyte
        inc     ptr2
        bne     :+
        inc     ptr2+1
:       rts

; Is A a separator?  If so, the carry is set.  Keeps A and Y.
issep:  ldx     num
        beq     @no
:       cmp     seps-1,x
        beq     @yes
        dex
        bne     :-
@no:    clc
@yes:   rts

lower:  cmp     #'A'
        bcc     @rts
        cmp     #'Z'+1
        bcs     @rts
        ora     #$20
@rts:   rts

; Encode the word from (tbuf),wstart up to tpos as dictionary entries are: 6 Z-characters, in
; `key`.
encode6:
        ldx     #5
        lda     #5              ; it's padded with these
:       sta     zchars,x
        dex
        bpl     :-
        ldx     #0
        ldy     wstart
@next:  lda     (tbuf),y
        cmp     #'a'
        bcc     @symbol
        cmp     #'z'+1
        bcs     @symbol
        sbc     #'a'-6-1        ; (the carry is clear)
        jsr     @put
@more:  iny
        cpy     tpos
        bcc     @next

        ldy     #0              ; two words, of three each
        ldx     #0
:       lda     zchars+1,x
        sta     temp
        lda     zchars,x
        asl     temp
        asl     temp
        asl     temp
        asl     temp
        rol
        asl     temp
        rol
        sta     key,y
        lda     temp
        ora     zchars+2,x
        sta     key+1,y
        iny
        iny
        ldx     #3
        cpy     #4
        bcc     :-
        lda     key+2           ; this marks the end
        ora     #$80
        sta     key+2
        rts

@symbol:
        phy
        ldy     #ALPHA2N-1
:       cmp     alpha2,y
        beq     @in
        dey
        bne     :-
        pha                     ; it isn't in the alphabet
        lda     #5
        jsr     @put
        lda     #6
        jsr     @put
        pla
        pha
        lsr
        lsr
        lsr
        lsr
        lsr
        jsr     @put
        pla
        and     #31
        bra     @last
@in:    lda     #5
        jsr     @put
        tya
        clc
        adc     #6
@last:  jsr     @put
        ply
        bra     @more
@put:   cpx     #6
        bcs     :+
        sta     zchars,x
        inx
:       rts
ALPHA2N = 26

; Look up `key` in the dictionary.  Its address ends up in `ptr2`, or 0 if it's not there.
; The entries are in order.
lookup: stz     lo
        stz     lo+1
        lda     dicn
        sta     hi
        lda     dicn+1
        sta     hi+1
@next:  lda     lo              ; done when lo = hi
        cmp     hi
        lda     lo+1
        sbc     hi+1
        bcs     notfound
        clc                     ; a1 = the middle
        lda     lo
        adc     hi
        sta     a1
        lda     lo+1
        adc     hi+1
        lsr
        sta     a1+1
        ror     a1
        jsr     entry
        beq     found
        bcc     @below
        lda     a1              ; the word comes later
        inc
        sta     lo
        lda     a1+1
        sta     lo+1
        lda     lo
        bne     @next
        inc     lo+1
        bra     @next
@below: lda     a1
        sta     hi
        lda     a1+1
        sta     hi+1
        bra     @next

notfound:
        stz     ptr2
        stz     ptr2+1
found:  rts

; Compare `key` with entry a1 of the dictionary.  Returns with Z set if they're the same, and
; ptr2 = its address.  Otherwise, the carry is set if `key` comes later.
entry:  stz     ptr2            ; multiply a1 by the size of an entry
        stz     ptr2+1
        lda     a1
        sta     rem
        lda     a1+1
        sta     rem+1
        lda     dicsize
@mul:   lsr
        bcc     @shift
        pha
        clc
        lda     ptr2
        adc     rem
        sta     ptr2
        lda     ptr2+1
        adc     rem+1
        sta     ptr2+1
        pla
@shift: asl     rem
        rol     rem+1
        tax
        bne     @mul
        clc
        lda     ptr2
        adc     dicent
        sta     ptr2
        sta     rem
        lda     ptr2+1
        adc     dicent+1
        sta     ptr2+1
        sta     rem+1
        ldx     #0
@byte:  jsr     rdnext
        sta     temp
        lda     key,x
        cmp     temp
        bne     @rts
        inx
        cpx     #4
        bcc     @byte
        lda     rem             ; go back to the start
        sta     ptr2
        lda     rem+1
        sta     ptr2+1
        lda     #0
@rts:   rts

seps    = $0290                 ; word separators, of which there can't be many
