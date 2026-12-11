# DragonDROP

Conecta un Dragon 64 con el PC por el puerto serie (6551) y un módem Hayes que llame por TCP: el módem wifi ESP32 en el Dragon real, o el módem virtual de XRoar_Ferpect en el emulador. Archivos en los dos sentidos y control del Dragon desde el PC.

Parte de [MSXRemote](https://github.com/FranSX74/MSXRemote): el servicio del PC es el mismo, adaptado.

| En el Dragon (BASIC) | Qué hace |
| --- | --- |
| `RUN"DRAGONR"` | Deja DragonR residente: desde el PC tecleas en el Dragon, lees su pantalla y pasas archivos. |
| `RUN"DRAGDROP"` | Espera los archivos que mandas desde el PC y los guarda. BREAK sale. |
| `RUN"DRAGSEND"` | Pide un nombre y manda ese archivo al PC. Línea vacía sale. |

Los tres usan el mismo `DRAGONR.BIN` (unos 2 KB, en `$7400`). Los cargadores hacen `CLEAR 200,&H73FF` y lo cargan si no está ya en memoria.

En NitrOS-9 (y OS-9) hay dos órdenes, en `os9/`:

| En NitrOS-9 | Qué hace |
| --- | --- |
| `dragondrop [host:puerto]` | Llama al PC y espera archivos; el PC también puede leer archivos del directorio de datos. BREAK o Q sale. |
| `dragonsend [host:puerto] archivo...` | Llama al PC, manda los archivos a la bandeja y cuelga. |
| `dragonr [host:puerto]` | Como dragondrop, y además abre un shell que el PC maneja: `remote type` escribe en él y `remote screen` muestra su salida en una pantalla virtual de 32x16. |

Usan `/T1` (driver `sc6551` en `$FF04`, 9600 baudios). Sin `host:puerto` llaman a `127.0.0.1:6809`.

En OS-9 Level 1 v1.2 de Dragon Data funcionan las tres órdenes, pero antes hay que poner la hora (el reloj no avanza sin `setime`, y sin reloj `F$Sleep` no vuelve) y cargar el driver de `/T1`:

```
setime 86/01/01 00:00:00
load /d0/cmds/acia51
```

El 6551 guarda un solo byte. Si el Dragon lee el disquete mientras el PC manda datos, se pueden perder bytes: dragondrop lo evita porque el PC espera cada respuesta; en dragonr, una trama dañada se descarta y el PC repite la petición.

Para arrancar HDB-DOS, OS-9 v2.0 y NitrOS-9 desde un mismo disco IDE,
consulta la [guía del disco con los tres sistemas](docs/disco-triple.md).

## Requisitos

- Dragon 64 con el 6551 en `$FF04` y un módem Hayes que acepte `ATDT host:puerto`.
- DOS para los archivos:
  - **DOSplus 4.9B**: funciona (es lo que XRoar carga como cartucho `dragondos`).
  - **HDB-DOS** con disco duro IDE: funciona, y es lo más rápido.
  - **DragonDOS 1.0/1.2 y SuperDOS**: pantalla y teclado sí; archivos no (su `OPEN #n` no escribe en disco).
- PC: el servicio `dragondrop` (Go, un solo ejecutable). Linux, FreeBSD, Windows y macOS.

## Uso

En el PC:

```bash
pc/build.sh
pc/dist/dragondrop serve
```

O instálalo para tu usuario con `./install.sh`, y luego `dragondrop on`. Instala el ejecutable en `~/.local/bin` y el servicio de systemd. En Omarchy pone además el plugin `dragondrop` en la barra; en otros escritorios, la entrada DragonRemote en el menú.

El dragón de la barra de Omarchy sale en gris con el servicio apagado y en blanco con el servicio encendido. Clic izquierdo abre el panel, clic derecho enciende o apaga el servicio y clic central elige archivos para mandar. En la bandeja (DragonRemote en Windows, macOS, KDE o XFCE), el dragón sale blanco mientras espera al Dragon y rojo con el Dragon conectado.

El servicio escucha en el puerto 6809 (el Dragon llama a este) y en el 6807 (página web). La dirección del PC va dentro de `DRAGONR.BIN`; por defecto es `127.0.0.1:6809`. Para cambiarla:

```bash
tools/patchhost.py build/DRAGONR.BIN 192.168.1.10:6809
```

En el Dragon: `RUN"DRAGONR"`. DragonR marca el número y, si se corta, vuelve a llamar cada 10 segundos. Después, desde el PC:

```bash
pc/dist/dragondrop remote screen
pc/dist/dragondrop remote type 'PRINT 6*7'
pc/dist/dragondrop remote put ARCHIVO.BAS
pc/dist/dragondrop remote get ARCHIVO.BAS
```

O desde la página web, `http://localhost:6807`. Lo que manda DragonSend llega a `~/Downloads/Dragon` (se cambia con `dragondrop inbox`).

Velocidad medida en XRoar a 19200 baudios: con disquete DOSplus, unos 270 B/s al escribir y 570 B/s al leer; con HDB-DOS, 1,7 KB/s y 3 KB/s.

## Compilar

- Dragon: `dragon/build.sh` (necesita lwasm de LWTOOLS, `bin2cas.pl` y `dgndos`/`decb` de Toolshed). Deja en `build/` el binario DragonDOS (`DRAGONR.BIN`), el DECB, la cinta, el disco DragonDOS `dragon.dsk` con los cargadores, y para HDB-DOS el disco `hdbdos.dsk` y la imagen de disco duro `hdbdos.img` (unidad 0, con los mismos cargadores en BASIC ASCII).
- HDB-DOS para XRoar: `tools/mkhdbdos.sh` (HDB-DOS 1.5 LBA para Dragon con la interfaz IDE en `$FF50`).
- NitrOS-9: `os9/build.sh` (lwasm y las fuentes de NitrOS-9 en `NITROS9DIR`, por defecto `~/Work/nitros9`). Deja `build/dragondrop` y `build/dragonsend`; `os9/mkdisk.sh BASE.dsk` hace una copia de un disco OS-9 con las tres órdenes en `CMDS`.
- PC: `pc/build.sh`.

## Protocolo

Tramas de tipo (1 byte), longitud (2 bytes LE) y datos, sobre TCP. DragonR siempre abre la conexión.

- PC → Dragon: `K` teclas, `S` pide pantalla, `P` ping, `F`/`D`/`E` escribe un archivo, `U` lee un archivo.
- Dragon → PC: `H` saludo y latido, `S` pantalla, `k` teclas hechas, `f`/`d`/`e` estado al escribir, `u`/`D`/`Z` lectura, `W`/`D`/`Z` envío (DragonSend), con respuesta `w`.

## Pruebas

Con XRoar_Ferpect (módem que llama al puerto 6809):

```bash
test/remote-test.sh dragondos
test/remote-test.sh hdbdos
test/dropsend-test.sh
test/os9-test.sh
test/os9r-test.sh
```

En NitrOS-9 a 9600 baudios: unos 400 B/s al escribir en el Dragon y 1 KB/s al leer.

## Pendiente

- dragonr en OS-9 Level 2: el lector de la tubería escribe en la memoria del padre, y eso solo vale en Level 1.

## Descargas y licencia

Las [versiones publicadas](https://github.com/FranSX74/DragonDrop/releases)
incluyen el cliente para el Dragon y el servicio para PC. Para crear un
disco de arranque con OS-9, usa tu imagen base con los scripts documentados
arriba. El código de DragonDrop se distribuye bajo la [licencia MIT](LICENSE).
La biblioteca integrada de bandeja conserva su
[licencia Apache 2.0](pc/third_party/systray/LICENSE).

DragonDrop, DragonSend y DragonR forman parte de
[Dragon Net Tools](https://github.com/FranSX74/Dragon-Net-Tools).
