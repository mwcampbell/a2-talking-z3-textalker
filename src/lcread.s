; lcread.s - reads a byte for the streams PC and TX (see `getstream` in core.s), when it's in
; the auxiliary language card.  Switching that in also switches the zero page and the stack,
; so this has to be in main memory, and can't use those for a moment.

.macro  LCREAD  stream, name
.ident(name):
        sty     lcy
        ldy     stream+ST_LO
.ident(.concat(name, "sw")):
        bit     LCBANK2         ; or LCBANK1
        sta     ZPAUX
.ident(.concat(name, "ad")):
        lda     $D000,y         ; or whichever page
        sta     ZPMAIN
        bit     LCBANK2
        ldy     lcy
        jmp     stream+9        ; move on to the next byte
.endmacro

        LCREAD  PC, "lcpc"
        LCREAD  TX, "lctx"
