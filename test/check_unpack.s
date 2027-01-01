; The program that check_unpack.py runs: unpacks $4000 to $1000, and then what
; follows it to $D000.
        .setcpu "6502"
src     = $80
dst     = $82
from    = $84
dist    = $86
bits    = $88
        .word   $0800, end - $0800
        .org    $0800
        lda     #$00
        sta     src
        lda     #$40
        sta     src+1
        ldx     #$10
        jsr     unpack
        ldx     #$D0
        jmp     unpack
        .include "unpack.s"
end:
