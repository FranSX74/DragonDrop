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

- (04:30) F0: tools/mkhdbdos.sh (HDB-DOS $FF50 + disco .img). Eco binario: no hace falta prueba aparte;
  el vmodem en el puerto 8192 es binario limpio con &K0 y entrega un byte por tiempo de carácter.
- (04:30) F2a: dragon/dragonr.asm (lwasm, $7800, CLEAR 200,&H77FF) + dragon/build.sh. Probado en XRoar
  dragon64 + DragonDOS contra msxdrop 0.4 sin cambios (serve --port 8190 → remoto 8192):
  conecta (ATE0&C1&K0, ATDT 127.0.0.1:8192), remote screen y remote type funcionan (FOR/PRINT/RUN).

## Cómo probar
- Servidor: XDG_RUNTIME_DIR=<dir corto> ~/Work/msxdrop/pc/dist/msxdrop serve --port 8190 --bind 127.0.0.1 --no-ap --no-announce -v
- XRoar (MCP): dragon64, -cart dragondos -load-fd0 build/dragon.dsk; esperar 4 s; teclear con mode basic:
  CLEAR 200,&H77FF / LOAD"DRAGONR.BIN" / EXEC  (la 1.ª tecla tras arrancar se pierde: repetir)

## Diseño de archivos (F2b, siguiente)
DragonR inyecta líneas de BASIC en su cola de teclas y usa el DOS a través de BASIC, así vale igual
para DragonDOS, DOSPLUS y HDB-DOS:
- put: (sin -o) `OPEN"I",#1,"N":CLOSE#1:EXEC P_EXISTS` → si llega al EXEC existe (f=1); si da error
  (gancho RVEC17 $0191) no existe → `OPEN"O",#1,"N":EXEC P_WRITE:CLOSE#1:EXEC P_DONE`.
  P_WRITE responde f=0, recibe D y escribe cada byte con DEVNUM=1 y CHROUT (RVEC3), responde d; E vuelve.
- get: `OPEN"I",#1,"N":EXEC G_READ:CLOSE#1:EXEC G_DONE`; lee con DEVNUM=1 por $B50A hasta CINFLG≠0.
  El tamaño no se sabe antes: u con tamaño FFFFFFFF (el servidor propio lo aceptará).
- Guardar y reponer la pantalla (512 B) alrededor de la línea inyectada.
- Tabla de saltos tras "DRGR" en $7806.. para los EXEC.

## Siguiente paso
- F2b: archivos en DragonR según el diseño de arriba.
