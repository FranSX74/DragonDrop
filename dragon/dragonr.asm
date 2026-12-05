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
RVEC17              equ       $018E       ; error driver, first hook (RVEC16)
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

start               bra       install0
                    fcc       "DRGR"
* Entry points ($7406...)
p_tab               jmp       dropmain    ; EXEC &H7406: DragonDrop
                    jmp       sendmain    ; EXEC &H7409: DragonSend
                    jmp       rs_back     ; $740C: see runst
* The PC address, patched by the PC tool. Ends with 0.
host                fcc       "127.0.0.1:6809"
                    fill      0,48-14
name                fcn       "DRAGON"

********************************************************************
* Install: hook RVEC4 and RVEC17, set up the ACIA. Carry set if
* there is no room.
install0            bsr       install
                    rts
install             ldd       <MEMSIZ
                    cmpd      #CODEORG
                    blo       inst1
                    leax      msg_clear-1,pcr
                    jsr       STROUT
                    orcc      #1
                    rts
inst1               lda       RVEC4
                    cmpa      #$7E
                    bne       inst2
                    ldd       RVEC4+1
                    cmpd      #hook
                    beq       inst9       ; already in place
                    std       oldhook+1
inst2               orcc      #$50
                    ldd       #hook
                    std       RVEC4+1
                    lda       #$7E
                    sta       RVEC4
                    lda       RVEC17
                    cmpa      #$7E
                    bne       inst4
                    ldx       RVEC17+1
                    stx       olderr+1
                    ldd       5,x         ; DragonDOS: CLR <$F6 there
                    cmpd      #$0FF6
                    bne       inst4
                    inc       isddos
inst4               ldd       #errhook
                    std       RVEC17+1
                    lda       #$7E
                    sta       RVEC17
                    andcc     #$AF
                    bsr       acia_init
                    clr       online
                    ldd       TIMER
                    subd      #T_REDIAL
                    std       v_dial
                    leax      msg_hello-1,pcr
                    jsr       STROUT
inst9               andcc     #$FE
                    rts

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
                    clr       pr_on       ; a DOS that never came back
                    pshs      b,x
hloop               jsr       BLINK
                    jsr       [POLCAT]
                    bne       hkey
                    bsr       nextkey
                    bne       hkey
                    jsr       netpoll
                    bra       hloop
hkey                clr       <CINFLG     ; a file read may have set it
                    jmp       CINEND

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
np_on               tst       pb_full
                    lbne      rxframe
                    lda       ACIAS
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
* Skip the LF after CONNECT, but keep a frame byte that may follow
                    clr       pb_full
                    ldd       TIMER
                    std       v_rx
                    ldd       #5
                    std       v_tmo
dl_lf               jsr       rxbyte
                    bcs       dl_on
                    cmpa      #10
                    beq       dl_lf
                    cmpa      #13
                    beq       dl_lf
                    sta       pb_byte
                    inc       pb_full
dl_on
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
rxbyte              tst       pb_full
                    beq       rxbyte0
                    clr       pb_full
                    lda       pb_byte
                    andcc     #$FE
                    rts
rxbyte0             lda       ACIAS
                    bita      #$08
                    bne       rxb1
                    ldd       TIMER
                    subd      v_rx
                    cmpd      v_tmo
                    blo       rxbyte0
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
                    jmp       txstr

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
rf_loop             jsr       rxbyte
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
* Files. DragonR runs OPEN and CLOSE statements itself (crunched, through
* BASIC's statement dispatcher), so the DOS in use (DragonDOS, DOSPLUS,
* HDB-DOS) does the work through BASIC's device #1. BASIC errors inside
* are caught by the error hook (see protect).
T_OPEN              equ       $9B
T_CLOSE             equ       $9C
T_EXEC              equ       $A4
CHARAD              equ       $A6
GETNCH              equ       $9F
STMTAB              equ       $0123       ; -> statement address table

* Run the routine at X so that a BASIC error comes back here with
* carry set (B = error code) instead of stopping BASIC. Carry clear
* if the routine ends normally. Keeps nothing.
protect             ldd       <CHARAD
                    pshs      d
                    lda       <DEVNUM
                    pshs      a
                    sts       pr_sp
                    inc       pr_on
                    jsr       ,x
