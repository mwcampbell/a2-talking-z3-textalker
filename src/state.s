; state.s - starting, restarting, ending, verifying, saving and restoring.  This is in
; main memory.  The opcodes here are called from core.s, and go back to it by jumping to
; `next`, or to `branch` with the result in the carry.

; --- Starting -------------------------------------------------------------------------
start:  stz     $03F4           ; Control-Reset starts over from the disk
        lda     #$20            ; JSR: from now on, look at the keyboard while
        sta     pollsw          ; reading the disk
        lda     slot
        sta     bootslot
        bit     ROMIN
        jsr     spinit
        jsr     clear
        ldx     #2*STREAM-1
:       lda     streams,x
        sta     PC,x
        dex
        bpl     :-
        ldx     #<fastmsg
        ldy     #>fastmsg
        jsr     askyn
        bcc     @slow
        bit     ROMIN
        jsr     spfast
@slow:  jsr     clear
        ldx     #<loadmsg
        ldy     #>loadmsg
        jsr     report
        jsr     loadmain
:       jsr     loadaux
        bcc     begin
        jsr     diskerr
        bra     :-

fastmsg: .byte  "Fast speech? (Y/N) >", 0
loadmsg: .byte  "The story is loading.", 0

; Start the story, which is in memory
begin:  jsr     pforget
        jsr     clear
        jsr     header
        jsr     stir
        ldx     #$FF
        txs
        lda     #<stack
        sta     sp
        lda     #>stack
        sta     sp+1
        lda     #<(stack-2)
        sta     fp
        lda     #>(stack-2)
        sta     fp+1
        stz     outmode
        stz     strm3
        stz     window
        lda     STORY+7
        sta     PC+ST_LO
        lda     STORY+6
        sta     PC+ST_PG
        stz     PC+ST_PG+1
        ldx     #PC
        jsr     getstream
        jmp     next

; Clear the screen, and forget what was to be printed
clear:  stz     wlen
        stz     spaces
        stz     upmax
        stz     lines
        lda     #22
        sta     maxline
        stz     col
        bit     ROMIN
        stz     WNDTOP
        jsr     HOME
        inc     WNDTOP
        jsr     HOME            ; now the cursor is below the status line
        jmp     core

; Tell the game what this interpreter can do, and get what we need from the header
header: lda     STORY+1         ; there's a status line and an upper window, but no
        and     #%10001111      ; variable-width font
        ora     #%00100000
        sta     STORY+1
        lda     #1              ; follows version 1.1 of the Standard
        sta     STORY+$32
        sta     STORY+$33

        sec                     ; global variables start with number 16
        lda     STORY+$0D
        sbc     #32
        sta     gl0
        sta     gl1
        lda     STORY+$0C
        sbc     #0
        clc
        adc     #STPAGE
        sta     gl0+1
        inc
        sta     gl1+1

        clc                     ; objects follow 31 words of defaults, and are 9
        lda     STORY+$0B       ; bytes each, starting with number 1
        adc     #31*2-9
        sta     objbase
        lda     STORY+$0A
        adc     #STPAGE
        sta     objbase+1
        rts

; Load the part of the story that goes in main memory.  The first part of it is
; compressed: read that to the top of memory, and unpack it to the start.
loadmain:
        lda     packblk
        sta     blk
        lda     packblk+1
        sta     blk+1
        lda     packcnt
        sta     nsecs
        sec
        lda     #$C0
        sbc     packcnt
        sta     page
        sta     src+1
        stz     src
        stz     where
        jsr     readrun
        bcs     @error
        ldx     #STPAGE
        jsr     unpack
        lda     rawcnt
        beq     @done
        sta     nsecs
        lda     packpgs
        jsr     pageblk
        lda     packpgs
        clc
        adc     #STPAGE
        sta     page
        jsr     readrun
        bcc     @done
@error: jsr     diskerr
        bra     loadmain
@done:  rts

; Load what fits in auxiliary memory.  See `getstream` for where each page goes.
loadaux:
        ldx     #0
