; core.s - the Z-machine: reading the story, the main loop, and most of the opcodes.  This
; is in bank 2 of the language card, as are object.s and input.s.
;
; Numbers in the story have the high byte first.  Operands, `val` and so on have the low
; byte first; routines that return a number have the low byte in A and the high byte in X.

; --- Reading the story ----------------------------------------------------------------
;
; The program counter and the text being printed are each read through a small routine in
; the zero page: JSR PC gets the next byte in A, and keeps X, Y and the carry.  It's like
; this, where `getstream` fills in the address and the switch.
;
;       sta     RDMAIN or RDAUX, or JMP to lcpc or lctx
;       lda     address
;       sta     RDMAIN
;       inc     address (the low byte)
;       beq     :+
;       rts
;   :   jmp     pcnext or txnext
;       .word   page of the story
;       .byte   where that is, for auxiliary memory; or else 0
;
; The address always moves on to the next page right away.

; Get the page of the story at ST_PG in the stream X (PC or TX), and set up the routine to
; read it from ST_LO on.  Uses A, X and Y.
;
; The first MPAGES pages are in main memory.  Page MPAGES is at $0200 in auxiliary memory,
; and so on, except that `rdsec` has its own numbers for the pages in the language card.
; All the pages that fit are loaded at the start.  Pages from 256 on can be replaced by
; others later, so `pgtab` says where those are.
getstream:
        ldy     ST_PG,x
        lda     ST_PG+1,x
        bne     @high
        tya
        cmp     #MPAGES
        bcs     @aux
        adc     #STPAGE
        sta     ST_HI,x
        stz     ST_LOC,x
        lda     #<RDMAIN
        bra     @switch
@aux:   sbc     #MPAGES-2
        sta     ST_LOC,x
@main:  sta     ST_HI,x
        lda     #<RDAUX
@switch:
        sta     1,x
        lda     #>RDMAIN
        sta     2,x
        lda     #$8D            ; STA
        sta     0,x
        rts
@high:  lda     pgtab,y
        bne     :+
        jsr     fault
:       sta     ST_LOC,x
        tay
        sta     used,y
        cmp     #$C0
        bcc     @main

; It's in the auxiliary language card.  That can't be read from the zero page, because
; the zero page gets switched too.
        ldy     #0
        cpx     #PC
        beq     :+
        ldy     #lctx-lcpc
:       cmp     #$D0
        bcs     @bank1
        adc     #$10
        sta     lcpcad+2,y
        lda     #<LCBANK2
        bra     @bank
@bank1: sta     lcpcad+2,y
        lda     #<LCBANK1
@bank:  sta     lcpcsw+1,y
        lda     #$4C            ; JMP
        sta     0,x
        tya
        clc
        adc     #<lcpc
        sta     1,x
        lda     #>lcpc
        adc     #0
        sta     2,x
        rts

; What the streams start with; only the parts that don't change matter
streams:
.repeat 2, I
        sta     RDMAIN
        lda     $FFFF
        sta     RDMAIN
        inc     PC + I*STREAM + ST_LO
        beq     :+
        rts
:       jmp     pcnext + I*(txnext-pcnext)
        .res    3
.endrepeat
        .assert * = streams + 2*STREAM, error, "STREAM is wrong"

txnext: php
        pha
        phx
        ldx     #TX
        bra     anynext
pcnext: php
        pha
        phx
        ldx     #PC
anynext:
        phy
        inc     ST_PG,x
        bne     :+
        inc     ST_PG+1,x
:       jsr     getstream
        ply
        plx
        pla
        plp
        rts

; Page 256 + Y isn't in memory.  Read it from the disk, and return where it is in A and in
; `pgtab`.  Keeps X.
;
; This replaces a page that hasn't been used since the last time that this came by.
fault:  lda     npages+1        ; reading ahead can go past the end of the story
        cmp     #2
        bcs     :+
        cpy     npages
        bcc     :+
        lda     #2              ; any place will do
        rts
:       phx
        phy
@next:  inc     hand
        bne     :+
        lda     #2+256-MPAGES
        sta     hand
:       ldx     hand
        cpx     #2+256-MPAGES
        bcc     @next
        cpx     PC+ST_LOC
        beq     @next
        cpx     TX+ST_LOC
        beq     @next
        lda     used,x
        stz     used,x
        bne     @next
        ldy     frpage,x
        lda     #0
        sta     pgtab,y
