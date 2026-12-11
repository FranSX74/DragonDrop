#!/usr/bin/env python3
"""Install and lay out the three Dragon 64 systems on a raw IDE disk."""

import re
import shutil
import struct
import subprocess
import sys
import zipfile
from pathlib import Path


IDE_SECTOR = 512
OS9_SECTOR = 256
PARTITION = 64 * 1024 * 1024
HDB_SECTORS = 35 * 18
SOURCE = Path(__file__).resolve().parents[1]


def run(*args, capture=False):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE if capture else None,
                          text=True).stdout


def crc24(data):
    crc = 0xFFFFFF
    for byte in data:
        crc ^= byte << 16
        for _ in range(8):
            crc = (crc << 1) ^ (0x800063 if crc & 0x800000 else 0)
        crc &= 0xFFFFFF
    return (crc ^ 0xFFFFFF).to_bytes(3, "big")


def module_name(module, offset=4):
    start = int.from_bytes(module[offset:offset + 2], "big")
    chars = bytearray()
    for value in module[start:]:
        chars.append(value & 127)
        if value & 128:
            return chars.decode("ascii").lower()
    raise ValueError("Unterminated OS-9 module name")


def split_modules(image, start=0):
    while image[start:start + 2] == b"\x87\xcd":
        size = int.from_bytes(image[start + 2:start + 4], "big")
        if size < 12 or start + size > len(image):
            raise ValueError("Invalid OS-9 module size")
        module = image[start:start + size]
        if module[-3:] != crc24(module[:-3]):
            raise ValueError(f"Invalid CRC in {module_name(module)}")
        yield module
        start += size


def patch_field(module, old, new, start):
    if module[start:start + len(old)] != old or len(old) != len(new):
        raise ValueError(f"Unexpected field in {module_name(module)}")
    result = module[:start] + new + module[start + len(old):-3]
    return result + crc24(result)


def write_bootfile(disk, bootfile, content):
    bootfile.write_bytes(content)
    run("os9", "gen", f"-b={bootfile}", disk)
    with disk.open("rb") as stream:
        header = stream.read(OS9_SECTOR)
        lsn = int.from_bytes(header[21:24], "big")
        size = int.from_bytes(header[24:26], "big")
        stream.seek(lsn * OS9_SECTOR)
        if not lsn or size != len(content) or stream.read(size) != content:
            raise ValueError(f"{disk} has no contiguous OS9Boot")


def install(disk, source, name, executable=False):
    permissions = ["-a=epepr"] if executable else []
    run("os9", "copy", "-r", *permissions, source, f"{disk},{name}")


def copy_classic_files(base, disk, scratch):
    # Copy the command, system and definitions directories from the supplied VDK.
    for directory in ("CMDS", "SYS", "DEFS"):
        run("os9", "makdir", f"{disk},{directory}")
        listing = run("os9", "dir", "-e", f"{base},{directory}", capture=True)
        entries = re.findall(r"^\s*\d+\.\d+\s+\S+\s+\S+\s+(-[sewr-]{7})\s+[\dA-Fa-f]+\s+\d+\s+(\S+)$",
                             listing, re.MULTILINE)
        if not entries:
            raise ValueError(f"No files in the Eurohard {directory} directory")
        for attrs, name in entries:
            local = scratch / "file"
            run("os9", "copy", "-r", f"{base},{directory}/{name}", local)
            permissions = "".join(flag if value != "-" else "n" + flag
                                  for value, flag in zip(attrs[1:], ("s", "pe", "pw", "pr", "e", "w", "r")))
            run("os9", "copy", f"-a={permissions}", local, f"{disk},{directory}/{name}")