pr_ok               clr       pr_on
                    puls      a
                    sta       <DEVNUM
                    puls      d
                    std       <CHARAD
                    andcc     #$FE
                    rts
* from errhook, S already back at pr_sp
pr_err              clr       pr_on
                    puls      a
                    sta       <DEVNUM
                    puls      d
                    std       <CHARAD
                    ldb       lasterr
                    orcc      #1
                    rts

* Run the crunched statement in stbuf (protected). Carry set on error.
* Some DOSes (SuperDOS) end a statement by jumping back into BASIC's
* interpreter instead of RTS: so the statement is followed by
* ":EXEC&H740C", which brings BASIC back to rs_back.
runst               ldx       #stbuf
rs0                 tst       ,x+
                    bne       rs0
                    leax      -1,x
                    ldy       #rs_tail
rs2                 lda       ,y+
                    sta       ,x+
                    bne       rs2
                    ldx       #rs1
                    bra       protect
rs_back             lds       pr_sp
                    bra       pr_ok
rs_tail             fcb       ':,T_EXEC
                    fcc       "&H740C"
                    fcb       0
* Like $84DC, without the RVEC9 hook (SuperDOS does not come back
* from it): token handler from the table at [$0123], then RTS to us.
rs1                 ldx       #stbuf-1
                    stx       <CHARAD
                    jsr       <GETNCH     ; A = the token
                    asla
                    tfr       a,b
                    ldx       STMTAB
                    abx
                    jsr       <GETNCH
                    jmp       [,x]

* Build a statement in stbuf:  OPEN"m",#1,"fname"   (A = mode)
mkopen              ldx       #stbuf
                    ldb       #T_OPEN
                    stb       ,x+
                    ldb       #'"
                    stb       ,x+
                    sta       ,x+
                    ldd       #$222C      ; ",
                    std       ,x++
                    ldd       #$2331      ; #1
                    std       ,x++
                    ldd       #$2C22      ; ,"
                    std       ,x++
                    ldy       #fname
mo1                 lda       ,y+
                    beq       mo2
                    sta       ,x+
                    bra       mo1
mo2                 lda       #'"
                    sta       ,x+
                    clr       ,x
                    rts

* CLOSE#1 (errors ignored)
close1              ldx       #stbuf
                    ldd       #T_CLOSE*256+'#
                    std       ,x++
                    ldd       #$3100      ; 1, end
                    std       ,x
                    bra       runst

* Open fname for input (A='I') or output (A='O'). Carry set on error.
open1               bsr       mkopen
                    bra       runst

* F flag name: write a file
do_put              lda       #'f
                    jsr       getname
                    lbcs      st_err2
                    jsr       msg_name    ; on the screen in DragonDrop
                    lda       rxbuf
                    cmpa      #'O
                    beq       put_open
                    lda       #'I
                    bsr       open1
                    bcs       put_open    ; not there
                    bsr       close1
                    lda       #'f
                    ldb       #1          ; it exists
                    jsr       status
                    ldx       #msg_exists
                    jmp       msg
put_open            lda       #'O
                    bsr       open1
                    lbcs      st_err2
                    lda       #'f
                    clrb
                    jsr       status
                    ldx       #pw_loop
                    jsr       protect
                    bcc       put_end
* write error: tell the PC, close
                    tst       online
                    beq       put_cl
                    lda       #'d
                    ldb       #2
                    jsr       status
put_cl              bsr       close1
                    ldx       #msg_err
                    jmp       msg
put_end             lda       xres
                    beq       put_cl      ; PC lost
                    bsr       close1
                    lda       #'e
                    ldb       #0
                    bcc       put_e
                    ldb       #2
put_e               jsr       status
                    ldx       #msg_ok
                    jmp       msg

* Take D frames until E (or C). xres = 1 if the PC is still there.
pw_loop             clr       xres
pw_next             ldd       #T_WAIT
                    std       v_tmo
                    ldd       TIMER
                    std       v_rx
                    jsr       rxbyte
                    bcs       pw_ret
                    sta       rxtype
                    jsr       rxbyte
                    bcs       pw_ret
                    sta       fcount+1
                    jsr       rxbyte
                    bcs       pw_ret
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
                    bcs       pw_ret
                    leay      -1,y
                    bra       pw_skip
