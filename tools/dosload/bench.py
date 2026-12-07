#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""bench.py: ms a frame of a DOS emulator binary on a 486 in 86Box, after [OPTN64] dos/bench.sh.

  bench.py [-m 486|p5] [--mem KIB] [--no-voodoo] [-o OUT] KIT IMAGE FRAMES [-- KIT-OPTIONS...]

KIT is the binary of an XSPE_PLATFORM=dos build, <build>/kit.<console>.<model>.<mode> (measure an XSPE_MODE=hle one: the HLE is the
measure of speed on DOS); IMAGE goes on the data disk. The run is tools/dosload/dos86.py's: the 486
is an Intel Classic/PCI with an i486DX2-66 and, by default, 16 MiB (--mem: the interpreted N64 uses
9.4 MiB of it in the 240p Test Suite; a recompiled one needs 64 MiB for the recompiler's block table) and a Voodoo2 that
shows the frames. The kit
runs FRAMES frames with --deterministic --no-gpu --log 1 --frame-hash FRAMES; its "run:" summary
gives the real time, measured inside the guest by the loader's clock (the PIT on the 486, the TSC
on the p5). It prints that, the ms a frame (boot included), the last frame's hash (the same as
the FreeBSD build's for the same FRAMES), and writes them to OUT/bench.txt.
"""
import argparse, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-m', '--machine', default='486')
    ap.add_argument('--mem', type=int, default=16384)
    ap.add_argument('--no-voodoo', action='store_true')
    ap.add_argument('-o', '--out', default='work/bench')
    ap.add_argument('--loader', default=None)
    ap.add_argument('--timeout', type=float, default=7200)
    ap.add_argument('kit')
    ap.add_argument('image')
    ap.add_argument('frames', type=int)
    ap.add_argument('kitargs', nargs='*')
    a = ap.parse_args()
    loader = a.loader or os.path.join(os.path.dirname(os.path.abspath(a.kit)), 'tools', 'dosload', 'XSPE.COM')
    if not os.path.exists(loader):
        sys.exit('bench.py: no loader at %s (--loader: <build>/tools/dosload/XSPE.COM)' % loader)
    cmd = [sys.executable, os.path.join(HERE, 'dos86.py'), '--out', a.out, '--loader', loader, '--prog', a.kit,
           '--data', a.image, '--machine', a.machine, '--mem', str(a.mem), '--timeout', str(a.timeout)]
    if not a.no_voodoo:
        cmd.append('--voodoo')
    cmd += ['--', '--deterministic', '--no-gpu', '--log', '1', '--frame-hash', str(a.frames),
            '--frames', str(a.frames)] + a.kitargs + ['@1']
    rc = subprocess.run(cmd).returncode
    con = open(os.path.join(a.out, 'con.txt'), errors='replace').read()
    m = re.search(r'run: virtual ([0-9.]+) s, real ([0-9.]+) s', con)
    h = re.findall(r'frame (\d+) hash ([0-9A-F]+) size (\S+)', con)
    if rc != 0 or not m:
        sys.exit('bench.py: the run did not end with its summary (status %d); see %s/con.txt' % (rc, a.out))
    real = float(m.group(2))
    lines = ['machine %s, %d KiB%s' % (a.machine, a.mem, '' if a.no_voodoo else ', Voodoo2'),
             'frames %d, real %.2f s, %.0f ms a frame' % (a.frames, real, real * 1000 / a.frames)]
    if h:
        lines.append('frame %s hash %s size %s' % h[-1])
    out = '\n'.join(lines) + '\n'
    sys.stdout.write(out)
    with open(os.path.join(a.out, 'bench.txt'), 'w') as f:
        f.write(out)
    return 0


if __name__ == '__main__':
    sys.exit(main())
