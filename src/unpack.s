; unpack.s - decompressor for the format that lz.py makes, and describes.
;
; The data is read from `src`, which is left after the end, so that several can
; follow each other.  Whatever is being unpacked to must be readable too, because
; it copies from there.
;
; The program defines these 9 bytes of zero page before including this:
;   src   next byte of compressed data
;   dst   where the next byte goes
;   from  where a match is being copied from
;   dist  distance back, minus 1
;   bits  (1 byte) bits not used yet, then a 1, then zeros

; Get a bit in the carry; keeps A and X.  This is most of the work, so it isn't
; a subroutine.
.macro  getbit
        asl     bits
        bne     *+5
        jsr     refill
.endmacro

; Unpack to page X.  Y is 0 except while copying.
unpack: stx     dst+1
        ldy     #0
        sty     dst
        lda     #$80
        sta     bits

@lits:  jsr     gamma
@lit:   lda     (src),y
        sta     (dst),y
        iny
        dex
        bne     @lit
        tya
        clc
        adc     src
        sta     src
        bcc     :+
        inc     src+1
:       jsr     advance
        getbit
        bcs     @match
        jsr     gamma           ; repeat

@copy:  lda     dst             ; from = dst - dist - 1
        clc
        sbc     dist
        sta     from
        lda     dst+1
        sbc     dist+1
        sta     from+1
@byte:  lda     (from),y
        sta     (dst),y
        iny
        dex
        bne     @byte
        jsr     advance
        getbit
        bcc     @lits

@match: jsr     gamma           ; high part of the distance, plus 1
        inx
        beq     done            ; it was 255
        dex
        dex
        txa
        lsr
        sta     dist+1
        tya                     ; 0
        ror
        sta     dist
        jsr     nextbyt
        lsr                     ; the carry is the first bit of the length
        php
        ora     dist
        sta     dist
        plp
        jsr     gamma2
        inx
        bne     @copy           ; always

; dst += Y, Y = 0
advance:
        tya
        clc
        adc     dst
        sta     dst
        bcc     :+
        inc     dst+1
:       ldy     #0
        rts

; Get a number in X.  gamma2 is for when the first bit is already in the carry.
gamma:  getbit
gamma2: lda     #1
@next:  bcs     @end
        getbit
        rol
        getbit
        jmp     @next
@end:   tax
done:   rts

; `bits` is empty: get 8 more, and put the first in the carry.  Keeps A and X.
refill: pha
        jsr     nextbyt
        rol                     ; the 1 that marked the end comes back in
        sta     bits
        pla
        rts

; Get a byte in A; keeps X and the carry
nextbyt:
        lda     (src),y
        inc     src
        bne     :+
        inc     src+1
:       rts