@read:  ply
        phy
        tya
        ldx     #1
        jsr     pageblk2
        lda     #1
        sta     nsecs
        sta     where
        lda     hand
        sta     page
        jsr     readrun
        stz     where
        bcc     @ok
        jsr     diskerr
        bra     @read
@ok:    ply
        ldx     hand
        tya
        sta     frpage,x
        txa
        sta     pgtab,y
        plx
        rts

; Get the word at the byte address in `ptr2`.  Uses Y; keeps `ptr2`.
rdword: jsr     rdbyte
        pha
        inc     ptr2
        bne     :+
        inc     ptr2+1
:       jsr     rdbyte
        plx
        rts

; Get the byte at the byte address in `ptr2`, in A.  Keeps X.  Uses `ptr`.  Pages below 256
; always stay in memory.
rdbyte: lda     ptr2
        sta     ptr
        lda     ptr2+1
        cmp     #MPAGES
        bcs     @aux
        adc     #STPAGE
        sta     ptr+1
        lda     (ptr)
        rts
@aux:   sbc     #MPAGES-2
        sta     ptr+1
        sta     RDAUX
        lda     (ptr)
        sta     RDMAIN
        rts

; ptr2 = operand 0 + operand 1, or operand 0 + 2 * operand 1
index2: asl     a1
        rol     a1+1
index:  clc
        lda     a0
        adc     a1
        sta     ptr2
        lda     a0+1
        adc     a1+1
        sta     ptr2+1
        rts

; The same as `index`, but ptr = where that is in main memory, for writing.  Returns with
; the carry set if it isn't there, which means that the story is wrong.  A story can only
; write to dynamic memory, but doesn't do any harm in the rest of main memory.
windex: jsr     index
        sta     ptr+1
        lda     ptr2
        sta     ptr
        lda     ptr+1
        cmp     #MPAGES
        bcs     :+
        adc     #STPAGE
        sta     ptr+1
:       rts

; --- Variables ------------------------------------------------------------------------
;
; The Z-machine's stack grows up.  Each routine has these on it:
;
;   2 bytes each    local variables
;   2 bytes each    whatever the routine pushes
;   FRAME bytes     when it calls another: PC, and `fp` for this routine
FRAME   = 6

; Get variable A in A and X, taking it off the stack if it's variable 0.  Uses Y.
getvar: cmp     #16
        bcs     @global
        asl
        beq     pop
        tay
        lda     (fp),y
        tax
        iny
        lda     (fp),y
        rts
@global:
        asl
        tay
        bcs     @high
        lda     (gl0),y
        tax
        iny
        lda     (gl0),y
        rts
@high:  lda     (gl1),y
        tax
        iny
        lda     (gl1),y
        rts
pop:    lda     sp
        bne     :+
        dec     sp+1
:       dec     sp
        dec     sp
        lda     (sp)
        tax
        ldy     #1
        lda     (sp),y
        rts

; Set variable A to `val`, putting it on the stack if it's variable 0.  Uses A and Y.
setvar: cmp     #16
        bcs     @global
        asl
        beq     push
        tay
        lda     val+1
        sta     (fp),y
        iny
        lda     val
        sta     (fp),y
        rts
@global:
        asl
        tay
        bcs     @high
        lda     val+1
        sta     (gl0),y
        iny
        lda     val
        sta     (gl0),y
        rts
@high:  lda     val+1
        sta     (gl1),y
        iny
        lda     val
        sta     (gl1),y
        rts
push:   lda     val+1
        sta     (sp)
        ldy     #1
        lda     val
        sta     (sp),y
        inc     sp
        inc     sp
        bne     :+
        inc     sp+1
        lda     sp+1
        cmp     #STPAGE-1
        bcs     overflow
:       rts

overflow:
        ldx     #<stkmsg
        ldy     #>stkmsg
        jmp     fatal
stkmsg: .byte   "Too many routines called each other.", 0

; The opcodes that are given the number of a variable don't push or pop if that's 0, but
; look at what's on top of the stack.
;
; Get variable a0 in A and X, and `val`.  Afterward, `putref` sets that variable to
; `val`.
getref: lda     a0
        bne     :+
        jsr     pop
        inc     sp              ; put it back
        inc     sp
        bne     @set
        inc     sp+1
        bra     @set
