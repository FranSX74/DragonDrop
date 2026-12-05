********************************************************************
* DragonDrop and DragonSend for NitrOS-9 / OS-9 on the Dragon 64
*
* Usage: dragondrop [host:port]
*        dragonsend [host:port] file [file...]
*
* Both open /T1, call the PC through the modem (ATDT host:port) and
* talk the DragonDROP frame protocol with the dragondrop service.
*
* dragondrop waits for files from the PC queue and writes them to the
* current data directory. The PC can also read files from it. Press
* BREAK or Q to stop.
*
* dragonsend sends the files to the PC inbox, then hangs up.
*
* Frames: type (1 byte), length (2 bytes, low byte first), data.
*
* Assemble with SEND=1 for dragonsend.

                    nam       DragonDrop
                    ttl       File transfer with the PC

                  IFP1
                    use       defsfile
                  ENDC

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

BUFSZ               equ       256       data frame size
T_WAIT              equ       20        seconds to wait for a frame
T_BEAT              equ       2         seconds between hello frames
T_LOST              equ       15        seconds of silence = call lost
T_DIAL              equ       30        seconds to wait for CONNECT
T_REDIAL            equ       10        seconds between calls

                    mod       eom,name,tylg,atrv,start,size

                    org       0
t1path              rmb       1         device path number
fpath               rmb       1         file path number
saved               rmb       1         bit 0 path 0, bit 2 device
online              rmb       1
kpath               rmb       1         path for the keyboard (0 or 1)
pbfull              rmb       1         one byte pushed back
pbbyte              rmb       1
rtype               rmb       1         frame type
rlen                rmb       2         frame length (as received)
rcnt                rmb       2         bytes kept in buf
need                rmb       2
tmo                 rmb       2         time (seconds) the wait started
tlim                rmb       2         seconds the wait can take
beat                rmb       2         time of the last hello
quiet               rmb       2         time of the last frame
tbuf                rmb       6
argp                rmb       2
hostp               rmb       2
key                 rmb       1
status              rmb       1
hdr                 rmb       3
opt0                rmb       32
opt1                rmb       32
optt                rmb       32
work                rmb       32
line                rmb       40
fname               rmb       32
buf                 rmb       BUFSZ+4
                    rmb       256       stack
size                equ       .

                  IFNE    SEND
name                fcs       /dragonsend/
                  ELSE
name                fcs       /dragondrop/
                  ENDC
                    fcb       edition

* The PC address when the command line does not give one
defhost             fcc       "127.0.0.1:8192"
                    fcb       C$CR

defdev              fcc       "/T1"
                    fcb       C$CR

atinit              fcb       C$CR
                    fcc       "ATE0&C0&K0"
                    fcb       C$CR
atinitl             equ       *-atinit
atdt                fcc       "ATDT"
atdtl               equ       *-atdt
plus3               fcc       "+++"
athcmd              fcc       "ATH"
                    fcb       C$CR
hello               fcc       "DRAGON OS-9"
hellol              equ       *-hello

m_dial              fcc       "Calling "
                    fcb       0
m_conn              fcc       "Connected"
                    fcb       C$CR,0
m_nocon             fcc       "No answer"
                    fcb       C$CR,0
m_lost              fcc       "Call lost"
                    fcb       C$CR,0
m_ok                fcc       " OK"
                    fcb       C$CR,0
m_err               fcc       " ERROR"
                    fcb       C$CR,0
m_exists            fcc       " EXISTS"
                    fcb       C$CR,0
m_nf                fcc       " NOT FOUND"
                    fcb       C$CR,0
m_get               fcc       " (to PC)"
                    fcb       0
m_sp                fcc       " "
                    fcb       0
                  IFNE    SEND
m_usage             fcc       "Usage: dragonsend [host:port] file..."
                    fcb       C$CR,0
                  ELSE
m_wait              fcc       "DragonDrop: waiting for files (BREAK to stop)"
                    fcb       C$CR,0
                  ENDC
scrtxt              fcc       "DRAGONDROP ON OS-9"
scrtxtl             equ       *-scrtxt

icpt                rti

********************************************************************
* Entry: X = parameters, U = data area
start               clra
                    leay      ,u
                    ldb       #hdr      ; clear the small variables
clrv                sta       ,y+
                    decb
                    bne       clrv
                    pshs      x
                    leax      icpt,pcr
                    os9       F$Icpt
                    puls      x
                    leay      defhost,pcr
                    sty       <hostp
