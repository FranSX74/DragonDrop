********************************************************************
* DragonR - DragonDROP remote: a resident agent for Dragon BASIC.
*
*   CLEAR 200,&H77FF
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
CODEORG             equ       $7800
                    endc

* BASIC
DEVNUM              equ       $6F
CINFLG              equ       $70
MEMSIZ              equ       $27
CURPOS              equ       $88
TIMER               equ       $0112
RVEC4               equ       $016A       ; console input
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

RXMAX               equ       260         ; biggest payload taken

                    org       CODEORG

start               bra       install
                    fcc       "DRGR"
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

msg_clear           fcc       "?CLEAR 200,&H77FF FIRST"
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
                    bsr       txstr
                    ldx       #host
                    bsr       txstr
                    lda       #13
                    bsr       txbyte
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
                    bne       dl_fail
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
                    cmpd      #T_FRAME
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
rxframe             ldd       TIMER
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
                    beq       do_nofile
                    cmpa      #'U
                    beq       do_nofile
rf_drop             rts

do_ping             lda       #'P
                    ldx       #0
                    jmp       sendhdr

* Unsupported yet: status 2 (disk error)
do_nofile           ora       #$20        ; F -> f, U -> u
                    ldx       #1
                    jsr       sendhdr
                    lda       #2
                    jmp       txbyte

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
* Variables
KQMAX               equ       256
online              fcb       0
dlpos               fcb       0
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

                    end       start
