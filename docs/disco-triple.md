# Dragon 64 con HDB-DOS, OS-9 y NitrOS-9

`dragon64-triple.img` es un disco IDE de 135507968 bytes. Usa la ROM
`hdbdos-triple.rom` en el cartucho Glenside IDE de XRoar Ferpect, en `$FF50`.
En Linux, abre `./arrancar.sh` desde la carpeta que contiene la imagen y la ROM.

El Dragon arranca en HDB-DOS y muestra el menú. Pulsa **1** para entrar en
HDB-DOS con la unidad de utilidades seleccionada, **2** para OS-9 Level 1
v2.0 de Eurohard o **3** para NitrOS-9 Level 1. Desde BASIC, `DOS` recupera
el menú. `DOS 2` y `DOS 3` arrancan cada sistema directamente. Para volver
desde OS-9 o NitrOS-9, haz un reset del Dragon.

## Utilidades

En HDB-DOS, la unidad 1 tiene `RUN"DRAGDROP.BAS:1"`, `RUN"DRAGSEND.BAS:1"`
y `RUN"DRAGONR.BAS:1"`. El menú de terminales se abre con `RUN"DTERM.BAS:1"`.
Incluye las dos variantes nativas y las de cada tarjeta. Las variantes
de WordPak 2+ y SuperSprite incluyen ANSI en color.

En OS-9 y NitrOS-9, `dragondrop`, `dragonsend` y `dragonr` están en
`/dd/cmds` y usan `/t1`. Pon el reloj en marcha con `setime` antes de usar
las transferencias. `dtermadv /t1` usa la pantalla nativa. Para una tarjeta
externa, carga su controlador y ejecuta `dterm80 /t1` para texto o
`dtermansi /t1` para ANSI. En los WordPak CRT9128 la salida es monocroma.

| Vídeo | Argumento de `arrancar.sh` | Controlador en OS-9 y NitrOS-9 |
| --- | --- | --- |
| Dragon 64 | `native` | `dtermadv /t1` |
| WordPak CRT9128 | `wordpak` | `load v80wp` |
| WordPak PBJ | `pbj` | `load v80pbj` |
| WordPak 2+ | `wordpak2p` | `load v80wp2` |
| SuperSprite FM+ (O) | `supersprite` | `load v80ss` |
| SuperSprite FM+ (M) | `supersprite-mpi` | `load v80mpi` |

Con tarjeta externa, el lanzador pone la tarjeta de vídeo en el slot 1 y el
IDE en el 4. El MultiPak arranca en el 4. Para usar los WordPak, conmuta la
salida con **Ctrl+Mayús+W**. SuperSprite conmuta al iniciar el terminal.

## Distribución del disco

| LBA inicial | Tamaño | Contenido |
| ---: | ---: | --- |
| 0 | 64 MiB | OS-9 v2.0, `/dd`, clústeres de 64 sectores lógicos |
| 131072 | 64 MiB | NitrOS-9 Level 1, `/dd` e `/i0` |
| 262144 | 630 sectores IDE | Unidad HDB-DOS 0, menú de arranque |
| 262774 | 630 sectores IDE | Unidad HDB-DOS 1, utilidades |
| 263404 | 630 sectores IDE | Unidad HDB-DOS 2, arranque de OS-9 |
| 264034 | 630 sectores IDE | Unidad HDB-DOS 3, arranque de NitrOS-9 |

Las unidades 2 y 3 reservan su última pista para el arranque.

El disco se puede reconstruir en DragonDROP con `tools/mktriple.sh
OS9-V2.0.vdk-o-zip [carpeta]`. La imagen VDK de Eurohard se aporta como
entrada local. El script usa LWTOOLS, Toolshed y los repositorios locales
de NitrOS-9 y DragonTerm. Usa una carpeta nueva al reconstruir para conservar
los archivos guardados en la imagen anterior.

## RetroTerm y RetroBBS

La unidad 1 incluye los binarios `RT*.BIN` de RetroTerm. Para la pantalla
nativa, ejecuta `CLEAR 200,&H27FF` y luego `LOADM"RTVDG.BIN:1":EXEC`.

En OS-9 ejecuta `retros9 127.0.0.1:6400` y en NitrOS-9 Level 1 ejecuta
`retron1 127.0.0.1:6400`, si RetroBBS se ejecuta en el mismo PC que XRoar.
Para las tarjetas usa `retrowp`, `retrowp2`, `retross` o `retrossm`.
La variante CRT9128 usa `/Vid80` y requiere cargar el controlador de su
tarjeta antes de entrar.