* A first word with ':' is the PC address
                    lbsr      skipsp
                    leay      ,x
hs1                 lda       ,y+
                    cmpa      #':
                    beq       hs2
                    cmpa      #C$SPAC
                    bhi       hs1
                    bra       hs3
hs2                 stx       <hostp
hs4                 lda       ,x+       ; past the address
                    cmpa      #C$SPAC
                    bhi       hs4
                    leax      -1,x
                    lbsr      skipsp
hs3                 stx       <argp
                  IFNE    SEND
                    lda       ,x
                    cmpa      #C$CR
                    bne       hs5
                    leax      m_usage,pcr
                    lbsr      puts
                    clrb
                    os9       F$Exit
hs5
                  ENDC
                    leax      defdev,pcr
                    lda       #UPDAT.
                    os9       I$Open
                    bcc       opened
                    os9       F$Exit
opened              sta       <t1path
                  IFEQ    SEND
                    clra
                    leax      opt0,u
                    lbsr      rawopt
                    bcs       raw1
                    lda       #%001
                    ora       <saved
                    sta       <saved
raw1
* From a procedure file path 0 is not the keyboard: then use path 1
                    clra
                    leax      work,u
                    ldb       #SS.Opt
                    os9       I$GetStt
                    lda       work,u
                    cmpa      #DT.SCF
                    beq       raw1a
                    inc       <kpath
raw1a
                  ENDC
                    lda       #1        ; no page pause on the output
                    leax      opt1,u
                    lbsr      rawopt
                    bcs       raw2
                    lda       #%010
                    ora       <saved
                    sta       <saved
raw2
                    lda       <t1path
                    leax      optt,u
                    lbsr      rawopt
                    lbcs      exit
                    lda       #%100
                    ora       <saved
                    sta       <saved

                  IFNE    SEND
********************************************************************
* DragonSend: call, send each file, hang up
                    lbsr      dial
                    bcc       sn1
                    ldb       #E$NotRdy
                    lbra      exit
sn1                 ldx       <argp
                    lbsr      skipsp
                    cmpa      #C$CR
                    beq       sn9
                    lbsr      sendfile
                    stx       <argp
                    bcc       sn1
                    ldb       <status
                    lbra      exit      ; stop at the first error
sn9                 lbsr      hangup
                    clrb
                    lbra      exit

                  ELSE
********************************************************************
* DragonDrop: wait for frames, call again when the call is lost
                    leax      m_wait,pcr
                    lbsr      puts
mainlp              tst       <online
                    bne       ml1
                    lbsr      dial
                    bcc       ml1
                    ldd       #T_REDIAL ; wait, but look at the keyboard
                    lbsr      settmo
ml0                 lbsr      chkkey
                    lbcs      quit
                    ldx       #1
                    os9       F$Sleep
                    lbsr      expired
                    bcc       ml0
                    bra       mainlp
ml1                 lbsr      ready
                    bcs       ml2
                    lbsr      rxframe
                    bcs       ml3
                    lbsr      doframe
                    lbsr      secs      ; a transfer can take long
                    std       <quiet
                    std       <beat
                    lbra      mainlp
ml2                 lbsr      chkkey
                    lbcs      quit
                    ldx       #1
                    os9       F$Sleep
                    leax      quiet,u
                    lbsr      since
                    cmpd      #T_LOST
                    bhs       ml3
                    leax      beat,u
                    lbsr      since
                    cmpd      #T_BEAT
                    lblo      mainlp
                    lbsr      sendhello
                    bra       mainlp
ml3                 leax      m_lost,pcr
                    lbsr      puts
                    lbsr      hangup
                    bra       mainlp

* Carry set if the user wants to stop (BREAK, Q or ESC)
chkkey              lda       <kpath
                    ldb       #SS.Ready
                    os9       I$GetStt
                    bcs       ck9
                    lda       <kpath
                    leax      key,u
                    ldy       #1
                    os9       I$Read
                    bcs       ck9
                    lda       <key
                    cmpa      #$05
                    beq       ck1
                    cmpa      #C$INTR
                    beq       ck1
                    cmpa      #$1B
                    beq       ck1
                    anda      #$DF
                    cmpa      #'Q
                    beq       ck1
ck9                 clra
                    rts
ck1                 coma
                    rts

