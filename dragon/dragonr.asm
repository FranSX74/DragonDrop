********************************************************************
* DragonR - DragonDROP remote: a resident agent for Dragon BASIC.
*
*   CLEAR 200,&H73FF
*   LOADM"DRAGONR"      (or CLOADM)
*   EXEC
*
* DragonR hooks the console input vector (RVEC4, $016A). While BASIC
* waits for a key, the agent talks to the PC through the 6551 ACIA
* ($FF04) and a Hayes modem: it dials HOST (ATDT), keeps the
* connection, and lets the PC type keys, read the text screen and move
* files.
*
* Frames both ways: type (1 byte), length (2 bytes, LE), payload.
* This is the MSXR protocol of MSXRemote:
*   PC -> Dragon  K text   keys to type (answer k when typed)
*                 S        read the text screen
*                 P        ping
*                 A        answer to a hello
*                 F/D/E/C  write a file;  U  read a file
*   Dragon -> PC  H name   hello / heartbeat
*                 S hdr+txt  mode, width, rows, csrx, csry, stride, text
*                 k        keys typed
*                 P        pong
*                 f/d/e    file write status;  u/D/Z  file read
********************************************************************

                    pragma    nodollarlocal

                    ifndef    CODEORG
CODEORG             equ       $7400
                    endc

* BASIC
DEVNUM              equ       $6F
CINFLG              equ       $70
MEMSIZ              equ       $27
CURPOS              equ       $88
TIMER               equ       $0112
RVEC4               equ       $016A       ; console input
RVEC17              equ       $0191       ; error driver
CHROUT              equ       $A002       ; [CHROUT] = put A to DEVNUM
CONIN               equ       $B50A       ; get A from DEVNUM (8 bits)
POLCAT              equ       $A000       ; [POLCAT] = scan the keyboard
BLINK               equ       $BBB5       ; blink the cursor, ~10 ms
CINEND              equ       $B542       ; end of console input (A = key)
STROUT              equ       $90E5       ; print the string at X-1 (0 ends)
SCREEN              equ       $0400

* 6551 ACIA
ACIAD               equ       $FF04
ACIAS               equ       $FF05
ACIACMD             equ       $FF06
ACIACTL             equ       $FF07

* Times in 1/50 s
T_BEAT              equ       100         ; heartbeat
T_REDIAL            equ       500         ; between dial attempts
T_FRAME             equ       100         ; rest of a frame
T_DIAL              equ       1500        ; answer to ATDT
T_WAIT              equ       1000        ; next frame of a file

RXMAX               equ       260         ; biggest payload taken

                    org       CODEORG

start               bra       install
                    fcc       "DRGR"
* Entry points for the BASIC lines DragonR types ($7406...)
p_tab                    jmp       p_exists
                    jmp       p_write
                    jmp       p_done
                    jmp       g_read
                    jmp       g_done
* The PC address, patched by the PC tool. Ends with 0.
host                fcc       "127.0.0.1:8192"
                    fill      0,48-14
name                fcn       "DRAGON"

********************************************************************
* Install: hook RVEC4, set up the ACIA
install             ldd       <MEMSIZ
                    cmpd      #CODEORG
                    blo       inst1
                    leax      msg_clear-1,pcr
                    jmp       STROUT
inst1               lda       RVEC4
                    cmpa      #$7E
                    bne       inst2
                    ldd       RVEC4+1
                    cmpd      #hook
                    beq       inst3       ; already in place
                    std       oldhook+1
inst2               orcc      #$50
                    ldd       #hook
                    std       RVEC4+1
                    lda       #$7E
                    sta       RVEC4
                    lda       RVEC17
                    cmpa      #$7E
                    bne       inst4
                    ldd       RVEC17+1
                    std       olderr+1
inst4               ldd       #errhook
                    std       RVEC17+1
                    lda       #$7E
                    sta       RVEC17
                    andcc     #$AF
inst3               bsr       acia_init
                    clr       online
                    ldd       TIMER
                    subd      #T_REDIAL
                    std       v_dial
                    leax      msg_hello-1,pcr
                    jmp       STROUT

* ACIA: 19200 baud, 8N1, DTR on, no ACIA interrupts
acia_init           lda       #$1F
                    sta       ACIACTL
                    lda       #$0B
                    sta       ACIACMD
                    lda       ACIAS
                    lda       ACIAD
                    rts