:       jsr     getvar
@set:   sta     val
        stx     val+1
        rts
putref: lda     a0
        beq     :+
        jmp     setvar
:       jsr     pop
        bra     push

; --- The main loop --------------------------------------------------------------------
;
; Opcodes end by jumping to `next`, or to one of these:
;   store   store A (low) and X (high) where the instruction says to
;   storeb  the same with a high byte of 0
;   branch  do what the instruction says to, if the carry is set (or clear)
storeb: ldx     #0
store:  sta     val
        stx     val+1
        jsr     PC
        jsr     setvar

next:   bit     KBD             ; if there's a key, put it in the queue
        bpl     :+
        jsr     poll
:       jsr     PC
        sta     opcode
        bit     opcode
        bmi     @notlong

; $00-$7F: two operands, each a byte or a variable, and 5 bits for the opcode
        bvs     @var0
        jsr     PC
        sta     a0
        stz     a0+1
        bra     @second
@var0:  jsr     PC
        jsr     getvar
        sta     a0
        stx     a0+1
@second:
        jsr     PC
        tay
        lda     opcode
        and     #$20
        bne     @var1
        sty     a1
        stz     a1+1
        bra     @two
@var1:  tya
        jsr     getvar
        sta     a1
        stx     a1+1
@two:   lda     #2
        sta     nargs
        lda     opcode
        and     #$1F
@do:    asl
        tax
        jmp     (ops,x)

@notlong:
        bvs     @varform
        asl
        asl
        sta     types
        bmi     @short2         ; $A0-$BF
        bcs     @short2

; $80-$9F: one operand, and 4 bits for the opcode; bits 5-4 are 0 for a word, or 1 for a
; byte
        asl
        bmi     @byte
        jsr     PC
        sta     a0+1
        jsr     PC
        sta     a0
        bra     @one
@short2:
        lda     opcode
        and     #$10
        bne     @none
        jsr     PC              ; $A0-$AF: the same, with a variable
        jsr     getvar
        stx     a0+1
        bra     @one1
@byte:  jsr     PC
        stz     a0+1
@one1:  sta     a0
@one:   lda     opcode
        and     #$0F
        ora     #OPS1
        bra     @do
@none:  lda     opcode          ; $B0-$BF: no operands
        and     #$0F
        ora     #OPS0
        bra     @do

; $C0-$FF: up to four operands, and 6 bits for the opcode.  The types of the operands come
; first, in two bits each: a word, a byte, a variable, or nothing.
@varform:
        jsr     PC
        sta     types
        ldx     #0
@arg:   sec                     ; this fills it with 1s, so there's always an end
        rol     types
        bcs     @var
        bmi     @small
        jsr     PC
        sta     args+1,x
        jsr     PC
        bra     @argset
@small: stz     args+1,x
        jsr     PC
        bra     @argset
@var:   bmi     @end
        phx
        jsr     PC
        jsr     getvar
        stx     val+1
        plx
        ldy     val+1
        sty     args+1,x
@argset:
        sta     args,x
        sec
        rol     types
        inx
        inx
        cpx     #8              ; (two opcodes in later versions have more)
        bcc     @arg
@end:   txa
        lsr
        sta     nargs
        lda     opcode
        and     #$3F
        jmp     @do

; What each opcode does.  The two-operand ones come first, as they do in $C0-$FF.
ops:    .word   opbad,  opje,   opjl,   opjg,   opdecchk, opincchk, opjin, optest
        .word   opor,   opand,  optestattr, opsetattr, opclrattr, opstore, opinsert, oploadw
        .word   oploadb, opgetprop, opgetpaddr, opgetnext, opadd, opsub, opmul, opdiv
        .word   opmod,  opbad,  opbad,  opbad,  opbad,  opbad,  opbad,  opbad
        .word   opcall, opstorew, opstoreb, opputprop, opread, opprchar, opprnum, oprandom
        .word   oppush, oppull, opsplit, opwindow, opbad, opbad, opbad, opbad
        .word   opbad,  opbad,  opbad,  opoutput, next, opsound, opbad, opbad
        .word   opbad,  opbad,  opbad,  opbad,  opbad,  opbad,  opbad,  opbad
OPS1    = (*-ops)/2
        .word   opjz,   opsibling, opchild, opparent, opproplen, opinc, opdec, oppraddr
        .word   opbad,  opremove, opprobj, opret, opjump, opprpaddr, opload, opnot