quit                lbsr      hangup
                    clrb
                    lbra      exit

********************************************************************
* Act on the frame in rtype/buf
doframe
                    lda       <rtype
                    cmpa      #'P
                    bne       df1
                    ldy       #0
                    lbra      sendfr
df1                 cmpa      #'K       ; keys: not here, but give credit
                    bne       df2
                    lda       #'k
                    ldy       #0
                    lbra      sendfr
df2                 cmpa      #'S
                    beq       doscreen
                    cmpa      #'F
                    lbeq      doput
                    cmpa      #'U
                    lbeq      doget
                    rts

* Screen: one line of text, so the web page shows something
doscreen            leax      buf,u
                    ldd       #$0020    ; mode 0, 32 wide
                    std       ,x++
                    ldd       #$1000    ; 16 rows, cursor x 0
                    std       ,x++
                    ldd       #$0120    ; cursor y 1, stride 32
                    std       ,x++
                    ldb       #64
                    lda       #C$SPAC
ds1                 sta       ,x+       ; two rows of spaces
                    decb
                    bne       ds1
                    leax      buf+6,u
                    leay      scrtxt,pcr
                    ldb       #scrtxtl
ds2                 lda       ,y+
                    sta       ,x+
                    decb
                    bne       ds2
                    lda       #'S
                    ldy       #6+512
                    lbsr      sendhdr
                    leax      buf,u
                    ldy       #6+32
                    lbsr      wrt1
                    lda       #15       ; 15 empty rows
ds3                 pshs      a
                    leax      buf+6+32,u
                    ldy       #32
                    lbsr      wrt1
                    puls      a
                    deca
                    bne       ds3
                    rts

********************************************************************
* F flag name: write a file
doput               leax      buf+1,u
                    lbsr      getname
                    lbcs      pt_err
                    lbsr      putfn
                    lda       buf,u
                    cmpa      #'O
                    beq       pt_new
                    leax      fname,u
                    lda       #READ.
                    os9       I$Open
                    bcs       pt_new
                    os9       I$Close
                    lda       #'f
                    ldb       #1
                    leax      m_exists,pcr
                    lbra      msgst
pt_new              leax      fname,u
                    os9       I$Delete  ; overwrite: an error is fine
                    leax      fname,u
                    lda       #WRITE.
                    ldb       #READ.+WRITE.+PREAD.
                    os9       I$Create
                    lbcs       pt_err
                    sta       <fpath
                    lda       #'f
                    clrb
                    lbsr      sendst
pt_next             lbsr      rxwait
                    bcs       pt_lost
                    lda       <rtype
                    cmpa      #'D
                    beq       pt_data
                    cmpa      #'E
                    beq       pt_end
                    cmpa      #'C
                    beq       pt_end
                    bra       pt_next
pt_data             ldy       <rcnt
                    beq       pt_ack
                    lda       <fpath
                    leax      buf,u
                    os9       I$Write
                    bcs       pt_werr
pt_ack              lda       #'.       ; print first: a scroll of the
                    lbsr      putc      ; screen is slow, and the PC sends
                    lda       #'d       ; the next frame after the answer
                    clrb
                    lbsr      sendst
                    bra       pt_next
pt_werr             lda       <fpath
                    os9       I$Close
                    lda       #'d
                    ldb       #2
                    leax      m_err,pcr
                    lbra      msgst
pt_end              clr       <status
                    lda       <fpath
                    os9       I$Close
                    bcc       pt_e
                    ldb       #2
                    stb       <status
pt_e                leax      m_ok,pcr
                    tst       <status
                    beq       pt_e2
                    leax      m_err,pcr
pt_e2               lda       #'e
                    ldb       <status
                    lbra      msgst
pt_lost
                  IFNE    DEBUG
                    lda       #'L
                    lbsr      putc
                    lda       <need+1
                    adda      #'0
                    lbsr      putc
                  ENDC
                    lda       <fpath
                    os9       I$Close
                    leax      m_err,pcr
                    lbsr      puts
                    lbra      hangup
                    leax      m_err,pcr
                    lbra      puts
pt_err              lda       #'f
                    ldb       #2
                    leax      m_err,pcr
                    lbra      msgst

********************************************************************
* U name: read a file
doget               leax      buf,u
                    lbsr      getname
                    bcs       gt_nf
                    leax      fname,u
                    lda       #READ.
                    os9       I$Open
                    bcc       gt_ok