msg_clear           fcc       "?CLEAR 200,&H73FF FIRST"
                    fcb       13,0
msg_hello           fcc       "DRAGONR 0.1 READY"
                    fcb       13,0

********************************************************************
* Console input hook. BASIC calls it with JSR from $B50A.
hook                tst       <DEVNUM
                    beq       hook1
oldhook             jmp       $B64B       ; the previous hook (patched)
hook1               leas      2,s         ; we finish console input here
                    clr       <CINFLG
                    pshs      b,x
                    tst       rpend
                    beq       hloop
                    jsr       scr_restore
hloop               jsr       BLINK
                    jsr       [POLCAT]
                    bne       hkey
                    bsr       nextkey
                    bne       hkey
                    jsr       netpoll
                    bra       hloop
hkey                jmp       CINEND

* Next key typed by the PC: A, or Z set if none. Sends k when the
* queue empties.
nextkey             ldx       kq_head
                    cmpx      kq_tail
                    beq       nk_none
                    lda       ,x+
                    stx       kq_head
                    cmpx      kq_tail
                    bne       nk_map
                    pshs      a
                    ldx       #kqueue
                    stx       kq_head
                    stx       kq_tail
                    tst       online
                    beq       nk_k
                    lda       #'k
                    ldx       #0
                    jsr       sendhdr
nk_k                puls      a
* PC codes to Dragon keys
nk_map              cmpa      #'a
                    blo       nk1
                    cmpa      #'z
                    bhi       nk1
                    suba      #$20
                    bra       nk_ok
nk1                 cmpa      #28         ; right
                    bne       nk2
                    lda       #9
                    bra       nk_ok
nk2                 cmpa      #29         ; left
                    beq       nk_bs
                    cmpa      #127        ; DEL
                    bne       nk3
nk_bs               lda       #8
                    bra       nk_ok
nk3                 cmpa      #30         ; up
                    bne       nk4
                    lda       #94
                    bra       nk_ok
nk4                 cmpa      #31         ; down
                    bne       nk5
                    lda       #10
                    bra       nk_ok
nk5                 cmpa      #27         ; ESC = BREAK
                    bne       nk_ok
                    lda       #3
nk_ok               andcc     #$FB        ; Z clear: a key
                    tsta
                    bne       nk_ret
                    lda       #' '        ; never give 0
nk_ret              rts
nk_none             clra                  ; Z set
                    rts

********************************************************************
* Network work while BASIC waits
netpoll             tst       online
                    bne       np_on
* off line: dial now and then
                    ldd       TIMER
                    subd      v_dial
                    cmpd      #T_REDIAL
                    blo       np_ret
                    ldd       TIMER
                    std       v_dial
                    jmp       dial
np_on               lda       ACIAS
                    bita      #$20        ; /DCD high: carrier lost
                    bne       np_lost
                    bita      #$08
                    beq       np_beat
                    jmp       rxframe
np_beat             ldd       TIMER
                    subd      v_tx
                    cmpd      #T_BEAT
                    blo       np_ret
                    jmp       hello
np_lost             clr       online
np_ret              rts

* Dial HOST. Sets online if the modem says CONNECT.
dial                leax      at_init,pcr
                    jsr       txstr
                    ldd       #25
                    jsr       drain       ; OK, echo, whatever
                    leax      at_dial,pcr
                    jsr       txstr
                    ldx       #host
                    jsr       txstr
                    lda       #13
                    jsr       txbyte
* Wait for a line: CONNECT goes on line, anything else fails
                    ldd       TIMER
                    std       v_rx
                    clr       dlpos
dl_wait             ldd       TIMER
                    subd      v_rx
                    cmpd      #T_DIAL
                    bhs       dl_fail
                    lda       ACIAS
                    bita      #$08
                    beq       dl_wait
                    lda       ACIAD
                    cmpa      #13
                    beq       dl_eol
                    cmpa      #10
                    beq       dl_eol
                    ldb       dlpos
                    cmpb      #4
                    bhs       dl_wait     ; past CONN, or no match
                    leax      s_conn,pcr
                    cmpa      b,x
                    bne       dl_bad
                    inc       dlpos
                    bra       dl_wait
