; object.s - objects, attributes and properties.  Object 0 doesn't exist, but some games use
; it anyway: it has no attributes, properties or relatives, and changing it does nothing.

; Each object has 9 bytes
OB_PARENT = 4                   ; after 4 bytes of attributes
OB_SIBLING = 5
OB_CHILD = 6
OB_PROPS = 7                    ; (2) address of its properties

; obj = the address of object A.  Keeps X.
object: sta     obj
        stz     obj+1
        ldy     obj
        asl
        rol     obj+1
        asl
        rol     obj+1
        asl
        rol     obj+1
        sta     obj             ; times 8
        tya
        adc     obj             ; plus 1 (the carry is clear)
        sta     obj
        bcc     :+
        inc     obj+1
        clc
:       lda     obj
        adc     objbase
        sta     obj
        lda     obj+1
        adc     objbase+1
        sta     obj+1
        rts

; prop = the address of the properties of object A, which start with its name.  Keeps X.
objprop:
        jsr     object
        ldy     #OB_PROPS+1
        lda     (obj),y
        sta     prop
        dey
        lda     (obj),y
        clc
        adc     #STPAGE
        sta     prop+1
        rts

; --- Attributes -----------------------------------------------------------------------
;
; Point (obj),y at the byte with attribute a1 of object a0, and get its bit in A.  Returns with
; the carry set if there's no such thing.
attrib: lda     a0
        beq     @none
        jsr     object
        lda     a1
        cmp     #32
        bcs     @rts
        pha
        lsr
        lsr
        lsr
        tay
        pla
        and     #7
        tax
        lda     bitmask,x
        clc
@rts:   rts
@none:  sec
        rts
bitmask: .byte  $80, $40, $20, $10, $08, $04, $02, $01

optestattr:
        jsr     attrib
        bcs     @no
        and     (obj),y
        beq     @no
        sec
        jmp     branch
@no:    clc
        jmp     branch
opsetattr:
        jsr     attrib
        bcs     opobjx
        ora     (obj),y
        sta     (obj),y
opobjx: jmp     next
opclrattr:
        jsr     attrib
        bcs     opobjx
        eor     #$FF
        and     (obj),y
        sta     (obj),y
        bra     opobjx

; --- The tree -------------------------------------------------------------------------
opjin:  ldy     #OB_PARENT
        jsr     relative
        cmp     a1
        bne     @no
        lda     a1+1
        bne     @no
        sec
        jmp     branch
@no:    clc
        jmp     branch

; Get a parent, sibling or child of object a0 in A; Y says which
relative:
        lda     a0
        beq     @rts
        phy
        jsr     object
        ply
        lda     (obj),y
@rts:   rts

opparent:
        ldy     #OB_PARENT
        jsr     relative
        jmp     storeb
opsibling:
        ldy     #OB_SIBLING
        bra     :+
opchild:
        ldy     #OB_CHILD
:       jsr     relative        ; these two store it, and then branch if it isn't 0
        sta     val
        stz     val+1
        pha
        jsr     PC
        jsr     setvar
        pla
        cmp     #1
        jmp     branch

opremove:
        jsr     detach
        jmp     next

; Take object a0 away from its parent.  Afterward, `obj` is that object, if it isn't 0.
detach: ldy     #OB_PARENT
        jsr     relative
        beq     @rts            ; it has none
        tax                     ; X = parent
        lda     #0
        sta     (obj),y
        ldy     #OB_SIBLING     ; A = what comes after it
        lda     (obj),y
        pha
        lda     #0
        sta     (obj),y
        txa
        jsr     object
        ldy     #OB_CHILD
@look:  lda     (obj),y         ; find what points to it, and change that
        beq     @lost
        cmp     a0
        beq     @found
        jsr     object
        ldy     #OB_SIBLING
        bra     @look
@found: pla
        sta     (obj),y
@obj:   lda     a0
        jmp     object
@lost:  pla                     ; it wasn't there, so the tree is wrong
        bra     @obj
