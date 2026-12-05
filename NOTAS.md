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

- (07:00) DragonR reescrito: ya no teclea líneas. Ejecuta OPEN/CLOSE él mismo (sentencia tokenizada en
  stbuf, CHARAD, JSR GETNCH, JSR $84DC) dentro de `protect`, que captura los errores de BASIC por el
  gancho RVEC17 ($0191; DragonDOS: además CLR <$F6) y vuelve con carry. OPEN=$9B, CLOSE=$9C.
- DragonDrop = EXEC &H7406 (espera archivos de la cola del PC, BREAK sale, muestra NOMBRE .... OK).
  DragonSend = EXEC &H7409 (pide nombre; trama W nombre → w, D..., Z → w; el servidor los guarda en
  la bandeja, por defecto ~/Downloads/Dragon). El mismo DRAGONR.BIN hace las tres cosas.
- Fin de archivo: DragonDOS da error (lo captura protect); Disk BASIC/HDB-DOS pone CINFLG=$FF y hay
  que limpiarlo, o BASIC tira la siguiente tecla.
- Tras CONNECT se tira solo CR/LF; otro byte se guarda (pb_byte) por si el PC ya mandó una trama.
- test/remote-test.sh dragondos|hdbdos y test/dropsend-test.sh: TODO BIEN.
- Trampa: pkill -f con un patrón de la propia orden mata el bash; usar pgrep -x y /proc/PID/cmdline.

- (08:40) Cargadores tokenizados en el disco: RUN"DRAGONR" (instala y NEW), RUN"DRAGDROP", RUN"DRAGSEND".
  Hacen CLEAR 200,&H73FF y cargan DRAGONR.BIN si no está ya en memoria.
- OPEN/CLOSE: ahora rs1 salta directo al manejador de la tabla ($0123) y la sentencia acaba en
  ":EXEC&H740C" (rs_back), que vuelve a protect. Gancho de error en RVEC16 ($018E). El gancho de
  teclado pone pr_on=0 por si un DOS no vuelve nunca.
- Familia DragonDOS "real" (DragonDOS 1.0/1.2, SuperDOS E6): NO admitida para archivos en v0.1.
  DragonDOS 1.0 da ?DN con OPEN"O",#1 incluso a mano; SuperDOS no da error pero no crea el archivo.
  Pantalla y teclas sí van. Archivos: DOSplus 4.9B (el cartucho "dragondos" de XRoar) y HDB-DOS.
- Todas las pruebas pasan tras estos cambios (dragondos, hdbdos, dropsend).

## Cómo probar
- test/remote-test.sh dragondos   |   test/remote-test.sh hdbdos   (PORT=18190 por defecto)
- tools/patchhost.py BIN host:puerto cambia la dirección del PC dentro de DRAGONR.
- test/dropsend-test.sh (DragonDOS). XUI=sdl SDL_VIDEODRIVER=offscreen para ir a velocidad real.
## Siguiente paso
- Disco HDB-DOS con DRAGONR (decb) y cargadores LOADM.
- F1 resto: install.sh. (Textos Dragon y README hechos; app de bandeja = DragonRemote, porque en Windows DragonDrop.exe chocaría con dragondrop.exe. El enlace github.com/FranSX74/DragonDROP del LEEME aún no existe.)
- F4: NitrOS-9 (dragondrop/dragonsend sobre /T1 con el driver t1_sc6551dragon; DragonR como proceso).