def classic_system(original, scratch):
    base = scratch / "eurohard.vdk"
    if zipfile.is_zipfile(original):
        with zipfile.ZipFile(original) as archive:
            candidates = [p for p in archive.namelist() if p.lower().endswith(".vdk")]
            if len(candidates) != 1:
                raise ValueError("The ZIP must contain a single Eurohard VDK")
            base.write_bytes(archive.read(candidates[0]))
    else:
        shutil.copyfile(original, base)
    raw = base.read_bytes()
    if raw[:2] != b"dk":
        raise ValueError("Expected the Eurohard OS-9 v2.0 VDK")
    header = int.from_bytes(raw[2:4], "little")
    # The Dragon bootstrap is in sectors 3 to 17 of track zero.
    track = raw[header + 512:header + 512 + 3840]
    init_start = track.index(bytes.fromhex("87cd002e0016c081"))
    init, old_boot = split_modules(track, init_start)
    if track[:2] != b"OS" or module_name(init) != "init" or module_name(old_boot) != "boot":
        raise ValueError("Unexpected Eurohard kernel track")
    init = patch_field(init, b"/D\xb0", b"/D\xc4", init.index(b"/D\xb0"))
    kernel = track[:init_start] + init + (scratch / "boot-classic").read_bytes()
    if len(kernel) > len(track):
        raise ValueError("The Eurohard kernel does not fit its relocation area")

    disk = scratch / "classic.img"
    run("os9", "format", "-q", "-e", "-c64", "-l262144", "-nOS-9 L1 V2.0 Eurohard", disk)
    classic_boot = scratch / "classic-bootfile"
    run("os9", "copy", f"{base},OS9Boot", classic_boot)
    driver = (scratch / "ccide").read_bytes()
    descriptor = (scratch / "h0").read_bytes()
    descriptor = patch_field(descriptor, b"H\xb0", b"D\xc4", int.from_bytes(descriptor[4:6], "big"))
    copy_classic_files(base, disk, scratch)
    for name in ("acia51", "t1"):
        run("os9", "copy", "-r", f"{base},CMDS/{name}", scratch / name)
    serial = (scratch / "acia51").read_bytes() + (scratch / "t1").read_bytes()
    write_bootfile(disk, classic_boot, classic_boot.read_bytes() + driver + descriptor + serial)
    startup = scratch / "classic-startup"
    startup.write_bytes(b"printerr /dd/sys/errmsg\rxmode /t1 baud=6\rgo51\recho\r")
    install(disk, startup, "startup")
    return disk, kernel


def nitros_system(n9, scratch):
    recipe = n9 / "recipes/d64/ide"
    disk = scratch / "nitros.img"
    bootfile = (recipe / "bootfile").read_bytes()
    changes = {name: (scratch / name).read_bytes() for name in ("dd", "i0")}
    modules = dict((module_name(m), m) for m in split_modules(bootfile))
    if not changes.keys() <= modules.keys():
        raise ValueError("NitrOS-9 /DD and /I0 descriptors are missing")
    modules.update(changes)
    # Replace the boot file as the updated descriptors point to the second partition.
    run("os9", "del", f"{disk},OS9Boot")
    write_bootfile(disk, scratch / "nitros-bootfile", b"".join(modules.values()))
    track = (recipe / "kerneltrack").read_bytes()
    old_boot = (recipe / ".mods/boot_ide").read_bytes()
    if track[:2] != b"OS" or not track.endswith(old_boot) or module_name(old_boot) != "boot":
        raise ValueError("Unexpected NitrOS-9 kernel track")
    return disk, track[:-len(old_boot)] + (scratch / "boot-nitros").read_bytes()


def rsdos_binary(dragondos_binary):
    signature, type_, address, count, entry, end = struct.unpack(">BBHHHB", dragondos_binary[:9])
    if (signature, type_, end) != (0x55, 2, 0xAA) or count != len(dragondos_binary) - 9:
        raise ValueError("Invalid DragonDOS machine-code binary")
    return struct.pack(">BHH", 0, count, address) + dragondos_binary[9:] + struct.pack(">BHH", 255, 0, entry)


def basic_files(disks, term, scratch):
    def copy_basic(disk, name, lines):
        script = scratch / "script.bas"
        script.write_text("\n".join(lines) + "\n", encoding="ascii")
        run("decb", "copy", "-0", "-a", "-l", script, f"{disk},{name}.BAS")

    menu = [
        '10 CLS:PRINT "DRAGON 64":PRINT',
        '20 PRINT "1  HDB-DOS":PRINT "2  OS-9 V2.0":PRINT "3  NITROS-9"',
        '30 A$=INKEY$:IF A$="" THEN 30',
        '40 IF A$="1" THEN DRIVE 1:NEW',
        '50 IF A$="2" THEN DOS 2',
        '60 IF A$="3" THEN DOS 3',
        '70 GOTO 30',
    ]
    copy_basic(disks[0], "AUTOEXEC", menu)
    utilities = disks[1]
    for source in (SOURCE / "dragon/hdb").glob("*.BAS"):
        run("decb", "copy", "-0", "-a", "-l", source, f"{utilities},{source.name}")
    raw = SOURCE / "build"
    run("decb", "copy", "-2", "-b", raw / "dragonr.decb", f"{utilities},DRAGONR.BIN")
    labels = {}
    for line in (raw / "dragonr.lst").read_text().splitlines():
        fields = line.split()
        if len(fields) >= 4 and fields[3] in ("oldhook", "olderr"):
            labels.setdefault(fields[3], fields[0])

    releases = term / "releases/dragon64"
    variants = [
        ("DTERMT", releases / "text/DTERM_TEXT.BIN", "TEXTO NATIVO"),
        ("DTERMG", releases / "graphics/DTERM51_color.BIN", "GRAFICO NATIVO"),
        ("DTERMWP", term / "build/80-column/wordpak.bin", "WORDPAK"),
        ("DTERMPBJ", term / "build/80-column/wordpak-pbj.bin", "WORDPAK PBJ"),
        ("DTERM2P", term / "build/80-column/wordpak2p.bin", "WORDPAK 2+ ANSI"),
        ("DTERMSS", term / "build/80-column/supersprite.bin", "SUPERSPRITE O ANSI"),
        ("DTERMSSM", term / "build/80-column/supersprite-mpi.bin", "SUPERSPRITE M ANSI"),
    ]
    for name, source, _ in variants:
        binary = scratch / "term.decb"
        encoded = rsdos_binary(source.read_bytes())
        binary.write_bytes(encoded)
        address = int.from_bytes(encoded[3:5], "big")
        run("decb", "copy", "-2", "-b", binary, f"{utilities},{name}.BIN")
        copy_basic(utilities, name, [
            "10 IF PEEK(&H7402)<>68 THEN 30",
            f"20 FOR I=0 TO 2:POKE &H16A+I,PEEK(&H{labels['oldhook']}+I):"
            f"POKE &H18E+I,PEEK(&H{labels['olderr']}+I):NEXT:POKE &H7402,0",
            f'30 CLEAR 200,&H{address - 1:X}:LOADM"{name}.BIN:1":EXEC',
        ])
    select = ['10 CLS:PRINT "DTERM ADVANCED":PRINT']
    select += [f'{20 + i * 10} PRINT "{i + 1}  {label}"' for i, (_, _, label) in enumerate(variants)]
    select += ['90 A$=INKEY$:IF A$="" THEN 90']
    select += [f'{100 + i * 10} IF A$="{i + 1}" THEN RUN"{name}.BAS:1"'
               for i, (name, _, _) in enumerate(variants)]
    select += ["170 IF A$<>CHR$(13) THEN 90"]
    copy_basic(utilities, "DTERM", select)