:       stz     pgtab,x
        stz     used,x
        inx
        bne     :-
        stz     hand
        lda     auxcnt
        beq     @rts
        sta     nsecs
        clc
        adc     #2
        sta     temp            ; the place after the last page
        ldx     #2
@table: txa
        sec
        sbc     #<(2-MPAGES)
        sta     frpage,x
        tay
        cpx     #2+256-MPAGES   ; the table is only for page 256 on
        bcc     @low
        txa
        sta     pgtab,y
@low:   inx
        cpx     temp
        bne     @table
        lda     #MPAGES
        jsr     pageblk
        lda     #2
        sta     page
        lda     #1
        sta     where
        jsr     readrun
        lda     #0
        sta     where           ; (keeps the carry)
@rts:   rts

; blk = where page A of the story is
pageblk:
        ldx     #0
; ...or page X:A
pageblk2:
        clc
        adc     pagedif
        sta     blk
        txa
        adc     pagedif+1
        sta     blk+1
        rts

; --- The game disk --------------------------------------------------------------------
;
; There was an error reading the game disk.  Return when it's worth trying again.
diskerr:
        ldx     #<errmsg
        ldy     #>errmsg
        jsr     report

; Make sure that the game disk is in drive 1.
gamedisk:
        stz     drive
@try:   jsr     rdhead
        bcs     @ask
        ldx     #magicn-1
:       lda     secbuf+(magic-$0800),x
        cmp     magic,x
        bne     @ask
        dex
        bpl     :-
        rts
@ask:   ldx     #<gamemsg
        ldy     #>gamemsg
        jsr     ask
:       jsr     pkey
        cmp     #$0D
        bne     :-
        jsr     endline
        bra     @try
errmsg: .byte   "The disk can't be read.", 0
gamemsg: .byte  "Put the game disk in drive 1,|and press Return. >", 0

; Read the first sector of a disk to `secbuf`
rdhead: stz     blk
        stz     blk+1
rdblk:  lda     #1              ; ...or any sector
        sta     nsecs
        lda     #>secbuf
        sta     page
        stz     where
        jmp     readrun

; --- Restart, quit, and verify --------------------------------------------------------
opquit: jsr     showall
        ldx     #<endmsg
        ldy     #>endmsg
theend: jsr     report
        jsr     pforget         ; whatever's been typed wasn't meant for this
        ldx     #<againmsg
        ldy     #>againmsg
        jsr     ask
:       jsr     pkey
        and     #$DF
        cmp     #'R'
        bne     :-
        jsr     endline
        bra     restart
endmsg: .byte   "The game has ended.", 0
againmsg: .byte "Press R to start again. >", 0

; Something's wrong with the story.  Y:X is a message.
fatal:  phx
        phy
        jsr     showall
        ply
        plx
        bra     theend

oprestart:
        jsr     showall
restart:
        ldx     #<loadmsg
        ldy     #>loadmsg
        jsr     report
        jsr     gamedisk
        lda     STORY+$11       ; this stays the same
        pha
        jsr     loadmain
        pla
        sta     STORY+$11
        jmp     begin

; Check all the sectors that have the story.  Since some of it is compressed, build.py
; gives the difference between the sum of these sectors, and what the story's own
; checksum ought to be.
opverify:
        jsr     showall
        jsr     gamedisk
        stz     cksum
        stz     cksum+1
        lda     packblk
        sta     blk
        lda     packblk+1
        sta     blk+1
        sec                     ; val = number of sectors
        lda     npages
        sbc     packpgs
        sta     val
        lda     npages+1
        sbc     #0
        sta     val+1
        clc
        lda     val
        adc     packcnt
        sta     val
        bcc     @run
        inc     val+1
@run:   lda     val+1           ; read up to a few tracks at a time
        bne     @most
        lda     val
        beq     @sum
        cmp     #$80
        bcc     @some
@most:  lda     #$80
@some:  sta     nsecs
        sta     temp
        sec
        lda     val
        sbc     temp
        sta     val
        bcs     :+
        dec     val+1