gt_nf               lda       #'u
                    ldb       #1
                    lbra      sendst
gt_ok               sta       <fpath
                    lbsr      putfn
                    leax      m_get,pcr
                    lbsr      puts0
                    lda       <fpath
                    ldb       #SS.Size
                    pshs      u
                    os9       I$GetStt  ; X:U = size
                    bcs       gt_us
                    tfr       u,d
                    puls      u
                    bra       gt_sz
gt_us               puls      u
                    ldx       #$FFFF    ; unknown size
                    ldd       #$FFFF
gt_sz               exg       a,b       ; low word, low byte first
                    std       buf+1,u
                    tfr       x,d
                    exg       a,b
                    std       buf+3,u
                    clr       buf,u
                    lda       #'u
                    leax      buf,u
                    ldy       #5
                    lbsr      sendfr
gt_loop             lda       <fpath
                    leax      buf,u
                    ldy       #BUFSZ
                    os9       I$Read
                    bcs       gt_eof
                    lda       #'D
                    leax      buf,u
                    lbsr      sendfr
                    lda       #'.
                    lbsr      putc
                    bra       gt_loop
gt_eof              clra
                    cmpb      #E$EOF
                    beq       gt_z
                    lda       #2
gt_z                pshs      a
                    lda       <fpath
                    os9       I$Close
                    puls      b
                    leax      m_ok,pcr
                    tstb
                    beq       gt_p
                    leax      m_err,pcr
gt_p                lda       #'Z
                    lbra      msgst
                  ENDC

                  IFNE    SEND
********************************************************************
* Send the file named at X. X moves past the name.
* Carry set on an error (status = error code).
sendfile            stx       <need
                    lda       #READ.
                    os9       I$Open    ; X moves past the name
                    bcc       sf1
                    stb       <status
                    pshs      x
                    ldx       <need
                    lbsr      putname
                    leax      m_nf,pcr
                    lbsr      puts
                    puls      x
                    coma
                    rts
sf1                 sta       <fpath
                    pshs      x
* The name without its directories, to fname, ended with 0
                    ldx       <need
                    leay      ,x
sf2                 lda       ,x+
                    cmpa      #'/
                    bne       sf3
                    leay      ,x
sf3                 cmpa      #C$SPAC
                    bhi       sf2
                    leax      fname,u
                    ldb       #29
sf4                 lda       ,y+
                    cmpa      #C$SPAC
                    bls       sf5
                    sta       ,x+
                    decb
                    bne       sf4
sf5                 clr       ,x
                    pshs      x
                    leax      fname,u
                    lbsr      puts0
                    puls      d
                    leax      fname,u
                    pshs      x
                    subd      ,s++
                    tfr       d,y
                    lda       #'W
                    leax      fname,u
                    lbsr      sendfr
                    lbsr      waitw
                    bcs       sf_err
sf6                 lda       <fpath
                    leax      buf,u
                    ldy       #BUFSZ
                    os9       I$Read
                    bcs       sf7
                    lda       #'D
                    leax      buf,u
                    lbsr      sendfr
                    lda       #'.
                    lbsr      putc
                    bra       sf6
sf7                 cmpb      #E$EOF
                    bne       sf_err
                    lda       #'Z
                    clrb
                    lbsr      sendst
                    lbsr      waitw
                    bcs       sf_err
                    lda       <fpath
                    os9       I$Close
                    leax      m_ok,pcr
                    lbsr      puts
                    clra
                    puls      x,pc
sf_err              stb       <status
                    lda       <fpath
                    os9       I$Close
                    leax      m_err,pcr
                    lbsr      puts
                    coma
                    puls      x,pc

* Wait for a w frame. Carry set if it is missing or not 0.
waitw               lbsr      rxwait
                    bcs       ww_no
                    lda       <rtype
                    cmpa      #'w
                    bne       waitw
                    tst       buf,u
                    bne       ww_no
                    clra
                    rts
ww_no               ldb       #E$Write
                    coma
                    rts

* Print the name at X (up to a space or CR)
putname             lda       ,x+
                    cmpa      #C$SPAC
                    bls       pn9
                    pshs      x
                    lbsr       putc
                    puls      x
                    bra       putname
pn9                 rts
                  ENDC

********************************************************************
* Name at X (ended with 0) to fname (ended with CR). Carry if bad.
getname             leay      fname,u
                    ldb       #29