@rts:   rts

opinsert:
        lda     a0
        beq     @next
        lda     a1
        beq     @next
        jsr     detach          ; (this also sets `obj`)
        lda     a1
        ldy     #OB_PARENT
        sta     (obj),y
        lda     a1
        jsr     object
        ldy     #OB_CHILD
        lda     (obj),y
        tax                     ; X = the first child, which comes after this one now
        lda     a0
        sta     (obj),y
        jsr     object
        txa
        ldy     #OB_SIBLING
        sta     (obj),y
@next:  jmp     next

; --- Properties -----------------------------------------------------------------------
;
; After the name, each property has a byte with its length - 1 in bits 7-5, and its number in
; the rest, and then its data.  The numbers go down, and a 0 byte marks the end.

; Find property a1 of object a0.  Returns with the carry set if it's there, with (prop),y at its
; first byte, and the first byte before that in A.  If not, that's the next lower one.
getprop:
        lda     a0
        beq     @none
        jsr     first
@look:  lda     (prop),y
        and     #$1F
        cmp     a1
        beq     @found
        bcc     @none
        jsr     skip
        bra     @look
@found: lda     a1
        beq     @none           ; 0 is only the end
        lda     (prop),y
        iny
        bne     :+
        inc     prop+1
:       sec
        rts
@none:  clc
        rts

; Point (prop),y at the first property of object A
first:  jsr     objprop
        lda     (prop)          ; the length of the name, in words
        asl
        tay
        bcc     :+
        inc     prop+1
:       iny
        bne     :+
        inc     prop+1
:       rts

; Point (prop),y at the next one
skip:   lda     (prop),y
        lsr
        lsr
        lsr
        lsr
        lsr
        sty     temp
        sec
        adc     temp
        bcc     :+
        inc     prop+1
        clc
:       adc     #1
        bcc     :+
        inc     prop+1
:       tay
        rts

opgetprop:
        jsr     getprop
        bcc     @default
        cmp     #$20            ; one byte, or two?
        lda     (prop),y
        bcs     @word
        jmp     storeb
@word:  tax
        iny
        bne     :+
        inc     prop+1
:       lda     (prop),y
        jmp     store
@default:
        lda     a0
        beq     @zero
        lda     a1              ; the table of defaults is where the objects start
        dec
        asl
        adc     STORY+$0B
        sta     ptr
        lda     STORY+$0A
        adc     #STPAGE
        sta     ptr+1
        lda     (ptr)
        tax
        ldy     #1
        lda     (ptr),y
        jmp     store
@zero:  jmp     storeb

opputprop:
        jsr     getprop
        bcc     @next
        cmp     #$20
        bcc     @byte
        lda     a2+1
        sta     (prop),y
        iny
        bne     @byte
        inc     prop+1
@byte:  lda     a2
        sta     (prop),y
@next:  jmp     next

opgetpaddr:
        jsr     getprop
        bcc     @none
        tya                     ; turn it back into an address in the story
        adc     prop            ; (the carry is set)
        tay
        lda     prop+1
        adc     #0
        sec
        sbc     #STPAGE
        tax
        tya
        bne     :+              ; take off that carry
        dex
:       dec
        jmp     store
@none:  lda     #0
        jmp     storeb

opproplen:
        lda     a0
        ora     a0+1
        beq     @none           ; some games depend on this
        lda     a0
        bne     :+
        dec     a0+1
:       dec     a0
        stz     a1
        stz     a1+1
        jsr     index
        jsr     rdbyte
        lsr
        lsr
        lsr
        lsr
        lsr
        inc
@none:  jmp     storeb

opgetnext:
        lda     a0
        beq     @none
        lda     a1
        beq     @first
        jsr     getprop
        bcc     @none
        tya                     ; go back to the start of it, and then past it
        bne     :+
        dec     prop+1
:       dey
        jsr     skip
        bra     @get
@first: lda     a0
        jsr     first
@get:   lda     (prop),y
        and     #$1F
@none:  jmp     storeb