:       lda     blk
        pha
        lda     blk+1
        pha
        lda     temp
        pha
        jsr     sumrun
        plx
        ply
        pla
        bcs     @no
        stx     temp
        adc     temp
        sta     blk
        tya
        adc     #0
        sta     blk+1
        bra     @run
@sum:   clc
        lda     cksum
        adc     verdif
        tax
        lda     cksum+1
        adc     verdif+1
        cmp     STORY+$1C
        bne     @no
        cpx     STORY+$1D
        bne     @no
        sec
        jmp     branch
@no:    clc
        jmp     branch

; Read `nsecs` sectors from `blk` without keeping them, and add them to `cksum`
sumrun: stz     where
        dec     summing
        jsr     readrun
        stz     summing
        rts

; Add the page of main memory at A to `cksum`.  Uses A and Y.
addsum: sta     ptr+1
        stz     ptr
        ldy     #0
        lda     cksum
@next:  clc
        adc     (ptr),y
        bcc     :+
        inc     cksum+1
:       iny
        bne     @next
        sta     cksum
        rts

; --- Save and restore -----------------------------------------------------------------
;
; A save disk has a few saved games, each on `slotlen` tracks.  The first sector of each
; has these things, and the rest are copies of `stack`, and of dynamic memory, which
; comes right after that.
;
; The start is laid out like a game disk's, and ends up at $0800 if someone starts the
; machine with a save disk; then it goes to BASIC.
SV_MAGIC = secbuf+(magic-$0800)
SV_ID   = secbuf+(gameid-$0800)
SV_USED = SV_ID+4               ; nonzero if there's a saved game
SV_SUM  = SV_ID+5               ; (2) checksum of the other sectors
SV_SP   = SV_ID+7               ; (2) the stack pointer.  PC and `fp` are there.
SV_SIZE = SV_ID+9

savetop: .byte  1
        jmp     $E000
        .byte   "ZTALK SAVE"
SAVETOP = * - savetop

opsave: jsr     showall
        dec     writing
        jsr     saveto
        bra     svdone
oprestore:
        jsr     showall
        stz     writing
        jsr     restfrom
svdone: php
        stz     writing
        lda     drive           ; will the game disk be needed in this drive?
        bne     @here
        lda     npages+1
        beq     @here
        lsr
        bne     @disk
        lda     npages
        cmp     #MPAGES-1       ; (256 of them aren't in this byte)
        bcc     @here
@disk:  jsr     gamedisk
@here:  stz     drive
        plp
        jmp     branch

; Save.  Returns with the carry set if it worked.
saveto: jsr     choose
        bcc     @stop
        lda     SV_USED
        beq     @go
        ldx     #<inusemsg
        ldy     #>inusemsg
        jsr     askyn
        bcs     @go
        jmp     cancel
@stop:  rts
@go:    ldx     #<savemsg
        ldy     #>savemsg
        jsr     report

        ldy     #4              ; put PC and `fp` at the top of the stack
:       ldx     saveregs,y
        lda     0,x
        sta     (sp),y
        dey
        bpl     :-

        jsr     newhead
        ldx     #3
:       lda     gameid,x
        sta     SV_ID,x
        dex
        bpl     :-
        inc     SV_USED
        lda     sp
        sta     SV_SP
        lda     sp+1
        sta     SV_SP+1
        lda     savepgs
        sta     SV_SIZE
        stz     cksum
        stz     cksum+1
        ldx     #0
@sum:   txa
        clc
        adc     #>stack
        jsr     addsum
        jsr     poll
        inx
        cpx     savepgs
        bne     @sum
        lda     cksum
        sta     SV_SUM
        lda     cksum+1
        sta     SV_SUM+1

        jsr     svblk           ; write everything else first
        inc     blk
        lda     #>stack
        sta     page
        lda     savepgs
        sta     nsecs
        jsr     writerun
        bcs     @error
        jsr     svblk           ; and then this sector
        jsr     wrhead
        bcs     @error
        jsr     check           ; read it all back
        bcc     @error
        ldx     #<savedmsg
        ldy     #>savedmsg
        jsr     report
        sec
@rts:   rts
@error: jsr     wrerror
        clc
        rts