gn1                 lda       ,x+
                    beq       gn9
                    cmpa      #'/
                    beq       gn_bad
                    cmpa      #C$SPAC
                    bls       gn_bad
                    sta       ,y+
                    decb
                    bne       gn1
                    tst       ,x
                    bne       gn_bad
gn9                 leax      fname,u
                    pshs      x
                    cmpy      ,s++
                    beq       gn_bad
                    lda       #C$CR
                    sta       ,y
                    clra
                    rts
gn_bad              coma
                    rts

********************************************************************
* Call the PC. Carry set if there is no CONNECT.
dial                leax      m_dial,pcr
                    lbsr       puts0
                    ldx       <hostp
                    lbsr      putline
                    lbsr      hangup0
                    leax      atinit,pcr
                    ldy       #atinitl
                    lbsr      wrt1
                    ldx       #25
                    os9       F$Sleep
                    lbsr      drain
                    leax      atdt,pcr
                    ldy       #atdtl
                    lbsr      wrt1
                    ldx       <hostp
                    tfr       x,y
dl0                 lda       ,y+
                    cmpa      #C$SPAC
                    bhi       dl0
                    tfr       y,d
                    pshs      x
                    subd      ,s++
                    subd      #1
                    tfr       d,y
                    lbsr      wrt1
                    leax      athcmd+3,pcr ; CR
                    ldy       #1
                    lbsr      wrt1
* Read lines until one starts with CONN, or time runs out
                    ldd       #T_DIAL
                    lbsr      settmo
dl1                 clr       <need     ; line length
dl2                 lbsr      getb
                    bcs       dl_no
                    cmpa      #C$LF
                    beq       dl2
                    cmpa      #C$CR
                    beq       dl3
                    ldb       <need
                    cmpb      #39
                    bhs       dl2
                    leax      line,u
                    sta       b,x
                    inc       <need
                    bra       dl2
dl3                 lda       <need
                    cmpa      #4
                    blo       dl1
                    ldd       line,u
                    cmpd      #'C*256+'O
                    bne       dl4
                    ldd       line+2,u
                    cmpd      #'N*256+'N
                    beq       dl_yes
dl4                 ldd       line,u
                    cmpd      #'N*256+'O ; NO CARRIER, NO ANSWER...
                    beq       dl_no
                    cmpd      #'E*256+'R ; ERROR
                    beq       dl_no
                    cmpd      #'B*256+'U ; BUSY
                    beq       dl_no
                    bra       dl1
dl_no               leax      m_nocon,pcr
                    lbsr      puts
                    coma
                    rts
* After CONNECT drop the LF, keep any other byte
dl_yes              ldx       #5
                    os9       F$Sleep
                    lbsr      ready
                    bcs       dl5
                    lbsr      rd1
                    bcs       dl5
                    cmpa      #C$LF
                    beq       dl5
                    sta       <pbbyte
                    inc       <pbfull
dl5                 inc       <online
                    leax      m_conn,pcr
                    lbsr      puts
                    lbsr      secs
                    std       <quiet
sendhello           lbsr      secs
                    std       <beat
                    lda       #'H
                    leax      hello,pcr
                    ldy       #hellol
                    lbsr      sendfr
                    clra
                    rts

* Print the text at X (ended with 0) on path 1
puts0               pshs      x
                    ldy       #0
pz1                 tst       ,x+
                    beq       pz2
                    leay      1,y
                    bra       pz1
pz2                 puls      x
                    cmpy      #0
                    beq       pz3
                    lda       #1
                    os9       I$WritLn
pz3                 rts
puts                bra       puts0

* Print fname (ended with CR) without the CR
putfn               leax      fname,u
                    ldy       #0
pf1                 lda       ,x+
                    cmpa      #C$CR
                    beq       pf2
                    leay      1,y
                    bra       pf1
pf2                 leax      fname,u
                    lda       #1
                    os9       I$Write
                    rts

* Print A on path 1
putc                pshs      a,x,y
                    leax      ,s
                    ldy       #1
                    lda       #1
                    os9       I$Write
                    puls      a,x,y,pc

