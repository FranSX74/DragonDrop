* Level One Boot module for a contiguous OS9Boot on a 512-byte IDE drive.
* The RBF volume starts at PARTLBA and has two logical sectors per ATA sector.
                    use       defsfile
                    use       ide.d
                    mod       endmod,name,Systm+Objct,ReEnt,start,statics

                    org       0
bootlsn             rmb       3
bootsize            rmb       2
remaining           rmb       2
destination         rmb       2
statics             equ       *

name                fcs       /Boot/
                    fcb       1

start               orcc      #IntMasks
                    leas      -statics,s
                    tfr       s,u
                    ldy       #SDAddr
                    clrb
                    ldx       #0
                    ldd       #$0500
                    std       destination,u
                    clrb
                    bsr       read
                    bcs       done
                    ldx       destination,u
                    ldb       DD.BT,x
                    stb       bootlsn,u
                    ldd       DD.BT+1,x
                    std       bootlsn+1,u
                    ldd       DD.BSZ,x
                    beq       badboot
                    std       bootsize,u
                    addd      #255
                    bcs       badboot
                    clrb
                    std       remaining,u
                    pshs      u
                    os9       F$SRqMem
                    tfr       u,x
                    puls      u
                    bcs       done
                    stx       destination,u
                    pshs      x
next                ldb       bootlsn,u
                    ldx       bootlsn+1,u
                    bsr       read
                    bcs       release
                    inc       destination,u
                    ldd       bootlsn+1,u
                    addd      #1
                    std       bootlsn+1,u
                    bcc       advance
                    inc       bootlsn,u
advance             dec       remaining,u
                    bne       next
                    puls      x
                    ldd       bootsize,u
                    andcc     #$FE
done                leas      statics,s
                    rts

release             pshs      b
                    ldd       bootsize,u
                    ldu       1,s
                    os9       F$SRtMem
                    puls      b
                    leas      2,s
                    orcc      #1
                    bra       done
badboot             comb
                    ldb       #E$BTyp
                    bra       done

* B:X is a logical sector. Copy the requested half and drain the other.
read                pshs      b,x
                    ldx       #0
busy                ldb       Status,y
                    bpl       ready
                    leax      -1,x
                    bne       busy
                    bra       ioerr
ready               lda       #$E0
                    sta       DevHead,y
                    lsr       ,s
                    ror       1,s
                    ror       2,s
                    pshs      cc
                    ldd       2,s
                    addd      #PARTLBA&$FFFF
                    stb       SectNum,y
                    sta       CylLow,y
                    ldb       1,s
                    adcb      #PARTLBA/$10000
                    stb       CylHigh,y
                    ldb       #1
                    stb       SectCnt,y
                    ldb       #S$READ
                    stb       Command,y
                    ldx       #0
wait                ldb       Status,y
                    bmi       retry
                    bitb      #1
                    bne       errorpop
                    bitb      #DrqBit
                    bne       transfer
retry               leax      -1,x
                    bne       wait
errorpop            leas      1,s
ioerr               leas      3,s
                    comb
                    ldb       #E$Read
                    rts
transfer            puls      cc
                    bcc       even
                    bsr       skip
even                ldx       destination,u
                    pshs      cc
                    lda       #128
                    pshs      a
copy                lda       DataReg,y
                    ldb       Latch,y
                    std       ,x++
                    dec       ,s
                    bne       copy
                    leas      1,s
                    puls      cc
                    bcs       readok
                    bsr       skip
readok              leas      3,s
                    clrb
                    rts
skip                ldb       #128
drain               lda       DataReg,y
                    decb
                    bne       drain
                    rts

                    emod
endmod              equ       *
                    end