inusemsg: .byte "There's a saved game there.|Replace it? (Y/N) >", 0
savemsg: .byte  "Saving.", 0
savedmsg: .byte "Saved.", 0
saveregs: .byte PC+ST_LO, PC+ST_PG, PC+ST_PG+1, fp, fp+1

; Restore.  Returns with the carry set if it worked.
restfrom:
        jsr     choose
        bcc     @rts
        ldx     #<nonemsg
        ldy     #>nonemsg
        lda     SV_USED
        beq     @say
        ldx     #3
:       lda     SV_ID,x
        cmp     gameid,x
        bne     @other
        dex
        bpl     :-
        ldx     #<restmsg
        ldy     #>restmsg
        jsr     report
        jsr     check           ; make sure that it's all there, before...
        bcc     @bad
        lda     #3
        sta     again
@read:  jsr     svblk           ; ...replacing what's in memory
        inc     blk
        lda     #>stack
        sta     page
        stz     where
        lda     savepgs
        sta     nsecs
        lda     STORY+$11       ; this stays the same
        pha
        jsr     readrun
        pla
        sta     STORY+$11
        bcc     @ok
        dec     again
        bne     @read
        ldx     #<badmsg        ; now there's nothing to go back to
        ldy     #>badmsg
        jmp     theend

@ok:    lda     SV_SP
        sta     sp
        lda     SV_SP+1
        sta     sp+1
        ldy     #4
:       ldx     saveregs,y
        lda     (sp),y
        sta     0,x
        dey
        bpl     :-
        jsr     header
        ldx     #PC
        jsr     getstream
        ldx     #<restdmsg
        ldy     #>restdmsg
        jsr     report
        sec
@rts:   rts
@other: ldx     #<othermsg
        ldy     #>othermsg
        bra     @say
@bad:   ldx     #<badmsg
        ldy     #>badmsg
@say:   jsr     report
        clc
        rts

restmsg: .byte  "Restoring.", 0
restdmsg: .byte "Restored.", 0
nonemsg: .byte  "There's no saved game there.", 0
othermsg: .byte "That was saved by a different story.", 0
badmsg: .byte   "That saved game can't be read.", 0

; Check the sectors of a saved game, with its first sector in `secbuf`.  That ends up
; there again.  Returns with the carry set if they're right.
check:  lda     SV_SIZE
        cmp     savepgs
        bne     @no
        stz     cksum
        stz     cksum+1
        jsr     svblk
        inc     blk
        lda     savepgs
        sta     nsecs
        jsr     sumrun
        bcs     @no
        jsr     svblk
        jsr     rdblk
        bcs     @no
        lda     SV_SUM
        cmp     cksum
        bne     @no
        lda     SV_SUM+1
        cmp     cksum+1
        bne     @no
        sec
        rts
@no:    clc
        rts

; Ask for a save disk and a position on it, and read the first sector of that to
; `secbuf`.  If this is for saving, it offers to prepare the disk.  Returns with the
; carry clear if the player doesn't want to go on.
choose: ldx     #<drivemsg
        ldy     #>drivemsg
        jsr     ask
@drive: jsr     pkey
        cmp     #$1B
        beq     @cancel
        cmp     #'1'
        bcc     @drive
        cmp     #'3'
        bcs     @drive
        jsr     echo
        sec
        sbc     #'1'
        sta     drive
        jsr     rdhead
        bcc     :+
        jmp     @blank

:       ldy     #SAVETOP-1      ; what sort of disk is it?
:       lda     secbuf,y
        cmp     savetop,y
        bne     @notsave
        dey
        cpy     #magic-$0800-1
        bne     :-
@pos:   ldx     #<posmsg        ; ask for a position
        ldy     #>posmsg
        jsr     puts
        lda     slots
        ora     #'0'
        jsr     psay
        ldx     #<posmsg2
        ldy     #>posmsg2
        jsr     puts
@key:   jsr     pkey
        cmp     #$1B
        beq     @cancel
        cmp     #'1'
        bcc     @key
        tax
        sbc     #'1'
        cmp     slots
        bcs     @key
        sta     position
        txa
        jsr     echo
        jsr     svblk
        jsr     rdblk
        bcs     @bad
        ldx     #9              ; something else might have been there before
