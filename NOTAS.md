# NOTAS de trabajo (DragonDROP)

Estado y siguiente paso. Se actualiza tras cada paso.

## Plan
- F0 Base de pruebas: ROM HDB-DOS IDE ($FF50), disco .img, eco binario por el módem.
- F1 Servidor: copia del servicio Go de MSXRemote adaptada (saludo, VDG 32x16, teclas, 8.3, trozos con acuse).
- F2 DragonR: residente bajo CLEAR; gancho de entrada de consola; pantalla $0400; tecleo; .BIN a memoria.
- F3 DragonDrop / DragonSend en BASIC: DragonDOS/DOSPLUS y HDB-DOS (RS-DOS).
- F4 NitrOS-9 / OS-9: dragondrop, dragonsend y, si se puede, DragonR sobre /T1.

## Hecho
- (2026-12-05 04:25) Repo creado.

## Siguiente paso
- F0: tools/mkhdbdos.sh y test/modem-echo.
