; demo.s - checks the speech code without an interpreter or a disk, and shows how to
; use it.  The test harness loads this at $0800, and the compressed Textalker at
; PACKED.  See README.md.

        .setcpu "6502"
        .feature string_escapes

PACKED  = $4000
src     = $80
dst     = $82
from    = $84
dist    = $86
bits    = $88
text    = $8A
HOME    = $FC58

        .word   $0800, end - $0800
        .org    $0800

        jsr     HOME
        lda     LCBANK1         ; read and write the language card
        lda     LCBANK1
        lda     #<PACKED
        sta     src
        lda     #>PACKED
        sta     src+1
        ldx     #$D0
        jsr     unpack
        lda     ROMIN
        jsr     spinit

        ldx     #<askmsg
        lda     #>askmsg
        jsr     print
@key:   jsr     getkey
        and     #$DF            ; accept lower case
        cmp     #'N'|$80
        beq     @go
        cmp     #'Y'|$80
        bne     @key
        jsr     spfast
@go:    jsr     forget
        jsr     HOME
        jsr     quiet
        ldx     #<statmsg
        lda     #>statmsg
        jsr     print
        jsr     aloud
        ldx     #<demomsg
        lda     #>demomsg
        jsr     print

line:   lda     #'>'
        jsr     say
        ldx     #0
@key:   stx     length
        jsr     getkey
        ldx     length
        and     #$7F
        cmp     #$0D
        beq     @done
        cmp     #$08
        beq     @erase
        cmp     #$7F            ; Delete
        beq     @erase
        cmp     #$20
        bcc     @key
        cpx     #30
        bcs     @key
        sta     buffer,x
        inx
        jsr     say
        jmp     @key
@erase: cpx     #0
        beq     @key
        dex
        lda     buffer,x
        jsr     erasech
        jmp     @key
@done:  jsr     say
        lda     #0
        sta     buffer,x
        ldx     #<saidmsg
        lda     #>saidmsg
        jsr     print
        ldx     #<buffer
        lda     #>buffer
        jsr     print
        ldx     #<dotmsg
        lda     #>dotmsg
        jsr     print
        jmp     line

; Print the text at A:X, up to a 0.  "|" is where a line is wrapped.
print:  stx     text
        sta     text+1
        ldy     #0
@next:  lda     (text),y
        beq     @done
        iny
        cmp     #'|'
        bne     @say
        jsr     wrapnl
        jmp     @next
@say:   jsr     say
        jmp     @next
@done:  rts

askmsg: .byte   "Fast speech? (Y/N) >", 0
statmsg: .byte  "STATUS LINE               SCORE: 0/1\r\r", 0
demomsg: .byte  "Dr. Smith said, \"This sentence is|broken over two lines.\" Was it spoken|"
        .byte   "without a pause in the middle?\r\rType something.\r\r", 0
saidmsg: .byte  "You typed: ", 0
dotmsg: .byte   ".\r\r", 0
length: .byte   0

        .include "speech.s"
        .include "unpack.s"
buffer: .res    32
end:
        .include "textalker.s"
