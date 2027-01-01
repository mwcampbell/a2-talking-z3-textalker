; boot.s - starts the machine, and reads the disk.  This is in the first sectors of
; track 0, and stays in memory afterward.
;
; The disk controller's ROM reads the number of sectors that's in the first byte, in
; order, to $0800 and up.  That takes a turn of the disk for each one, so the rest is
; read by the code here, which can take sectors in any order, and so can read a whole
; track in little more than one turn.
;
; Sectors are numbered here by the number that's in their address fields, which isn't
; the order that they have in a disk image; build.py takes care of that.

        .byte   (bootend - $0800) / 256
        jmp     boot

; build.py fills these in.  They also say what this disk is, when it's in the drive.
magic:  .byte   "ZTALK GAME"
gameid: .res    4               ; a CRC of the story
magicn  = * - magic
params:
syscnt: .byte   0               ; sectors taken by the interpreter and Textalker
packblk: .word  0               ; where the compressed part of the story is,
packcnt: .byte  0               ;   and how many sectors it takes
packpgs: .byte  0               ;   and how many pages it makes
rawcnt: .byte   0               ; pages after that that go in main memory
auxcnt: .byte   0               ; pages after that that go in auxiliary memory
pagedif: .word  0               ; page number + this = sector, for those pages
npages: .word   0               ; pages in the whole story
verdif: .word   0               ; see `opverify`
savepgs: .byte  0               ; pages to save: the stack and dynamic memory
slotlen: .byte  0               ; tracks for each saved game
slots:  .byte   0               ; how many fit on a disk
; for build.py
        .byte   STPAGE, MPAGES, STKPGS

TRIES   = 10                    ; for each sector; then it does this again after `recal`

; --- Reading --------------------------------------------------------------------------
;
; Read `nsecs` sectors, starting with `blk`, to `page` and the pages after it.  See
; `rdsec` for `where`.  Returns with the carry set if it failed.  Uses A, X and Y.
readrun:
        jsr     driveon
        lda     #1
        sta     retry
@track: jsr     plan
@seek:  lda     #TRIES
        sta     tries
        jsr     blktrk
        jsr     seek
@next:  jsr     rdsec
        bcs     @error
        bit     summing
        bpl     :+
        lda     #>secbuf
        jsr     addsum
:       dec     left
        bne     @next
        jsr     nexttrk
        bne     @track
        clc
        bra     driveoff
@error: dec     tries
        bne     @next
        dec     retry
        bmi     driveoff
        jsr     recal
        bra     @seek

driveoff:
        ldx     slot
        lda     MOTOR,x         ; it keeps turning for a second
        rts

driveon:
        ldx     slot
        lda     Q7L,x
        lda     MOTOR+1,x
        lda     drive
        beq     :+
        inx
:       lda     DRIVE1,x
        rts

; Fill in `want16` for the sectors that are on the same track as `blk`.  `left` is how
; many that is.
plan:   ldx     #15
        lda     #0
        sta     left
:       sta     want16,x
        dex
        bpl     :-
        lda     blk
        and     #15
        tax
        ldy     page
@fill:  lda     nsecs
        beq     @done
        tya
        bit     summing
        bmi     :+
        iny
        bra     @set
:       lda     #>secbuf        ; the sectors aren't being kept
@set:   sta     want16,x
        dec     nsecs
        inc     left
        inx
        cpx     #16
        bcc     @fill
@done:  sty     page
        rts

; Go on with the next track.  Returns with Z set if there's nothing more to do.
nexttrk:
        lda     blk
        ora     #15
        inc
        sta     blk
        bne     :+
        inc     blk+1
:       lda     nsecs
        rts

; The track that `blk` is on, in A
blktrk: lda     blk+1
        sta     temp
        lda     blk
        ldx     #4
:       lsr     temp
        ror
        dex
        bne     :-
        rts

; Read the next sector that comes by, if `want16` says where to put it, and then clear
; that.  Returns with the carry set if something's wrong, or if none came by.  Uses A, X
; and Y.
;
; `where` is 0 for main memory.  If not, the page number is one of these places:
;   $02-$BF   that page of auxiliary memory
;   $C0-$CF   $D000-$DFFF in bank 2 of its language card
;   $D0-$FF   the rest of its language card
rdsec:  tsx
        stx     rdsp
        lda     #18             ; give up after a whole turn
        sta     fields
@field: jsr     pollsw          ; look at the keyboard, in between sectors
        jsr     rdaddr
        lda     track
        cmp     curtrk
        bne     rdfail
        ldy     sector
        lda     want16,y
        bne     rdwant
        dec     fields
        bne     @field
rdfail: ldx     rdsp
        txs
        sec
        rts