OPS0    = (*-ops)/2
        .word   oprtrue, oprfalse, opprint, opprret, next, opsave, oprestore, oprestart
        .word   opretpop, oppop, opquit, opnewline, opstatus, opverify, opbad, opbad

opbad:  ldx     #<badop
        ldy     #>badop
        jmp     fatal
badop:  .byte   "The story has an unknown instruction.", 0

; --- Branches, calls and returns ------------------------------------------------------
;
; After the opcode and operands comes a byte with these, or two if bit 6 is clear:
;   bit 7       set: branch if the condition is true; clear: if it's false
;   bit 6       set: the rest is how far to go, from 0 to 63
;               clear: the rest is the high part of that, and there's a low byte
; 0 and 1 mean to return that instead.  Otherwise, 2 is where the next instruction is.
branch: jsr     PC
        bcs     :+
        eor     #$80
:       tay
        bmi     @go
        and     #$40
        bne     @next
        jsr     PC
        bra     @next
@go:    and     #$40
        beq     @long
        tya
        and     #$3F
        cmp     #2
        bcc     @return
        sbc     #2
        clc
        adc     PC+ST_LO
        bcs     @cross
        sta     PC+ST_LO
@next:  jmp     next
@cross: sta     PC+ST_LO
        inc     PC+ST_PG
        bne     :+
        inc     PC+ST_PG+1
:       ldx     #PC
        jsr     getstream
        bra     @next
@long:  tya
        and     #$3F
        cmp     #$20            ; it's a signed number
        bcc     :+
        ora     #$C0
:       tax
        jsr     PC
        cpx     #0
        bne     opjump1
        cmp     #2
        bcs     opjump1
@return:
        ldx     #0
        bra     return

opjump: lda     a0
        ldx     a0+1

; Add the signed number in A and X to PC, and subtract 2
opjump1:
        sec
        sbc     #2
        bcs     :+
        dex
:       clc
        adc     PC+ST_LO
        sta     PC+ST_LO
        ldy     #0
        txa
        bpl     :+
        dey
:       adc     PC+ST_PG
        sta     PC+ST_PG
        tya
        adc     PC+ST_PG+1
        and     #1
        sta     PC+ST_PG+1
        ldx     #PC
        jsr     getstream
        jmp     next

opretpop:
        jsr     pop
        bra     return
oprfalse:
        lda     #0
        bra     retbyte
opprret:
        jsr     inline
        lda     #$0D
        jsr     zout
oprtrue:
        lda     #1
retbyte:
        ldx     #0
        bra     return
opret:  lda     a0
        ldx     a0+1

; Return A and X from the current routine
return: sta     val
        stx     val+1
        sec                     ; drop everything above its frame
        lda     fp
        sbc     #FRAME-2
        sta     sp
        lda     fp+1
        sbc     #0
        sta     sp+1
        lda     (sp)
        sta     PC+ST_LO
        ldy     #1
        lda     (sp),y
        sta     PC+ST_PG
        iny
        lda     (sp),y
        sta     PC+ST_PG+1
        iny
        lda     (sp),y
        sta     fp
        iny
        lda     (sp),y
        sta     fp+1
        ldx     #PC
        jsr     getstream
        jsr     PC
        jsr     setvar
        jmp     next

opcall: lda     a0
        ora     a0+1
        bne     :+
        jmp     storeb          ; calling 0 returns 0
:       lda     PC+ST_LO
        sta     (sp)
        ldy     #1
        lda     PC+ST_PG
        sta     (sp),y
        iny
        lda     PC+ST_PG+1
        sta     (sp),y
        iny
        lda     fp
        sta     (sp),y
        iny
        lda     fp+1
        sta     (sp),y
        lda     a0              ; the routine's address is twice the operand
        asl
        sta     PC+ST_LO
        lda     a0+1
        rol
        sta     PC+ST_PG
        lda     #0
        rol
        sta     PC+ST_PG+1
        ldx     #PC
        jsr     getstream
        clc
        lda     sp
        adc     #FRAME-2
        sta     fp
        lda     sp+1
        adc     #0
        sta     fp+1

; The routine starts with the number of local variables, and their initial values.  As many
; arguments as there are replace those; any more are ignored.
        jsr     PC
        and     #$0F
        asl
        sta     num
        ldy     #2
        ldx     #2
