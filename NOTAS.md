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

- (08:10) F4 NitrOS-9: os9/ddrop.asm da dos módulos (os9/build.sh, SEND=0/1): `dragondrop [host:puerto]`
  y `dragonsend [host:puerto] archivo...`. /T1 a 9600 (por defecto del descriptor), ATE0&C0&K0.
  test/os9-test.sh (disco de la receta d64/floppy, startup con dragonsend + dragondrop): TODO BIEN,
  put ~400 B/s, get ~1 KB/s. Opciones: SIZES, DIALPORT (proxy), GDBPORT, HOLD=archivo, DEBUG=1.
- Trampas OS-9: I$Read puede devolver menos bytes de los pedidos (usar Y). F$Sleep 1 no es un tic:
  plazos en segundos con F$Time. La ruta 1 tiene pausa de página propia: quitar PD.PAU en 0 y 1.
  Escribir en la consola CoHR mientras llegan datos pierde bytes ($F4): imprimir siempre antes de
  mandar la respuesta que deja hablar al PC. XRoar reescribe el .dsk al cerrarse: parar antes de copiar.

- (08:30) dragonr para NitrOS-9 (REMOTE=1 del mismo fuente): shell con dos tuberías; PIPEMAN no tiene
  SS.Ready, así que un segundo proceso (dragonr "*hhhh") lee la tubería y llena un anillo en los datos
  del padre (solo Level 1). Pantalla virtual 32x16; línea editada en el Dragon y mandada con CR.
  Tramas con tipo o longitud imposibles: vaciar la entrada y seguir (el disquete bloquea IRQ y el
  6551 pierde bytes). Variables con `<` deben quedar bajo $100: lwasm no avisa si se pasan.
  test/os9r-test.sh: TODO BIEN tres veces.

- (08:45) OS-9 L1 v1.2 de Dragon Data (NAS Recursos/software/dragon_os9/os9l1v12.zip, .vdk; os9 copy
  funciona sobre .vdk): dragondrop, dragonsend y dragonr funcionan. Hace falta `setime ...` (sin él el
  reloj no corre y F$Sleep no vuelve) y `load /d0/cmds/acia51` (si no, I$Open /T1 da 221).
  test/os9-test.sh con OS9DSK=...vdk (TODO BIEN; put ~90 B/s, get ~1 KB/s) y OS9PRE='setime 86/01/01 00:00:00\rload /d0/cmds/acia51\r'.

- (08:57) HDB-DOS: dragon/build.sh hace build/hdbdos.dsk (decb: DRAGONR.BIN + cargadores ASCII de
  dragon/hdb/) y build/hdbdos.img (32 MB; HDB-DOS guarda cada sector de 256 B en la primera mitad de
  un sector IDE de 512). Probado en XRoar: DIR, RUN"DRAGONR", put/get de 3000 bytes.

- (2026-12-05) Icono: el dragón de Dragon Data (plugin/dragondrop/dragon.png, máscara blanca).
  pc/icons/make.sh: bandeja blanca (espera), roja (Dragon conectado), roja con punto (envío), gris (apagado).
  Plugin de Omarchy en plugin/dragondrop (copia del de MSXDrop): gris apagado, blanco encendido.
  Puertos nuevos para no chocar con MSXDrop (8090-8092): el Dragon llama al 6809, web en 6807,
  anuncio UDP en 6808. Pruebas en 16807/16809.

- (2026-12-05) Imagen común de 64 MB (tools/mkcommon.sh → build/dragon-common.img y
  build/hdbdos-ff50-o65536.rom): NitrOS-9 en los sectores IDE 0-65535 (32 MB, receta
  recipes/d64/ide de ~/Work/nitros9, rama d64-ide) y 104 unidades HDB-DOS desde el 65536
  (ROM con HDBHI/HDBLO = 65536). Unidad 0 = hdbdos.dsk con el núcleo de NitrOS-9 en la pista
  34 (gránulos 66 y 67 marcados en la FAT). En HDB-DOS, DOS arranca NitrOS-9 (/DD en el IDE).
  DTerm51 en HDB-DOS (RUN"DTERM", quita DragonR antes) y dterm en NitrOS-9.
  Arreglo en XRoar_Ferpect (af2d9e22): IDENTIFY dejaba DRDY a 0 y llide se colgaba; además
  llide con IDENTDRQ (espera DRQ), así la imagen arranca también en XRoar sin el arreglo.
  Pruebas: remote-test.sh common; OS9DSK=build/dragon-common.img os9-test.sh y os9r-test.sh.
  En disco duro, OS-9 es mucho más rápido: put de 5000 B en 6,7 s (disquete: 60 s).

