#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""nes_saves: --saves on an NROM image with a battery, whose program adds 1 to $6000 at reset and stops.

saves.py KIT OUT: OUT/count.nes (and OUT/nobattery.nes, the same with no battery) made here, then three runs with
--saves and the file system root OUT/fs: the first writes OUT/fs/nes/count.nes.sav (8192 bytes, byte 0 = 1), the
second reads it back and writes byte 0 = 2, and the image with no battery says that nothing is saved."""

import os
import shutil
import subprocess
import sys

# fmt: off
PROGRAM = bytes([
    0x78,              # $8000 SEI
    0xD8,              # CLD
    0xAD, 0x00, 0x60,  # LDA $6000
    0x18,              # CLC
    0x69, 0x01,        # ADC #1
    0x8D, 0x00, 0x60,  # STA $6000
    0x4C, 0x0B, 0x80,  # $800B JMP $800B
])
# fmt: on


def image(battery):
    prg = bytearray(16384)
    prg[: len(PROGRAM)] = PROGRAM
    for at, to in ((0x3FFA, 0x800B), (0x3FFC, 0x8000), (0x3FFE, 0x800B)):  # NMI, reset, IRQ
        prg[at], prg[at + 1] = to & 0xFF, to >> 8
    header = b"NES\x1a" + bytes([1, 1, 0x02 if battery else 0x00]) + bytes(9)
    return header + bytes(prg) + bytes(8192)


def run(kit, fs, path):
    p = subprocess.run(
        [kit, "--no-gpu", "--deterministic", "--frames", "3", "--saves", "--fs-root", fs, path],
        capture_output=True,
        text=True,
        timeout=120,
    )
    return p.returncode, p.stdout + p.stderr


def main():
    kit, out = sys.argv[1], sys.argv[2]
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    fs = os.path.join(out, "fs")
    os.makedirs(fs)
    count, nobattery = os.path.join(out, "count.nes"), os.path.join(out, "nobattery.nes")
    with open(count, "wb") as f:
        f.write(image(True))
    with open(nobattery, "wb") as f:
        f.write(image(False))
    sav = os.path.join(fs, "nes", "count.nes.sav")
    fails = 0
    for want in (1, 2):
        rc, log = run(kit, fs, count)
        got = open(sav, "rb").read() if os.path.exists(sav) else b""
        ok = rc == 0 and len(got) == 8192 and got[0] == want and not any(got[1:])
        print(
            f"run {want}: exit {rc}, {sav}: {len(got)} bytes, byte 0 {got[0] if got else None}"
            f" (want 8192 bytes, byte 0 {want}, the rest 0): {'ok' if ok else 'BAD'}"
        )
        if not ok:
            print(log)
            fails += 1
    rc, log = run(kit, fs, nobattery)
    said = "has no battery: nothing of this image is saved" in log
    made = os.path.exists(os.path.join(fs, "nes", "nobattery.nes.sav"))
    print(
        f"no battery: exit {rc}, said {said}, a file made {made} (want 0, True, False): "
        f"{'ok' if rc == 0 and said and not made else 'BAD'}"
    )
    if not (rc == 0 and said and not made):
        print(log)
        fails += 1
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