dl_bad              lda       #$FF
                    sta       dlpos
                    bra       dl_wait
dl_eol              lda       dlpos
                    beq       dl_wait     ; empty line
                    cmpa      #4
                    lbne      dl_fail
                    ldd       #5          ; the LF after CONNECT
                    jsr       drain
                    lda       #1
                    sta       online
                    ldx       #kqueue
                    stx       kq_head
                    stx       kq_tail
                    jmp       hello
dl_fail             rts

s_conn              fcc       "CONN"
at_init             fcb       13
                    fcc       "ATE0&C1&K0"
                    fcb       13,0
at_dial             fcn       "ATDT"

* Send the string at X (0 ends)
txstr               lda       ,x+
                    beq       txs9
                    bsr       txbyte
                    bra       txstr
txs9                rts

* Send A
txbyte              pshs      a
txb1                lda       ACIAS
                    bita      #$10
                    beq       txb1
                    puls      a
                    sta       ACIAD
                    rts

* Throw away what arrives for D ticks
drain               addd      TIMER
                    std       v_rx
dr1                 lda       ACIAS
                    bita      #$08
                    beq       dr2
                    lda       ACIAD
dr2                 ldd       TIMER
                    subd      v_rx
                    bmi       dr1
                    rts

* Receive one byte into A, waiting up to T_FRAME from v_rx.
* Carry set on time out.
rxbyte              lda       ACIAS
                    bita      #$08
                    bne       rxb1
                    ldd       TIMER
                    subd      v_rx
                    cmpd      v_tmo
                    blo       rxbyte
                    orcc      #1
                    rts
rxb1                lda       ACIAD
                    andcc     #$FE
                    rts

* Send frame header: type A, length X
sendhdr             bsr       txbyte
                    tfr       x,d
                    exg       a,b
                    bsr       txbyte      ; low byte
                    tfr       b,a
                    bsr       txbyte      ; high byte
                    ldd       TIMER
                    std       v_tx
                    rts

* Hello / heartbeat
hello               ldx       #name
                    ldb       #0
hl1                 tst       b,x
                    beq       hl2
                    incb
                    bra       hl1
hl2                 pshs      b
                    clra
                    tfr       d,x
                    lda       #'H
                    bsr       sendhdr
                    puls      b
                    ldx       #name
                    bra       txstr

********************************************************************
* A frame is coming: read it all, then act on it
rxframe             ldd       #T_FRAME
                    std       v_tmo
                    ldd       TIMER
                    std       v_rx
                    bsr       rxbyte
                    bcs       rf_drop
                    sta       rxtype
                    bsr       rxbyte
                    bcs       rf_drop
                    sta       rxlen+1
                    bsr       rxbyte
                    bcs       rf_drop
                    sta       rxlen
                    ldx       #rxbuf
                    ldy       rxlen
                    beq       rf_do
rf_loop             bsr       rxbyte
                    bcs       rf_drop
                    cmpx      #rxbuf+RXMAX
                    bhs       rf_skip     ; too long: keep only RXMAX
                    sta       ,x+
rf_skip             leay      -1,y
                    bne       rf_loop
rf_do               lda       rxtype
                    cmpa      #'K
                    beq       do_keys
                    cmpa      #'S
                    beq       do_screen
                    cmpa      #'P
                    beq       do_ping
                    cmpa      #'F
                    lbeq      do_put
                    cmpa      #'U
                    lbeq      do_get
rf_drop             rts

do_ping             lda       #'P
                    ldx       #0
                    jmp       sendhdr


* Keys: add to the queue
do_keys             ldx       #rxbuf
                    ldy       kq_tail
                    ldd       rxlen
                    cmpd      #RXMAX
                    bls       dk1
                    ldd       #RXMAX
dk1                 tfr       d,u
                    cmpu      #0
                    beq       dk9
dk2                 cmpy      #kqueue+KQMAX
                    bhs       dk9
                    lda       ,x+
                    sta       ,y+
                    leau      -1,u
                    cmpu      #0
                    bne       dk2
dk9                 sty       kq_tail
                    rts

