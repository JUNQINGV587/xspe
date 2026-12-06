#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""One of jsmolka's gba-tests ([GBATESTS], a local checkout) on the gba machine: headless, 300 frames, the last
frame shot. A self-checking ROM leaves the number of its first failed test in a register (R12, R7 for Thumb's), 0
when every test passed, and writes its verdict on the screen: it passes when that register is 0 and the frame holds
text (more than one colour); one that never reached its verdict leaves the register 0 and the screen of one colour.
The display ROMs draw a fixed picture, checked against what their source draws. Exit 77 (ctest's skip) without a
presenter.

usage: gbatests.py KIT GBA_TESTS_DIR NAME OUT_DIR
"""

import pathlib
import re
import subprocess
import sys

# name: (path in gba-tests, the register holding the result, or the picture's check)
ROMS = {
    'arm': ('arm/arm.gba', 12),
    'thumb': ('thumb/thumb.gba', 7),
    'memory': ('memory/memory.gba', 12),
    'bios': ('bios/bios.gba', 12),
    'save_none': ('save/none.gba', 12),
    'save_sram': ('save/sram.gba', 12),
    'save_flash64': ('save/flash64.gba', 12),
    'save_flash128': ('save/flash128.gba', 12),
    'ppu_hello': ('ppu/hello.gba', 'hello'),
    'ppu_shades': ('ppu/shades.gba', 'shades'),
    'ppu_stripes': ('ppu/stripes.gba', 'stripes'),
}
WIDTH, HEIGHT = 240, 160


def frame(path):
    data = path.read_bytes()
    head = data.split(b'\n', 3)
    if head[0] != b'P6' or head[1] != b'%d %d' % (WIDTH, HEIGHT):
        raise SystemExit('%s: not a 240 x 160 frame' % path)
    px = head[3]
    return [[px[(y * WIDTH + x) * 3:(y * WIDTH + x) * 3 + 3] for x in range(WIDTH)] for y in range(HEIGHT)]


def runs(row):
    out = []
    for p in row:
        if out and out[-1][0] == p:
            out[-1][1] += 1
        else:
            out.append([p, 1])
    return out


def check_picture(kind, rows):
    colours = {p for row in rows for p in row}
    same = all(row == rows[0] for row in rows)
    bands = runs(rows[0])
    if kind == 'hello':
        return bytes(3) in colours and len(colours) > 1, 'text on a black backdrop'
    if kind == 'shades':
        ok = same and len(bands) == 15 and all(n == 16 for _, n in bands) and bands[0][0] == bytes(3)
        ok = ok and all(c[0] == 0 and c[1] == 0 for c, _ in bands)
        ok = ok and all(bands[i][0][2] < bands[i + 1][0][2] for i in range(len(bands) - 1))
        return ok, '15 bands of 16 dots in a rising blue'
    if kind == 'stripes':
        ok = same and len(bands) == 30 and all(n == 8 for _, n in bands) and len({c for c, _ in bands}) == 2
        return ok, '30 stripes of 8 dots in two colours'
    raise SystemExit('no check ' + kind)


def main():
    kit, tests, name, out = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3], pathlib.Path(sys.argv[4])
    rom, want = ROMS[name]
    out.mkdir(parents=True, exist_ok=True)
    shot = out / 'kit-shot.ppm'
    shot.unlink(missing_ok=True)
    run = subprocess.run([kit, '--headless', '--deterministic', '--frames', '300', '--log', '1', '--shot',
                          str(tests / rom)], cwd=out, capture_output=True, text=True, timeout=600)
    text = run.stdout + run.stderr
    if 'no presenter' in text:
        print('no presenter: skipped')
        return 77
    if run.returncode != 0 or not shot.exists():
        print(text)
        print('%s: exit %d, shot %s' % (name, run.returncode, shot.exists()))
        return 1
    rows = frame(shot)
    if isinstance(want, int):
        regs = re.findall(r'^cpu:.* r%d=([0-9A-F]{8})' % want, text, re.M)
        if not regs:
            print(text)
            print('%s: no registers line' % name)
            return 1
        failed = int(regs[-1], 16)
        colours = len({p for row in rows for p in row})
        print('%s: r%d %d (the failed test), %d colours on the screen' % (name, want, failed, colours))
        return 0 if failed == 0 and colours > 1 else 1
    ok, what = check_picture(want, rows)
    print('%s: %s: %s' % (name, what, 'yes' if ok else 'no'))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