pw_data             cmpy      #0
                    beq       pw_ack
                    ldd       TIMER
                    std       v_rx
                    jsr       rxbyte
                    bcs       pw_ret
                    ldb       #1
                    stb       <DEVNUM
                    jsr       [CHROUT]
                    clr       <DEVNUM
                    leay      -1,y
                    bra       pw_data
pw_ack              lda       #'d
                    clrb
                    jsr       status
                    jsr       msg_dot
                    bra       pw_next
pw_end              inc       xres
pw_ret              rts

* U name: read a file
do_get              lda       #'u
                    jsr       getname
                    bcs       get_nf
                    lda       #'I
                    jsr       open1
                    bcc       get_ok
get_nf              lda       #'u
                    ldb       #1
                    jmp       status
get_ok              lda       #'u
                    ldx       #5
                    jsr       sendhdr
                    clra
                    jsr       txbyte
                    lda       #$FF
                    jsr       txbyte
                    jsr       txbyte
                    jsr       txbyte
                    jsr       txbyte
                    ldx       #gr_loop
                    jsr       protect
* An error ends the loop: past the end of the file (DragonDOS, HDB-DOS)
                    ldx       gr_ptr
                    bsr       gr_send
                    lda       #'Z
                    clrb
                    jsr       status
                    jmp       close1

* Read bytes into rxbuf, a D frame each 256, until CINFLG or an error
gr_loop             ldx       #rxbuf
gr_byte             stx       gr_ptr
                    clr       <CINFLG
                    lda       #1
                    sta       <DEVNUM
                    jsr       CONIN
                    clr       <DEVNUM
                    ldx       gr_ptr
                    tst       <CINFLG
                    bne       gr_eof
                    sta       ,x+
                    cmpx      #rxbuf+256
                    blo       gr_byte
                    stx       gr_ptr
                    bsr       gr_send
                    bra       gr_loop
gr_ret              rts
gr_eof              clr       <CINFLG     ; Disk BASIC: end of file
                    rts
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

st_err2             lda       #'f
                    ldb       #2
                    jmp       status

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
status              tst       online
                    beq       stt9
                    pshs      b
                    ldx       #1
                    jsr       sendhdr
                    puls      a
                    jmp       txbyte
stt9                rts

* BASIC error. Inside protect: back to protect's caller with carry set.
errhook             tst       pr_on
                    beq       olderr
                    stb       lasterr
                    clr       <DEVNUM
                    tst       isddos      ; DragonDOS keeps a flag of its own
                    beq       eh1
                    clr       <$F6
eh1                 lds       pr_sp
                    jmp       pr_err
olderr              jmp       $B64B       ; the previous hook (patched)

********************************************************************
* Screen messages, only in DragonDrop and DragonSend (xmode)
msg                 tst       xmode
                    beq       msg9
                    leax      -1,x
                    jmp       STROUT
msg9                rts
msg_name            tst       xmode
                    beq       msg9
                    ldx       #fname-1
                    jsr       STROUT
                    lda       #' '
                    jmp       [CHROUT]
msg_dot             tst       xmode
                    beq       msg9
                    lda       #'.
                    jmp       [CHROUT]
msg_exists          fcc       " EXISTS"
                    fcb       13,0
msg_err             fcc       " ERROR"
                    fcb       13,0
msg_ok              fcc       " OK"
                    fcb       13,0

********************************************************************
* DragonDrop: EXEC &H7406. Wait for files from the PC; BREAK ends.
dropmain            jsr       install
                    bcs       xm_ret
                    lda       #1
                    sta       xmode
                    ldx       #msg_drop
                    jsr       msg
dm1                 jsr       [POLCAT]
                    cmpa      #3
                    beq       xm_end
                    jsr       netpoll
                    bra       dm1
xm_end              clr       xmode
xm_ret              rts

* Read a line of up to 12 characters into rxbuf (ends with 0), with
* echo. Left arrow rubs out. Carry set on BREAK.
readname            ldx       #rxbuf
rn_get              pshs      x
                    jsr       CONIN       ; waits: our hook, so files go on
                    puls      x
                    cmpa      #3
                    beq       rn_brk
                    cmpa      #13
                    beq       rn_end
                    cmpa      #8
                    beq       rn_bs
                    cmpa      #' '
                    blo       rn_get
                    cmpx      #rxbuf+12
                    bhs       rn_get
                    sta       ,x+
                    pshs      x
                    jsr       [CHROUT]
                    puls      x
                    bra       rn_get
