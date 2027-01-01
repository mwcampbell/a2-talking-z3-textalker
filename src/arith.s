; arith.s - division and random numbers.  This is a part of core.s that's in main memory, to
; fill up the space that's left after boot.s.

; sign = bit 7: operand 0 was negative; bit 6: their signs were different.  Then divide them
; as positive numbers.
sdivide:
        lda     a0+1
        eor     a1+1
        asl                     ; carry = they're different
        lda     a0+1
        and     #$80
        bcc     :+
        ora     #$40
:       sta     sign
        ldx     #a0
        jsr     absval
        ldx     #a1
        jsr     absval

; rem = a0 mod a1; a0 = a0 / a1
divide: lda     a1
        ora     a1+1
        beq     @zero
        stz     rem
        stz     rem+1
        ldy     #16
@bit:   asl     a0
        rol     a0+1
        rol     rem
        rol     rem+1
        sec
        lda     rem
        sbc     a1
        tax
        lda     rem+1
        sbc     a1+1
        bcc     :+
        stx     rem
        sta     rem+1
        inc     a0
:       dey
        bne     @bit
        rts
@zero:  ldx     #<divmsg
        ldy     #>divmsg
        jmp     fatal
divmsg: .byte   "The story divided by zero.", 0

; Negate the number at X in the zero page, if it's negative; or anyway
absval: lda     1,x
        bpl     :+
negate: sec
        lda     #0
        sbc     0,x
        sta     0,x
        lda     #0
        sbc     1,x
        sta     1,x
:       rts

; Mix in something unpredictable: how long the ROM has waited for keys
stir:   lda     RNDL
        eor     rnd
        sta     rnd
        lda     RNDL+1
        eor     rnd+1
        sta     rnd+1
        rts

; Get the next number in `rnd`, and its high byte in A.  This is a 16-bit xorshift generator,
; with shifts of 7, 9 and 8: see George Marsaglia, "Xorshift RNGs", 2003.
random: lda     rnd
        ora     rnd+1
        bne     :+
        inc     rnd             ; it would stay at 0
:       lda     rnd+1           ; x ^= x << 7
        lsr
        lda     rnd
        ror
        eor     rnd+1
        sta     rnd+1           ; (that's the high byte; the low one gets bit 0, as
        ror                     ; bit 7, and then the high byte >> 1: x ^= x >> 9)
        eor     rnd
        sta     rnd
        eor     rnd+1           ; x ^= x << 8
        sta     rnd+1
        rts