@local: cpy     num
        beq     :+
        bcs     @done
:       dec     nargs
        beq     @noargs         ; (it included the address)
        jsr     PC
        jsr     PC
        lda     args+1,x
        sta     (fp),y
        iny
        lda     args,x
        sta     (fp),y
        iny
        inx
        inx
        bra     @local
@noargs:
:       jsr     PC
        sta     (fp),y
        iny
        jsr     PC
        sta     (fp),y
        iny
        cpy     num
        beq     :-
        bcc     :-
@done:  tya
        clc
        adc     fp
        sta     sp
        lda     fp+1
        adc     #0
        sta     sp+1
        cmp     #STPAGE-1
        bcs     :+
        jmp     next
:       jmp     overflow

; --- Comparing ------------------------------------------------------------------------
opjz:   lda     a0
        ora     a0+1
        cmp     #1              ; carry clear if it's 0
        bcc     yes
no:     clc
        jmp     branch

opje:   ldx     nargs           ; is the first the same as any of the others?
        dex
        beq     no
        lda     a0
        ldy     a0+1
        cmp     a1
        bne     :+
        cpy     a1+1
        beq     yes
:       dex
        beq     no
        cmp     a2
        bne     :+
        cpy     a2+1
        beq     yes
:       dex
        beq     no
        cmp     a3
        bne     no
        cpy     a3+1
        bne     no
yes:    sec
        jmp     branch

opdecchk:
        jsr     getref
        lda     val
        bne     :+
        dec     val+1
:       dec     val
        jsr     putref
        jsr     valto0
        bra     opjl
opincchk:
        jsr     getref
        inc     val
        bne     :+
        inc     val+1
:       jsr     putref
        jsr     valto0
opjg:   lda     a1
        cmp     a0
        lda     a1+1
        sbc     a0+1
        bra     less
opjl:   lda     a0
        cmp     a1
        lda     a0+1
        sbc     a1+1
less:   bvc     :+              ; N now says if it's less, unless it overflowed
        eor     #$80