rn_bs               cmpx      #rxbuf
                    beq       rn_get
                    leax      -1,x
                    pshs      x
                    jsr       [CHROUT]
                    puls      x
                    bra       rn_get
rn_end              clr       ,x
                    lda       #13
                    jsr       [CHROUT]
                    andcc     #$FE
                    rts
rn_brk              lda       #13
                    jsr       [CHROUT]
                    orcc      #1
                    rts
msg_drop            fcc       "DRAGONDROP: WAITING FOR FILES,"
                    fcb       13
                    fcc       "(BREAK TO STOP)"
                    fcb       13,0

* DragonSend: EXEC &H7409. Ask for a file name, send it to the PC.
sendmain            jsr       install
                    lbcs       xm_ret
                    lda       #1
                    sta       xmode
sm_ask              ldx       #msg_file
                    jsr       msg
                    jsr       readname    ; into rxbuf, carry = BREAK
                    lbcs      xm_end
                    lda       #'U         ; frame U layout for getname
                    sta       rxtype
                    jsr       getname
                    lbcs       xm_end      ; empty line: stop
* wait for the line to the PC
sm_wait             tst       online
                    bne       sm_go
                    jsr       [POLCAT]
                    cmpa      #3
                    lbeq       xm_end
                    jsr       netpoll
                    bra       sm_wait
sm_go               jsr       msg_name
                    lda       #'I
                    jsr       open1
                    bcc       sm_open
                    ldx       #msg_nf
                    jsr       msg
                    bra       sm_ask
* W name: the PC answers w with a status byte
sm_open             ldx       #fname
                    ldb       #1
sm2                 tst       ,x+
                    beq       sm3
                    incb
                    bra       sm2
sm3                 clra
                    tfr       d,x
                    lda       #'W
                    jsr       sendhdr
                    ldx       #fname
sm4                 lda       ,x+
                    jsr       txbyte
                    tsta
                    bne       sm4
                    jsr       waitw
                    bcs       sm_fail
                    ldx       #gr_loop
                    jsr       protect
                    ldx       gr_ptr
                    jsr       gr_send
                    lda       #'Z
                    clrb
                    jsr       status
                    jsr       close1
                    jsr       waitw
                    bcs       sm_fail2
                    ldx       #msg_ok
                    jsr       msg
                    jmp       sm_ask
sm_fail             jsr       close1
sm_fail2            ldx       #msg_err
                    jsr       msg
                    jmp       sm_ask

* Wait for a w frame (other frames are handled). Carry set if it says
* no, or after T_WAIT.
waitw               ldd       TIMER
                    std       v_w
ww1                 tst       pb_full
                    bne       ww1f
                    lda       ACIAS
                    bita      #$08
                    beq       ww2
ww1f
                    jsr       rxframe
                    lda       rxtype
                    cmpa      #'w
                    bne       ww2
                    tst       rxbuf
                    beq       ww_ok
                    orcc      #1
                    rts
ww_ok               andcc     #$FE
                    rts
ww2                 tst       online
                    beq       ww_no
                    ldd       TIMER
                    subd      v_w
                    cmpd      #T_WAIT
                    blo       ww1
ww_no               orcc      #1
                    rts

msg_file            fcc       "FILE TO SEND? "
                    fcb       0
msg_nf              fcc       " NOT FOUND"
                    fcb       13,0

********************************************************************
* Variables
KQMAX               equ       256
online              fcb       0
dlpos               fcb       0
pr_on               fcb       0
pr_sp               fdb       0
xmode               fcb       0
xres                fcb       0
isddos              fcb       0
v_w                 fdb       0
fstate              fcb       0
v_tmo               fdb       T_FRAME
fcount              fdb       0
pb_full             fcb       0
pb_byte             fcb       0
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
fname               equ       rxbuf+RXMAX
stbuf               equ       fname+13
ramend              equ       stbuf+32

                    ifgt      ramend-$8000
                    error     "DragonR does not fit under $8000"
                    endc
                    ifne      rs_back-rs_back       ; (rs_back is at CODEORG+12 via p_tab)
                    endc
                    ifne      p_tab-CODEORG-6
                    error     "the EXEC addresses have moved"
                    endc

                    end       start