rdwant:
        ldx     #<WRMAIN
        ldy     where
        beq     @hi
        ldx     #<WRAUX
        cmp     #$C0
        bcc     @hi
        ldx     #<ZPAUX
        cmp     #$D0
        bcs     @bank1
        adc     #$10
        bit     LCBANK2
        bit     LCBANK2
        bra     @hi
@bank1: bit     LCBANK1
        bit     LCBANK1
@hi:    stx     switch+1
        sta     put1+2
        dec     put1+2
        sta     put2+2
        sta     put3+2

; Find the start of the data, which has to be close by
        ldx     slot
        lda     #40
        sta     temp
@d5:    dec     temp
        beq     rdfail
        jsr     nibble
@is:    cmp     #$D5
        bne     @d5
        jsr     nibble
        cmp     #$AA
        bne     @is
        jsr     nibble
        cmp     #$AD
        bne     @is

; From here to the end of the sector, there are 32 cycles for each nibble.  The loops
; can't cross pages, and the two table addresses have to have a low byte of 0.
;
; First come the low two bits of all the bytes, 6 to a nibble, and then the high six
; bits of each byte.  Each has been exclusive-ORed with the one before it.
        ldx     #128-86         ; counting up to 128 leaves the N flag to end the loop
        lda     #0
rd1:    ldy     Q6L
        bpl     rd1
        eor     sixtab,y
        sta     twos-(128-86),x
        inx
        bpl     rd1
switch: sta     WRMAIN          ; go to the right kind of memory
        ldx     #128-86
rd2:    ldy     Q6L             ; 4 cycles
        bpl     rd2             ; 2
        eor     sixtab,y        ; 4
        ldy     twos-(128-86),x ; 4
        eor     bitstab,y       ; 4
put1:   sta     $10000-(128-86),x ; 5; and the page gets filled in
        and     #$FC            ; 2
        inx                     ; 2
        bpl     rd2             ; 3
        ldx     #128-86
rd3:    ldy     Q6L
        bpl     rd3
        eor     sixtab,y
        ldy     twos-(128-86),x
        eor     bitstab+1,y
put2:   sta     $FF00+86-(128-86),x
        and     #$FC
        inx
        bpl     rd3
        ldx     #128-84
rd4:    ldy     Q6L
        bpl     rd4
        eor     sixtab,y
        ldy     twos-(128-84),x
        eor     bitstab+2,y
put3:   sta     $FF00+172-(128-84),x
        and     #$FC
        inx
        bpl     rd4
rd5:    ldy     Q6L
        bpl     rd5
        eor     sixtab,y        ; now this should be 0
        .assert >(rd1) = >(*), error, "disk reading crosses a page"

        sta     WRMAIN
        sta     ZPMAIN
        bit     LCBANK2
        bit     LCBANK2
        tay
        bne     @bad
        ldy     sector
        lda     #0
        sta     want16,y
        clc
        rts
@bad:   sec
        rts

; Read the next address field, and check it.  Goes to `rdfail` if there isn't one.
rdaddr: ldx     slot
        stz     temp
        lda     #$E6            ; look through 26 * 256 nibbles, a little more than
        sta     temp2           ; there are on a track
@d5:    inc     temp
        bne     :+
        inc     temp2
        beq     rdbad
:       jsr     nibble
@is:    cmp     #$D5
        bne     @d5
        jsr     nibble
        cmp     #$AA
        bne     @is
        jsr     nibble
        cmp     #$96
        bne     @is
        ldy     #3              ; volume, track, sector, and then checksum; there's
        stz     sum             ; no time here to call `nibble`
@byte:  lda     Q6L,x
        bpl     @byte
        sec
        rol
        sta     temp2
:       lda     Q6L,x
        bpl     :-
        and     temp2
        pha
        eor     sum
        sta     sum
        dey
        bpl     @byte
        tay                     ; now this should be 0
        bne     rdbad
        pla
        pla
        sta     sector
        pla
        sta     track
        pla
        rts
rdbad:  jmp     rdfail

; Get the next nibble in A, with X set to `slot`.  Uses Y.  If there isn't one, there's
; no disk, or at least nothing like one: then this takes its time before giving up.
;
; A nibble can be missed if it's more than about 7 cycles from one look to the next.  DEY
; and BNE make it longer, but in the middle of a field, the next one always comes in the
; first four looks.
nibble: ldy     #0
@look:
.repeat 4
        lda     Q6L,x
        bmi     @ok
.endrepeat
        dey
        bne     @look
        lda     #200
        jsr     pause
        jmp     rdfail
@ok:    rts

; This becomes a JSR once there's something there to call.
pollsw: bit     poll
        rts

; --- Moving the head ------------------------------------------------------------------
;
; Go to track A.  Uses A, X and Y.
seek:   sta     curtrk
        asl
        sta     want
        stz     steps
        ldx     drive
        lda     halftrk,x
