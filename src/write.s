; write.s - writes and formats disks, for saved games.  See boot.s for reading.

; Write `nsecs` sectors, starting with `blk`, from `page` and the pages after it in main
; memory.  Returns with the carry set if it failed.  Uses A, X and Y.
;
; It takes a while to get a sector ready, so this writes every third one that comes by.
writerun:
        stz     where
        stz     wprot
        jsr     driveon
        lda     #1
        sta     retry
@track: jsr     plan
@seek:  lda     #TRIES
        sta     tries
        jsr     blktrk
        jsr     seek
        lda     blk
        and     #15
        sta     wsec
@next:  ldy     wsec
        lda     want16,y
        beq     @skip
        jsr     encode
        jsr     wrsec
        bcs     @error
        ldy     wsec
        lda     #0
        sta     want16,y
        dec     left
        beq     @full
@skip:  lda     wsec
        clc
        adc     #3
        and     #15
        sta     wsec
        bra     @next
@full:  jsr     nexttrk
        bne     @track
        clc
@off:   jmp     driveoff
@error: bit     wprot
        bmi     @off
        dec     tries
        bne     @next
        dec     retry
        bmi     @off
        jsr     recal
        bra     @seek

; Turn the page at A into nibbles, in `twos`, `nibbuf` and `lastnib`.  This puts them in
; the order that rdsec reads them in.  Uses A, X and Y.
encode: sta     ptr+1
        stz     ptr
        ldx     #0
@two:   stz     temp
        txa                     ; bits 5-4 come from byte X + 172, if there is one
        clc
        adc     #172
        bcs     :+
        jsr     @bits
:       txa                     ; 3-2
        clc
        adc     #86
        jsr     @bits
        txa                     ; 1-0
        jsr     @bits
        lda     temp
        asl
        asl
        sta     twos,x
        inx
        cpx     #86
        bcc     @two

        stz     temp            ; exclusive-OR each with the one before
        ldx     #0
@chain: lda     twos,x
        tay
        eor     temp
        sty     temp
        tay
        lda     bitstab+3,y
        sta     twos,x
        inx
        cpx     #86
        bcc     @chain
        ldy     #0
@six:   lda     (ptr),y
        and     #$FC
        tax
        eor     temp
        stx     temp
        tax
        lda     bitstab+3,x
        sta     nibbuf,y
        iny
        bne     @six
        lda     nibbuf
        sta     nib0
        ldx     temp
        lda     bitstab+3,x
        sta     lastnib
        rts
@bits:  tay
        lda     (ptr),y
        lsr
        rol     temp
        lsr
        rol     temp
        rts

; Find sector `wsec`, and write the nibbles there.  Returns with the carry set if it
; couldn't.  Uses A, X and Y.
wrsec:  tsx
        stx     rdsp
        lda     #33
        sta     fields
@find:  dec     fields
        beq     @fail
        jsr     poll
        jsr     rdaddr
        lda     track
        cmp     curtrk
        bne     @fail
        lda     sector
        cmp     wsec
        bne     @find
        ldy     #8              ; let the end of the address field go by
:       dey
        bne     :-
        ldx     slot
        lda     Q6H,x
        lda     Q7L,x
        bpl     wrdata
        sta     wprot
        lda     Q6L,x
@fail:  jmp     rdfail