:       asl                     ; (that's in the carry)
        jmp     branch

valto0: lda     val
        sta     a0
        lda     val+1
        sta     a0+1
        rts

optest: lda     a0              ; are all the bits in operand 1 set?
        and     a1
        cmp     a1
        bne     :+
        lda     a0+1
        and     a1+1
        cmp     a1+1
        beq     yes
:       jmp     no

; --- Variables and memory -------------------------------------------------------------
opinc:  jsr     getref
        inc     val
        bne     opput
        inc     val+1
        bra     opput
opdec:  jsr     getref
        lda     val
        bne     :+
        dec     val+1
:       dec     val
opput:  jsr     putref
        jmp     next

opload: jsr     getref
        jmp     store
opstore:
        lda     a1
        ldx     a1+1
opput1: sta     val
        stx     val+1
        bra     opput
oppull: jsr     pop
        bra     opput1
oppush: lda     a0
        sta     val
        lda     a0+1
        sta     val+1
        jsr     push
        jmp     next
oppop:  jsr     pop
        jmp     next

oploadw:
        jsr     index2
        jsr     rdword
        jmp     store
oploadb:
        jsr     index
        jsr     rdbyte
        jmp     storeb
opstorew:
        asl     a1
        rol     a1+1
        jsr     windex
        bcs     :+
        lda     a2+1
        sta     (ptr)
        ldy     #1
        lda     a2
        sta     (ptr),y
:       jmp     next
opstoreb:
        jsr     windex
        bcs     :+
        lda     a2
        sta     (ptr)
:       jmp     next

; --- Arithmetic -----------------------------------------------------------------------
opor:   lda     a0+1
        ora     a1+1
        tax
        lda     a0
        ora     a1
        jmp     store
opand:  lda     a0+1
        and     a1+1
        tax
        lda     a0
        and     a1
        jmp     store
opnot:  lda     a0+1
        eor     #$FF
        tax
        lda     a0
        eor     #$FF
        jmp     store
opadd:  jsr     index
        tax
        lda     ptr2
        jmp     store
opsub:  sec
        lda     a0
        sbc     a1
        tay
        lda     a0+1
        sbc     a1+1
        tax
        tya
        jmp     store

opmul:  stz     val             ; add operand 0, shifted, for each bit in operand 1
        ldx     #0              ; X = high byte of the result
@bit:   lsr     a1+1
        ror     a1
        bcc     @shift
        clc
        lda     val
        adc     a0
        sta     val
        txa
        adc     a0+1
        tax
@shift: asl     a0
        rol     a0+1
        lda     a1
        ora     a1+1
        bne     @bit
        lda     val
        jmp     store

; Division goes toward 0, and the remainder has the sign of the first operand
opdiv:  jsr     sdivide
        bit     sign
        bvc     :+
        ldx     #a0
        jsr     negate
:       lda     a0
        ldx     a0+1
        jmp     store
opmod:  jsr     sdivide
        bit     sign
        bpl     :+
        ldx     #rem
        jsr     negate
:       lda     rem
        ldx     rem+1
        jmp     store

; random: a number from 1 to operand 0, if that's positive.  If it's negative, start a
; sequence that will be the same each time; and if it's 0, one that won't.
oprandom:
        lda     a0+1
        bmi     @seed
        ora     a0
        beq     @stir
        lda     a0
        sta     a1
        lda     a0+1
        sta     a1+1
        jsr     random
        sta     a0+1
        lda     rnd
        sta     a0
        jsr     divide
        ldx     rem+1
        lda     rem
        inc
        bne     :+
        inx
:       jmp     store
@stir:  jsr     stir
        bra     @zero
@seed:  sta     rnd+1
        lda     a0
        sta     rnd
@zero:  lda     #0
        jmp     storeb

; --- Printing, and the rest -----------------------------------------------------------
opprint:
        jsr     inline
        jmp     next

; Print the string that comes next in the program
inline: ldx     #TX
        jsr     @copy
        jsr     ztext
        ldx     #PC
        lda     TX+ST_LO
        sta     PC+ST_LO
        lda     TX+ST_PG
        sta     PC+ST_PG
        lda     TX+ST_PG+1
        sta     PC+ST_PG+1
        jmp     getstream
@copy:  lda     PC+ST_LO
        sta     TX+ST_LO
        lda     PC+ST_PG
        sta     TX+ST_PG
        lda     PC+ST_PG+1
        sta     TX+ST_PG+1
        jmp     getstream

oppraddr:
        lda     a0
        ldx     a0+1
        jsr     settx
        bra     opprtx
opprpaddr:
        lda     a0
        ldx     a0+1
        jsr     settx2
opprtx: jsr     ztext
        jmp     next
opprobj:
        lda     a0
        jsr     pobj
        jmp     next
opprchar:
        lda     a0
        jsr     zout
        jmp     next
opprnum:
        lda     a0
        sta     val
        lda     a0+1
        sta     val+1
        jsr     pnum
        jmp     next
opnewline:
        lda     #$0D
        jsr     zout
        jmp     next
opstatus:
        jsr     status
        jmp     next
opsplit:
        lda     a0
        jsr     split
        jmp     next
opwindow:
        jsr     showall         ; finish what was going to the other one
        lda     a0
        sta     window
        stz     uprow
        stz     upcol
        bra     setout

; Select output stream 3, or go back to what was before it.  The others don't matter: there's
; no printer for a transcript, or a place to put a file of commands.
opoutput:
        lda     a0
        cmp     #3
        beq     @on
        cmp     #<-3
        bne     outdone
        lda     strm3
        beq     outdone
        dec     strm3
        bra     setout
@on:    lda     strm3
        cmp     #TABLES3
        bcs     toodeep
        inc     strm3
        asl
        tax
        clc
        lda     a1
        sta     tables3,x
        lda     a1+1
        adc     #STPAGE
        sta     tables3+1,x
        jsr     top3
        lda     #0
        sta     (ptr)
        ldy     #1
        sta     (ptr),y
setout: ldx     #OUTMEM
        lda     strm3
        bne     :+
        ldx     window
        beq     :+
        ldx     #OUTUP
:       stx     outmode
outdone:
        jmp     next
toodeep:
        ldx     #<deepmsg
        ldy     #>deepmsg
        jmp     fatal
deepmsg: .byte  "The story used output stream 3 too many times.", 0

; Sounds 1 and 2 are beeps; only one game has any others
opsound:
        lda     a0
        beq     @next
        cmp     #3
        bcs     @next
        jsr     beep
@next:  jmp     next