- (2026-12-05) HDB-DOS no admite unidades mayores de 630 sectores (FAT RS-DOS de 68 gránulos;
  rbsuper/HDB-DOS multiplican por $276). Por eso la imagen común lleva ahora solo 2 unidades
  HDB-DOS al final y NitrOS-9 el resto (mkcommon.sh [MB [UNIDADES]], por defecto 64 y 2;
  partición de 259624 sectores, ROM build/hdbdos-common.rom).
- (2026-12-05) Disquete OS-9 v1.2: tools/mkos9v12.sh BASE.vdk → build/os9v12-dragondrop.vdk con
  dragondrop, dragonsend, dragonr y dterm (os9/build.sh hace build/dterm-dd51 desde nitros9
  level1/cmds/dterm.asm con DD51=1). startup: printerr, setime </term, load acia51,
  xmode /t1 baud=6, go51. os9-test y os9r-test (con OS9PRE) pasan en 51 columnas.

## IDE en OS-9 Level 1 original

- (2026-12-07) Validado `/h0` en XRoar Ferpect con OS-9 Level 1 v1.2 y v2.0 de
  Eurohard (1985), ambos arrancados desde disquete. Se usaron `CCIDE` y `H0` de
  `nitros9/archive/drivers/ide`, ensamblados para 6809 y Level 1. Cada versión
  leyó un fichero de prueba y creó otro de 769 bytes. La extracción posterior
  coincidió byte a byte, `os9 dcheck` dio cero errores y las dos unidades de
  HDB-DOS al final de las copias quedaron idénticas a las de la imagen original.
- El error 214 se reprodujo con el IDE en `$FF50` y la E/S del MultiPak en
  el slot de la disquetera. El WD279x respondía también en `$FF50–$FF53` y
  sobrescribía en el bus el byte bajo de cada palabra IDE. Con IDE en slot 1 y
  DOSplus en slot 4, la prueba pasó al escribir `$30` en `$FF7F` mientras usaba
  `/h0` y `$33` al acabar. También pasó en el emulador con `cart-opt
  ide-addr=0xff70` y el descriptor `H0` en `$FF70`, manteniendo el enrutado del
  MultiPak en el slot 4.
- La prueba usó una partición RBF desde LBA 0 con 259624 sectores lógicos de
  256 bytes, 64 sectores por clúster y un mapa de asignación de 508 bytes.
  La imagen triple posterior amplía ese formato a 262144 sectores lógicos.

- (2026-12-07) `tools/mktriple.sh` empaqueta dos particiones RBF de 64 MiB y
  cuatro unidades HDB-DOS. La unidad 0 ejecuta el menú, la 1 contiene las
  utilidades y las pistas finales de 2 y 3 arrancan OS-9 y NitrOS-9.
  Comprobados los tres arranques, escrituras independientes en ambas
  particiones y transferencias con DragonDROP desde XRoar. En Eurohard,
  `ACIA51` edición 4 con `xmode /t1 baud=6` completa DragonSend. La edición 5
  del disco (`acia51.new`) establecía la conexión, pero se quedaba esperando
  tras enviar el nombre del archivo. Véase [la guía](docs/disco-triple.md).

## Cómo probar
- test/remote-test.sh dragondos   |   test/remote-test.sh hdbdos   (PORT=16807 por defecto)
- tools/patchhost.py BIN host:puerto cambia la dirección del PC dentro de DRAGONR.
- test/dropsend-test.sh (DragonDOS). test/os9-test.sh (NitrOS-9). XUI=sdl SDL_VIDEODRIVER=offscreen para ir a velocidad real.
## Siguiente paso
Plan F0-F4 hecho y probado. Queda, para decidir con el usuario:
- Probar en el Dragon real con el módem ESP32 (dirección del PC: tools/patchhost.py en BASIC;
  argumento host:puerto en OS-9).
- Publicar el repositorio (el LEEME apunta a github.com/FranSX74/DragonDROP, que no existe).
- DragonDOS 1.x/SuperDOS: archivos no admitidos (OPEN #n no escribe en disco).
- dragonr en OS-9 Level 2: el lector escribe en la memoria del padre; no vale.