* Screen: 6 header bytes + 512 characters
do_screen           lda       #'S
                    ldx       #6+512
                    jsr       sendhdr
                    clra                  ; mode 0
                    jsr       txbyte
                    lda       #32         ; width
                    jsr       txbyte
                    lda       #16         ; rows
                    jsr       txbyte
                    ldd       <CURPOS
                    subd      #SCREEN
                    pshs      b
                    andb      #31
                    tfr       b,a
                    jsr       txbyte      ; cursor x
                    ldd       <CURPOS
                    subd      #SCREEN
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb
                    tfr       b,a
                    jsr       txbyte      ; cursor y
                    puls      b
                    lda       #32         ; stride
                    jsr       txbyte
                    ldx       #SCREEN
ds1                 lda       ,x+
                    bsr       vdg2asc
                    jsr       txbyte
                    cmpx      #SCREEN+512
                    blo       ds1
                    rts

* VDG code to ASCII: inverse letters as lower case, blocks as #
vdg2asc             tsta
                    bpl       va1
                    bita      #$0F
                    beq       va_sp
                    lda       #'#
                    rts
va_sp               lda       #' '
                    rts
va1                 cmpa      #$20
                    bhs       va2
                    adda      #$60        ; inverse @A-Z[\]^_ -> `a-z{|}~
                    cmpa      #$7F
                    blo       va9
                    lda       #'_
va9                 rts
va2                 cmpa      #$40
                    blo       va9         ; inverse digits and signs
                    cmpa      #$60
                    blo       va9         ; @A-Z[\]^_
                    suba      #$40        ; space, digits, signs
                    rts

********************************************************************
* Files. DragonR types BASIC lines that open the file and EXEC back
* into DragonR, so the DOS in use (DragonDOS, DOSPLUS, HDB-DOS) does
* the work through BASIC's own device #1.
FS_PROBE            equ       1           ; put: does it exist?
FS_OPENW            equ       2           ; put: OPEN"O"
FS_WRITE            equ       3           ; put: data
FS_CLOSEW           equ       4           ; put: CLOSE
FS_OPENR            equ       5           ; get: OPEN"I"
FS_READ             equ       6           ; get: data
FS_CLOSER           equ       7           ; get: CLOSE

* F flag name: write a file
do_put              lda       #'f
                    bsr       fbusy
                    bne       fb_ret
                    bsr       getname
                    bcs       put_bad
                    jsr       scr_save
                    lda       rxbuf
                    cmpa      #'O
                    beq       put_w
                    lda       #FS_PROBE
                    sta       fstate
                    leax      l_probe,pcr
                    jmp       inject
put_w               lda       #FS_OPENW
                    sta       fstate
                    bra       inj_write
put_bad             lda       #'f
                    ldb       #2
                    jmp       status

* U name: read a file
do_get              lda       #'u
                    bsr       fbusy
                    bne       fb_ret
                    bsr       getname
                    bcs       get_bad
                    jsr       scr_save
                    lda       #FS_OPENR
                    sta       fstate
                    leax      l_read,pcr
                    jmp       inject
get_bad             lda       #'u
                    ldb       #1
                    jmp       status

inj_write           leax      l_write,pcr
                    jmp       inject

* Busy (keys still to type, or a file on the way): status 4, and
* the PC tries later. Z clear if busy.
fbusy               ldx       kq_head
                    cmpx      kq_tail
                    bne       fb_yes
                    tst       fstate
                    bne       fb_yes
                    rts                   ; Z set
fb_yes              ldb       #4
                    bsr       status
                    andcc     #$FB
fb_ret              rts

* Name from rxbuf+1 (frame F) or rxbuf (frame U) to fname.
* Carry set if bad.
getname             ldx       #rxbuf
                    lda       rxtype
                    cmpa      #'F
                    bne       gn0
                    leax      1,x
gn0                 ldy       #fname
                    ldb       #12
gn1                 lda       ,x+
                    beq       gn9
                    cmpa      #'"
                    beq       gn_bad
                    cmpa      #' '
                    bls       gn_bad
                    cmpa      #'a
                    blo       gn2
                    cmpa      #'z
                    bhi       gn2
                    suba      #$20
gn2                 sta       ,y+
                    decb
                    bne       gn1
                    tst       ,x
                    bne       gn_bad
gn9                 cmpy      #fname
                    beq       gn_bad
                    clr       ,y
                    andcc     #$FE
                    rts
gn_bad              orcc      #1
                    rts