:       lda     SV_MAGIC,x
        cmp     savetop+4,x
        bne     @empty
        dex
        bpl     :-
        sec
        rts
@empty: jsr     newhead
        sec
        rts
@cancel:
        jmp     cancel

@notsave:
        ldx     #9              ; is it a game?
:       lda     SV_MAGIC,x
        cmp     magic,x
        bne     @unknown
        dex
        bpl     :-
        ldx     #<isgame
        ldy     #>isgame
        bra     @say
@unknown:
        bit     writing
        bpl     @nosave
        ldx     #<eramsg
        ldy     #>eramsg
        jsr     askyn
        bcc     @again
        bra     @prep
@nosave:
        ldx     #<nosave
        ldy     #>nosave
        bra     @say

@bad:   ldx     #<errmsg
        ldy     #>errmsg
@say:   jsr     report
@again: jmp     choose

@blank: bit     writing
        bpl     @bad
        ldx     #<fmtmsg
        ldy     #>fmtmsg
        jsr     askyn
        bcc     @again
        ldx     #<fmtmsg2
        ldy     #>fmtmsg2
        jsr     report
        jsr     format
        bcs     @wrerr
@prep:  jsr     newhead
        stz     blk
        stz     blk+1
        jsr     wrhead
        bcs     @wrerr
        jmp     @pos
@wrerr: jsr     wrerror
        bra     @again

cancel: ldx     #<cancmsg
        ldy     #>cancmsg
        jsr     puts
        jsr     endline
        clc
        rts

drivemsg: .byte "Put a save disk in drive 1 or 2,|and press 1 or 2, or Escape. >", 0
posmsg: .byte   "Which position, from 1 to ", 0
posmsg2: .byte  "? >", 0
cancmsg: .byte  "Cancelled.", 0
isgame: .byte   "That's a game disk.", 0
nosave: .byte   "That's not a save disk.", 0
eramsg: .byte   "That's not a save disk.|Erase everything on it? (Y/N) >", 0
fmtmsg: .byte   "That disk isn't formatted,|or can't be read.|Erase and format it? (Y/N) >", 0
fmtmsg2: .byte  "Formatting.", 0
wperrmsg: .byte "That disk is write-protected.", 0
wrerrmsg: .byte "The disk can't be written.", 0

wrerror:
        ldx     #<wperrmsg
        ldy     #>wperrmsg
        bit     wprot
        bmi     :+
        ldx     #<wrerrmsg
        ldy     #>wrerrmsg
:       jmp     report

; blk = the first sector of `position`
svblk:  stz     blk+1
        lda     #0
        ldx     position
        beq     @x16
:       clc
        adc     slotlen
        dex
        bne     :-
@x16:   ldx     #4
:       asl
        rol     blk+1
        dex
        bne     :-
        sta     blk
        rts

; Make the first sector of an empty position in `secbuf`
newhead:
        ldx     #0
:       stz     secbuf,x
        inx
        bne     :-
        ldx     #SAVETOP-1
:       lda     savetop,x
        sta     secbuf,x
        dex
        bpl     :-
        rts

; Write `secbuf` to `blk`
wrhead: lda     #1
        sta     nsecs
        lda     #>secbuf
        sta     page
        jmp     writerun

; Ask the question at Y:X.  Returns with the carry set for yes.  These can be about erasing
; something, so a key that was typed before the question doesn't count as the answer.
askyn:  phx
        phy
        jsr     pforget
        ply
        plx
        jsr     ask
@key:   jsr     pkey
        tax
        and     #$DF
        cmp     #'Y'
        beq     @yes
        cmp     #'N'
        bne     @key
        txa
        jsr     echo
        clc
        rts
@yes:   txa
        jsr     echo
        sec
        rts

; Say the key in A, and end the line.  Keeps A.
echo:   pha
        jsr     psay
        jsr     endline
        pla
        rts

again:  .byte   0
wprot:  .byte   0               ; bit 7: a disk was write-protected