@step:  cmp     want
        beq     @rts
        sta     temp2
        bcc     @in
        sbc     want            ; A = how far there is to go
        dec     halftrk,x
        bra     @speed
@in:    eor     #$FF
        sec
        adc     want
        inc     halftrk,x
@speed: cmp     steps           ; speed up at the start, and slow down at the end
        bcc     :+
        lda     steps
:       cmp     #speedn
        bcc     :+
        lda     #speedn-1
:       tay
        lda     speed,y
        pha
        lda     halftrk,x
        jsr     magnet
        inx
        lda     PHASE0,x        ; turn on the next magnet
        pla
        pha
        jsr     pause
        lda     temp2
        jsr     magnet
        lda     PHASE0,x        ; and then turn off the last one
        pla
        jsr     pause
        inc     steps
        ldx     drive
        lda     halftrk,x
        cmp     want
        bne     @step
        pha
        lda     #100            ; let it come to rest
        jsr     pause
        pla
        jsr     magnet
        lda     PHASE0,x
@rts:   rts

; Forget where the head is, and go to track 0: this pushes against the stop, which is
; the noise that the drive makes when the machine is turned on.  Keeps `curtrk`.
recal:  lda     curtrk
        pha
        ldx     drive
        lda     #80
        sta     halftrk,x
        lda     #0
        jsr     seek
        pla
        sta     curtrk
        rts

; X = offset of the switch to turn off the magnet for half track A
magnet: and     #3
        asl
        ora     slot
        tax
        rts

; Wait A quarter milliseconds.  Uses A and Y.
pause:  ldy     #50
:       dey
        bne     :-
        dec
        bne     pause
        rts

; How long each half step takes, in quarter milliseconds, when that's how many steps
; have been taken or are left
speed:  .byte   30, 20, 17, 15, 13, 12
speedn  = * - speed

halftrk: .byte  0, 0            ; where the head is, for each drive
curtrk: .byte   0
summing: .byte  0               ; bit 7: see `sumrun`
retry:  .byte   0
fields: .byte   0

; --- Starting up ----------------------------------------------------------------------
SYSBLK  = (bootend - $0800) / 256       ; the interpreter starts right after this
SYSPAGE = $60                   ; where it's loaded before decompressing it

boot:   sei
        cld
        stx     slot            ; from the controller's ROM
        sta     STORE80
        sta     COL40
        jsr     HOME
        lda     LCBANK1
        lda     LCBANK1
        lda     slot            ; put the slot in the loops that have no time to
        ora     #<Q6L           ; look it up
        sta     rd1+1
        sta     rd2+1
        sta     rd3+1
        sta     rd4+1
        sta     rd5+1
        jsr     mktabs
        stz     drive
        stz     halftrk         ; the ROM has moved the head to track 0
        stz     where
@read:  lda     #SYSBLK
        sta     blk
        stz     blk+1
        lda     syscnt
        sta     nsecs
        lda     #SYSPAGE
        sta     page
        jsr     readrun
        bcs     @read           ; nothing that can report this is loaded yet
        stz     src
        lda     #SYSPAGE
        sta     src+1
        bit     LCBANK1
        bit     LCBANK1
        ldx     #$D0
        jsr     unpack          ; Textalker
        ldx     #>main
        jsr     unpack
        bit     LCBANK2
        bit     LCBANK2
        ldx     #$D0
        jsr     unpack
        jmp     start

; Make the tables for disk reading and writing.
;
; A disk nibble has bit 7 set, two adjacent 1s somewhere in the other bits, and at most
; one pair of adjacent 0s.  There are 64 of these, which stand for 0 to 63 in order.
; `sixtab` has 4 times that number for each nibble.
;
; `bitstab` has four bytes for each number: the first three are its bits 1-0, 3-2
; and 5-4 (each pair reversed), which are the low bits of three different bytes of the
; sector.  The fourth is the nibble.
mktabs: ldy     #0
        ldx     #$96
@nib:   txa
        asl
        sta     temp
        txa
        and     #$7F
        and     temp
        beq     @no
        txa
        ora     temp
        eor     #$FF
        and     #$7E
        beq     @yes
        sta     temp
        dec
        and     temp
        bne     @no
@yes:   tya
        sta     sixtab,x
        txa
        sta     bitstab+3,y
        iny
        iny
        iny
        iny
@no:    inx
        bne     @nib

        ldy     #0
@num:   tya
        lsr
        lsr
        ldx     #3
@pair:  stz     temp
        lsr
        rol     temp
        lsr
        rol     temp
        pha
        lda     temp
        sta     bitstab,y
        pla
        iny
        dex
        bne     @pair
        iny
        bne     @num
        rts

        .include "unpack.s"
        .include "lcread.s"
        .include "arith.s"