* Send a one-byte status frame: type A, status B
status              pshs      b
                    ldx       #1
                    jsr       sendhdr
                    puls      a
                    jmp       txbyte

* Queue the line at X: text, then fname where a 1 is, ends with 0
inject              ldy       kq_tail
inj1                lda       ,x+
                    beq       inj9
                    cmpa      #1
                    bne       inj3
                    ldu       #fname
inj2                lda       ,u+
                    beq       inj1
                    sta       ,y+
                    bra       inj2
inj3                sta       ,y+
                    bra       inj1
inj9                sty       kq_tail
                    rts

l_probe             fcc       'OPEN"I",#1,"'
                    fcb       1
                    fcc       '":CLOSE#1:EXEC&H7406'
                    fcb       13,0
l_write             fcc       'OPEN"O",#1,"'
                    fcb       1
                    fcc       '":EXEC&H7409:CLOSE#1:EXEC&H740C'
                    fcb       13,0
l_read              fcc       'OPEN"I",#1,"'
                    fcb       1
                    fcc       '":EXEC&H740F:CLOSE#1:EXEC&H7412'
                    fcb       13,0
l_close             fcc       'CLOSE:EXEC&H7412'
                    fcb       13,0

* EXEC: the probe opened the file, so it exists
p_exists            lda       fstate
                    cmpa      #FS_PROBE
                    bne       px9
                    lda       #'f
                    ldb       #1
                    jsr       status
fs_end              clr       fstate
                    lda       #1
                    sta       rpend
px9                 rts

* EXEC: the file is open for output. Take D frames until E.
p_write             lda       fstate
                    cmpa      #FS_OPENW
                    bne       px9
                    lda       #FS_WRITE
                    sta       fstate
                    lda       #'f
                    clrb
                    jsr       status
pw_next             ldd       #T_WAIT
                    std       v_tmo
                    ldd       TIMER
                    std       v_rx
                    jsr       rxbyte
                    bcs       pw_lost
                    sta       rxtype
                    jsr       rxbyte
                    bcs       pw_lost
                    sta       fcount+1
                    jsr       rxbyte
                    bcs       pw_lost
                    sta       fcount
                    ldy       fcount
                    lda       rxtype
                    cmpa      #'D
                    beq       pw_data
                    cmpa      #'E
                    beq       pw_end
                    cmpa      #'C
                    beq       pw_end
* anything else: skip it
pw_skip             cmpy      #0
                    beq       pw_next
                    ldd       TIMER
                    std       v_rx
                    jsr       rxbyte
                    bcs       pw_lost
                    leay      -1,y
                    bra       pw_skip
pw_data             cmpy      #0
                    beq       pw_ack
                    ldd       TIMER
                    std       v_rx
                    jsr       rxbyte
                    bcs       pw_lost
                    ldb       #1
                    stb       <DEVNUM
                    jsr       [CHROUT]
                    clr       <DEVNUM
                    leay      -1,y
                    bra       pw_data
pw_ack              lda       #'d
                    clrb
                    jsr       status
                    bra       pw_next
pw_end              lda       #FS_CLOSEW
                    sta       fstate
                    rts
* The PC is gone: close the file and forget it
pw_lost             clr       fstate
                    clr       online
                    lda       #1
                    sta       rpend
                    rts

* EXEC: closed after writing
p_done              lda       fstate
                    cmpa      #FS_CLOSEW
                    lbne       px9
                    lda       #'e
                    clrb
                    jsr       status
                    jmp       fs_end

* EXEC: the file is open for input. Send it in D frames, then Z.
* The size is not known before: u says FFFFFFFF.
g_read              lda       fstate
                    cmpa      #FS_OPENR
                    bne       gr_ret
                    lda       #FS_READ
                    sta       fstate
                    lda       #'u
                    ldx       #5
                    jsr       sendhdr
                    clra
                    jsr       txbyte
                    lda       #$FF
                    jsr       txbyte
                    jsr       txbyte
                    jsr       txbyte
                    jsr       txbyte
gr_blk              ldx       #rxbuf
gr_byte             stx       gr_ptr
                    clr       <CINFLG
                    lda       #1
                    sta       <DEVNUM
                    pshs      x
                    jsr       CONIN
                    puls      x
                    clr       <DEVNUM
                    tst       <CINFLG
                    bne       gr_eof
                    sta       ,x+
                    cmpx      #rxbuf+256
                    blo       gr_byte
                    bsr       gr_send
                    bra       gr_blk