* Print the word at X and a CR
putline             tfr       x,y
pl1                 lda       ,y+
                    cmpa      #C$SPAC
                    bhi       pl1
                    tfr       y,d
                    pshs      x
                    subd      ,s++
                    tfr       d,y
                    leay      -1,y
                    lda       #1
                    os9       I$Write
                    leax      athcmd+3,pcr ; CR, with the line feed
                    ldy       #1
                    lda       #1
                    os9       I$WritLn
                    rts

* Hang up: +++ then ATH. hangup0 only if online.
hangup              tst       <online
                    beq       hu9
hangup0             tst       <online
                    beq       hu9
                    clr       <online
                    ldx       #60
                    os9       F$Sleep
                    leax      plus3,pcr
                    ldy       #3
                    bsr       wrt1
                    ldx       #60
                    os9       F$Sleep
                    leax      athcmd,pcr
                    ldy       #4
                    bsr       wrt1
                    ldx       #25
                    os9       F$Sleep
                    bra       drain
hu9                 rts

* Read and drop what the device has
drain               bsr       ready
                    bcs       dr9
                    lbsr      rd1
                    bra       drain
dr9                 clra
                    rts

* Write Y bytes at X to the device
wrt1                lda       <t1path
                    os9       I$Write
                    rts

* Carry clear if the device has a byte
ready               tst       <pbfull
                    bne       rdy1
                    lda       <t1path
                    ldb       #SS.Ready
                    os9       I$GetStt
                    rts
rdy1                clra
                    rts

* Read one byte to A (there must be one)
rd1                 tst       <pbfull
                    beq       rd1a
                    clr       <pbfull
                    lda       <pbbyte
                    clrb
                    rts
rd1a                leax      key,u
                    ldy       #1
                    lda       <t1path
                    os9       I$Read
                    lda       <key
                    rts

* Get one byte to A, until the wait is over. Carry set on time out.
getb                bsr       ready
                    bcc       rd1
                    lbsr      expired
                    bcs       gb_to
                    ldx       #1
                    os9       F$Sleep
                    bra       getb
gb_to               coma
                    rts

* Read Y bytes to X, until the wait is over.
* Carry set on time out.
rdn                 sty       <need
rn1                 ldd       <need
                    beq       rn9
                    tst       <pbfull
                    beq       rn2
                    pshs      x
                    bsr       rd1
                    puls      x
                    sta       ,x+
                    ldd       <need
                    subd      #1
                    std       <need
                    bra       rn1
rn2                 pshs      x
                    lda       <t1path
                    ldb       #SS.Ready
                    os9       I$GetStt
                    puls      x
                    bcc       rn3
                    pshs      x
                    lbsr      expired
                    bcs       rn_to
                    ldx       #1
                    os9       F$Sleep
                    puls      x
                    bra       rn1
rn_to               puls      x
                  IFNE    DEBUG
                    lda       #'T
                    lbsr      putc
                  ENDC
                    coma
                    rts
rn3                 clra              ; B = bytes ready
                    tstb
                    bne       rn3a
                    incb
rn3a                    cmpd      <need
                    bls       rn4
                    ldd       <need
rn4                 tfr       d,y
                    lda       <t1path
                    os9       I$Read  ; X stays at the start
                    bcs       rn_er
                    tfr       y,d     ; bytes read: can be fewer
                    leax      d,x
                    pshs      d
                    ldd       <need
                    subd      ,s++
                    std       <need
                    bra       rn1
rn9                 clra
                    rts
rn_er
                  IFNE    DEBUG
                    pshs      b
                    lda       #'R
                    lbsr      putc
                    puls      a
                    lbsr      phex
                  ENDC
                    coma
                    rts
                  IFNE    DEBUG
phex                pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    bsr       phx1
                    puls      a
                    anda      #$0F
phx1                adda      #'0
                    cmpa      #'9
                    bls       phx2
                    adda      #7
phx2                lbra      putc
                  ENDC

* Wait for a frame (T_WAIT seconds), then read it
rxwait              ldd       #T_WAIT
                    lbsr      settmo
                    bra       rxf1
* Read a frame: type to rtype, data to buf (BUFSZ at most kept),
* length kept in rcnt. Carry set if it does not come in time.
rxframe             ldd       #T_WAIT
                    lbsr      settmo
rxf1                leax      rtype,u
                    ldy       #3
                    lbsr       rdn
                    bcs       rxf9
                    lbsr      secs
                    std       <quiet
                    lda       <rlen+1   ; to the 6809 order
                    ldb       <rlen
                    std       <rlen
                    cmpd      #BUFSZ
                    bls       rxf2
                    ldd       #BUFSZ