; From here on, each nibble has to be written exactly 32 cycles after the last one, or 40
; for the sync nibbles ($FF) that come first.  (Those become 10 bits long, with two 0s
; at the end, and that's what lets the hardware find where each nibble starts.)
;
; `wnib` takes 21 cycles of that, including the JSR and RTS, so there should be 11 more
; from one call to the next: that's what the numbers on the right add up to.  `wnib7` and
; `wnib9` take 7 and 9 of those.  test/check_write.py checks all this.

; A branch takes a cycle longer if it goes to a different page.
.macro  SAMEPAGE label
        .assert >(label) = >*, error, "disk writing crosses a page"
.endmacro

wrdata: lda     #$FF
        sta     Q7H,x           ; start writing
        bit     Q6L,x
        ldy     #5
        nop
        bit     temp
        jsr     wsync
        jsr     wrmark
        ldy     #0              ; 2
        bit     temp            ; 3
        nop                     ; 2
@twos:  lda     twos,y          ; 4
        jsr     wnib
        iny                     ; 2
        cpy     #86             ; 2
        bne     @twos           ; 3, or 2 at the end
        SAMEPAGE @twos
        nop                     ; 2
        lda     nib0            ; 3
        jsr     wnib
        ldy     #1              ; 2
        bit     temp            ; 3
@six:   nop                     ; 2
        lda     nibbuf,y        ; 4
        jsr     wnib
        iny                     ; 2
        bne     @six            ; 3, or 2 at the end
        SAMEPAGE @six
        nop                     ; 2
        nop                     ; 2
        lda     lastnib         ; 3
        jsr     wnib
        lda     #$DE
        jsr     wnib9
        jsr     wrend
        lda     Q7L,x           ; stop writing
        lda     Q6L,x
        clc
        rts

; The start of the data.  This has to come right after `wsync`.
wrmark: lda     #$D5
        jsr     wnib
        lda     #$AA
        jsr     wnib9
        lda     #$AD            ; 2
        bit     temp            ; 3
        bra     wnib9           ; 3 + 9, without the 6 for a JSR
        SAMEPAGE wnib9

; The end of an address field or of the data, after the $DE
wrend:  lda     #$AA            ; 2 + 6 for the JSR to here
        bit     temp            ; 3
        jsr     wnib
        lda     #$EB
        jsr     wnib9
        lda     #$FF            ; 2
        nop                     ; 2
        nop                     ; 2
        nop                     ; 2, and 9, without the 6 for a JSR
wnib9:  nop
wnib7:  pha
        pla
wnib:   sta     Q6H,x           ; 5
        bit     Q6L,x           ; 4; this keeps the carry, which `format` needs
        rts                     ; 6

; Write Y sync nibbles, which need 19 cycles instead of 11.  It's `wsync1` right after
; `wrend`.
wsync:  bit     temp            ; 3
wsync1: lda     #$FF            ; 2
        jsr     wnib7           ; 7
        dey                     ; 2
        beq     @rts            ; 2, or 3 at the end
        bra     wsync           ; 3
@rts:   rts                     ; 6, which leaves 8
        SAMEPAGE wsync

; Format the disk in `drive`.  Returns with the carry set if it's write-protected.
;
; Each track gets a long gap, and then the 16 sectors in order.  That's a little longer
; than the track is, so the end covers up part of the gap.
format: stz     curtrk
        jsr     driveon
        stz     wprot
        lda     #0              ; let it get up to speed
        ldy     #15
:       phy
        jsr     pause
        ply
        dey
        bne     :-
        jsr     recal
@track: ldx     #15             ; work out the address fields
@addr:  txa
        jsr     code44
        sta     nibbuf+16,x
        tya
        sta     nibbuf,x
        txa
        eor     curtrk
        eor     #VOLUME
        jsr     code44
        sta     nibbuf+48,x
        tya
        sta     nibbuf+32,x
        dex
        bpl     @addr
        lda     curtrk
        jsr     code44
        sta     trk2
        sty     trk1
        stz     fsec
        lda     #$D5
        sta     mark
        ldx     slot
        lda     Q6H,x
        lda     Q7L,x
        bpl     @write
        sta     wprot
        lda     Q6L,x
        sec
        jmp     driveoff
@write: lda     #$FF
        sta     Q7H,x           ; start writing
        bit     Q6L,x
        ldy     #0
        nop
        bit     temp
        jsr     wsync
        nop                     ; 2
        bit     temp            ; 3
@sector:
        lda     mark            ; 3, and $D5
        jsr     wnib
        lda     #$AA
        jsr     wnib9
        lda     #$96
        jsr     wnib9
        ldy     fsec            ; 3
        nop                     ; 2
        nop                     ; 2
        nop                     ; 2
        lda     #VOLUME >> 1 | $AA ; 2
        jsr     wnib
        lda     #VOLUME | $AA
        jsr     wnib9
        lda     trk1            ; 4
        jsr     wnib7
        lda     trk2
        jsr     wnib7
        lda     nibbuf,y        ; 4
        jsr     wnib7
        lda     nibbuf+16,y
        jsr     wnib7
        lda     nibbuf+32,y
        jsr     wnib7
        lda     nibbuf+48,y
        jsr     wnib7
        lda     #$DE
        jsr     wnib9
        jsr     wrend
        nop
        ldy     #5
        jsr     wsync1
        jsr     wrmark
        bit     temp            ; 3
        ldy     #0              ; 2
@zero:  nop                     ; 2
        nop                     ; 2
        lda     #$96            ; 2; 343 nibbles for a sector of zeros
        jsr     wnib
        iny                     ; 2
        bne     @zero           ; 3, or 2 at the end
        SAMEPAGE @zero
        nop                     ; 2
        bit     temp            ; 3
        lda     #$96            ; 2
        jsr     wnib
        bit     temp            ; 3
        ldy     #86             ; 2
@zero2: nop                     ; 2
        nop                     ; 2
        lda     #$96            ; 2
        jsr     wnib
        dey                     ; 2
        bne     @zero2          ; 3, or 2 at the end
        SAMEPAGE @zero2
        nop                     ; 2
        bit     temp            ; 3
        lda     #$DE            ; 2
        jsr     wnib
        jsr     wrend
        inc     fsec            ; 5
        lda     fsec            ; 3
        cmp     #16             ; 2; the carry stays like this until the BCC
        lda     #$FF            ; 2
        jsr     wnib7           ; 7: this is a sync nibble too
        nop
        ldy     #7
        jsr     wsync1
        bcs     @end            ; 2
        jmp     @sector         ; 3
@end:   lda     Q7L,x           ; stop writing
        lda     Q6L,x

        jsr     poll
        lda     curtrk
        inc
        cmp     #35
        bcs     @done
        jsr     seek
        jmp     @track
@done:  clc
        jmp     driveoff

; Turn the byte in A into the two nibbles used in address fields, in Y and then A
code44: pha
        lsr
        ora     #$AA
        tay
        pla
        ora     #$AA
        rts

VOLUME  = 254
trk1:   .byte   0
trk2:   .byte   0
wsec:   .byte   0
