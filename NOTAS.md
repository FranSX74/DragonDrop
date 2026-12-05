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

- (06:15) F1 mínimo: pc/ = copia del servicio Go de MSXRemote renombrada a dragondrop (puerto 8190,
  remoto 8192, trozos de 256 B, get acepta tamaño FFFFFFFF). Textos aún dicen "MSX": pendiente.
- (06:15) F2b: DragonR 0.1 con put/get (CODEORG $7400, CLEAR 200,&H73FF). test/remote-test.sh pasa
  entero con DragonDOS (disquete; put ~270 B/s, get ~570 B/s) y con HDB-DOS en disco duro
  (put ~1,6 KB/s, get ~2,7 KB/s). DragonDOS da error al leer tras el final: el gancho de error lo
  toma como fin de archivo. Tras CONNECT hay que tirar el LF o se descuadra la primera trama.
- Ojo: XRoar escribe su disco al cerrarse: probar siempre con una copia (el script ya lo hace).
- Ojo: `-load` necesita extensión .bin para cargar un binario DECB.

## Cómo probar
- test/remote-test.sh dragondos   |   test/remote-test.sh hdbdos   (PORT=18190 por defecto)
- tools/patchhost.py BIN host:puerto cambia la dirección del PC dentro de DRAGONR.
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
- F3: DRAGDROP.BAS y DRAGSEND.BAS: programas BASIC que usan DragonR como biblioteca (nuevas entradas
  EXEC): esperar archivo del PC (nombre en memoria para PEEK), recibir en #1, enviar #1 al PC (trama W
  nueva en el servidor → bandeja de entrada).
- F1 resto: textos "MSX" → "Dragon", web/bandeja, install.sh, README.