gr_eof              bsr       gr_send
                    lda       #'Z
                    clrb
                    jsr       status
                    lda       #FS_CLOSER
                    sta       fstate
gr_ret              rts
* Send rxbuf up to X as a D frame
gr_send             tfr       x,d
                    subd      #rxbuf
                    tfr       d,x
                    lda       #'D
                    pshs      x
                    jsr       sendhdr
                    puls      y
                    ldx       #rxbuf
gs1                 cmpy      #0
                    beq       gs9
                    lda       ,x+
                    jsr       txbyte
                    leay      -1,y
                    bra       gs1
gs9                 rts

* EXEC: closed after reading
g_done              lda       fstate
                    cmpa      #FS_CLOSER
                    bne       gr_ret
                    jmp       fs_end

* BASIC error while a file is on the way
errhook             pshs      a,b,x,y,u
                    stb       lasterr
                    lda       fstate
                    beq       eh_out
                    cmpa      #FS_PROBE
                    bne       eh2
* not there: go on to write it
                    lda       #FS_OPENW
                    sta       fstate
                    jsr       inj_write
                    bra       eh_out
eh2                 ldb       #2
                    cmpa      #FS_OPENW
                    bne       eh3
                    lda       #'f
                    bra       eh_st
eh3                 cmpa      #FS_WRITE
                    bne       eh4
                    lda       #'d
                    bra       eh_cl
eh4                 cmpa      #FS_CLOSEW
                    bne       eh5
                    lda       #'e
                    bra       eh_st
eh5                 cmpa      #FS_OPENR
                    bne       eh6
                    lda       #'u
                    ldb       #1
                    bra       eh_st
eh6                 cmpa      #FS_READ
                    bne       eh_st0
                    ldx       gr_ptr      ; past the end: send what is left
                    tst       online
                    beq       eh_cl2
                    jsr       gr_send
                    lda       #'Z
                    clrb
                    bra       eh_cl
eh_cl               tst       online
                    beq       eh_cl2
                    jsr       status
* close #1 and tidy up the screen
eh_cl2              lda       #FS_CLOSER
                    sta       fstate
                    leax      l_close,pcr
                    jsr       inject
                    bra       eh_out
eh_st0              clra                  ; FS_CLOSER: nothing to say
eh_st               tsta
                    beq       eh_end
                    tst       online
                    beq       eh_end
                    jsr       status
eh_end              clr       fstate
                    lda       #1
                    sta       rpend
eh_out              puls      a,b,x,y,u
olderr              jmp       $B64B       ; the previous hook (patched)

* Keep the screen while DragonR types its lines
scr_save            ldx       #SCREEN
                    ldy       #scrbuf
ss1                 ldd       ,x++
                    std       ,y++
                    cmpx      #SCREEN+512
                    blo       ss1
                    ldd       <CURPOS
                    std       scrpos
                    clr       rpend
                    rts
scr_restore         ldx       #scrbuf
                    ldy       #SCREEN
sr1                 ldd       ,x++
                    std       ,y++
                    cmpy      #SCREEN+512
                    blo       sr1
                    ldd       scrpos
                    std       <CURPOS
                    clr       rpend
                    rts

********************************************************************
* Variables
KQMAX               equ       256
online              fcb       0
dlpos               fcb       0
rpend               fcb       0
fstate              fcb       0
v_tmo               fdb       T_FRAME
fcount              fdb       0
gr_ptr              fdb       0
lasterr             fcb       0
rxtype              fcb       0
rxlen               fdb       0
v_dial              fdb       0
v_tx                fdb       0
v_rx                fdb       0
kq_head             fdb       kqueue
kq_tail             fdb       kqueue
endcode
kqueue              equ       endcode
rxbuf               equ       kqueue+KQMAX
scrbuf              equ       rxbuf+RXMAX
scrpos              equ       scrbuf+512
fname               equ       scrpos+2
ramend              equ       fname+13

                    ifgt      ramend-$8000
                    error     "DragonR does not fit under $8000"
                    endc
                    ifne      p_tab-CODEORG-6
                    error     "the EXEC addresses in the typed lines are wrong"
                    endc

                    end       start