rxf2                std       <rcnt
                    tfr       d,y
                    leax      buf,u
                    lbsr       rdn
                    bcs       rxf9
                    ldd       <rlen     ; drop what does not fit
                    subd      <rcnt
rxf3                beq       rxf8
                    pshs      d
                    leax      work,u
                    ldy       #1
                    lbsr       rdn
                    puls      d
                    bcs       rxf9
                    subd      #1
                    bra       rxf3
rxf8                clra
rxf9                rts

* Send a frame: type A, Y bytes at X
sendfr              pshs      x,y
                    bsr       sendhdr
                    puls      x,y
                    cmpy      #0
                    beq       sf9
                    lbra      wrt1
sf9                 rts
* Send a frame header: type A, length Y
sendhdr             sta       <hdr
                    tfr       y,d
                    stb       <hdr+1
                    sta       <hdr+2
                    leax      hdr,u
                    ldy       #3
                    lbra      wrt1

* Print the text at X, then send status frame A, B. Print first:
* the PC can send at once, and a scroll of the screen loses bytes.
msgst               pshs      d
                    lbsr      puts
                    puls      d
* Send a one-byte status frame: type A, status B
sendst              stb       <status
                    leax      status,u
                    ldy       #1
                    bra       sendfr

* D = minutes * 60 + seconds of the clock
secs                pshs      x
                    leax      tbuf,u
                    os9       F$Time
                    lda       4,x
                    ldb       #60
                    mul
                    addb      5,x
                    adca      #0
                    puls      x,pc

* D = seconds since the time at X
since               bsr       secs
                    subd      ,x
                    bpl       sc9
                    addd      #3600
sc9                 rts

* Start a wait of D seconds
settmo              std       <tlim
                    bsr       secs
                    std       <tmo
                    rts

* Carry set if the wait is over (X changes)
expired             leax      tmo,u
                    bsr       since
                    cmpd      <tlim
                    blo       ex_no
                    coma
                    rts
ex_no               clra
                    rts

* Skip spaces at X; return A = first other character
skipsp              lda       ,x+
                    cmpa      #C$SPAC
                    beq       skipsp
                    leax      -1,x
                    rts

* Restore the options, close the device and exit with error B
exit                pshs      b
                    lda       <saved
                    bita      #%100
                    beq       ex1
                    lda       <t1path
                    leax      optt,u
                    ldb       #SS.Opt
                    os9       I$SetStt
ex1                 lda       <saved
                    bita      #%010
                    beq       ex2
                    lda       #1
                    leax      opt1,u
                    ldb       #SS.Opt
                    os9       I$SetStt
ex2                 lda       <saved
                    bita      #%001
                    beq       ex3
                    clra
                    leax      opt0,u
                    ldb       #SS.Opt
                    os9       I$SetStt
ex3                 lda       <t1path
                    os9       I$Close
                    puls      b
                    os9       F$Exit

* Save the options of path A at X, then set raw mode: no echo, line
* feed, pause, upper case, signal keys, EOF or XON/XOFF.
rawopt              pshs      a,x
                    ldb       #SS.Opt
                    os9       I$GetStt
                    bcs       rawx
                    lda       ,x        ; only for SCF paths
                    cmpa      #DT.SCF
                    bne       rawok
                    leay      work,u
                    ldb       #32
rawcp               lda       ,x+
                    sta       ,y+
                    decb
                    bne       rawcp
                    leay      work,u
                    clr       PD.EKO-PD.OPT,y
                    clr       PD.PAU-PD.OPT,y
                    clr       PD.EOF-PD.OPT,y
                    clr       PD.PSC-PD.OPT,y
                    clr       PD.INT-PD.OPT,y
                    clr       PD.QUT-PD.OPT,y
                    lda       ,s
                    cmpa      #2
                    blo       rawset    ; the console keeps XON/XOFF, LF
                    clr       PD.UPC-PD.OPT,y
                    clr       PD.ALF-PD.OPT,y
                    clr       PD.XON-PD.OPT,y
                    clr       PD.XOFF-PD.OPT,y
rawset              leax      work,u
                    ldb       #SS.Opt
                    os9       I$SetStt
                    bra       rawx
rawok               clrb
rawx                puls      a,x,pc

                    emod
eom                 equ       *
                    end