def hdb_boottrack(path, kernel):
    disk = bytearray(path.read_bytes())
    if len(kernel) > 18 * OS9_SECTOR or kernel[:2] != b"OS":
        raise ValueError("Invalid HDB-DOS kernel track")
    fat = (17 * 18 + 1) * OS9_SECTOR
    disk[fat + 66:fat + 68] = b"\xc9\xc9"
    disk[34 * 18 * OS9_SECTOR:] = kernel.ljust(18 * OS9_SECTOR, b"\0")
    path.write_bytes(disk)


def install_commands(disk, term, native):
    for name in ("dragondrop", "dragonsend", "dragonr"):
        install(disk, SOURCE / "build" / name, f"CMDS/{name}", True)
    modules = term / "build/os9"
    install(disk, modules / f"dtermadv-{native}", "CMDS/dtermadv", True)
    install(disk, modules / "dtermadv-level1-text", "CMDS/dterm80", True)
    install(disk, modules / "dtermadv-level1-ansi", "CMDS/dtermansi", True)
    for variant, name in (("wordpak", "v80wp"), ("wordpak-pbj", "v80pbj"),
                          ("wordpak2p", "v80wp2"), ("supersprite", "v80ss"),
                          ("supersprite-mpi", "v80mpi")):
        install(disk, term / "build/os9-video" / variant, f"CMDS/{name}", True)


def main(original, n9, term, scratch, out):
    classic, classic_kernel = classic_system(original, scratch)
    nitros, nitros_kernel = nitros_system(n9, scratch)
    install_commands(classic, term, "os9-l1")
    install_commands(nitros, term, "nitros9")
    for partition in (classic, nitros):
        if partition.stat().st_size != PARTITION:
            raise ValueError(f"{partition} is not 64 MiB")
        run("os9", "dcheck", partition)
    disks = [scratch / f"drive{i}.dsk" for i in range(4)]
    for disk in disks:
        run("decb", "dskini", disk)
    basic_files(disks, term, scratch)
    hdb_boottrack(disks[2], classic_kernel)
    hdb_boottrack(disks[3], nitros_kernel)
    out.mkdir(parents=True, exist_ok=True)
    image = out / "dragon64-triple.img"
    staged = image.with_suffix(".img.tmp")
    with staged.open("wb") as stream:
        for partition in (classic, nitros):
            with partition.open("rb") as source:
                shutil.copyfileobj(source, stream)
        for disk in disks:
            contents = disk.read_bytes()
            if len(contents) != HDB_SECTORS * OS9_SECTOR:
                raise ValueError(f"{disk} is not a full HDB-DOS unit")
            for start in range(0, len(contents), OS9_SECTOR):
                stream.write(contents[start:start + OS9_SECTOR] + bytes(IDE_SECTOR - OS9_SECTOR))
    rom = out / "hdbdos-triple.rom"
    shutil.copyfile(scratch / "hdbdos-ff50-o262144.rom", rom)
    staged.replace(image)
    print(image)
    print(rom)


if __name__ == "__main__":
    main(*map(Path, sys.argv[1:]))
