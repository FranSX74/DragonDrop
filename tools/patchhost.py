#!/usr/bin/env python3
"""Set the PC address in a DragonR binary (raw, DragonDOS or DECB).
   tools/patchhost.py FILE HOST:PORT"""
import sys
path, host = sys.argv[1], sys.argv[2].encode()
d = bytearray(open(path, "rb").read())
i = d.find(b"DRGR")
if i < 0:
    sys.exit("no DRGR mark in " + path)
at = i + 4 + 3 * 3          # after the three entry jumps
if len(host) > 47:
    sys.exit("address too long")
d[at:at + 48] = host + bytes(48 - len(host))
open(path, "wb").write(d)
