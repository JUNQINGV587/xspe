#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tools/ci/check-arch-boundary.py on synthetic trees (test ci_check_arch_boundary): a clean tree passes, names in
comments, block comments, strings and character literals are not code, and each rule fails what it should: an ISA
package in src/core, a machine, device or OS package in src/present, two GPU families in one presenter, an ISA
GPU_ISA_FAMILY lacks, a stale legacy entry, a table entry src/isa has no folder of. Prints OK, or each case that
differs."""
import importlib.util
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True  # the source tree stays as it is
CHECK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'check-arch-boundary.py')
spec = importlib.util.spec_from_file_location('check_arch_boundary', CHECK_PATH)
cab = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cab)

FAMILY = {'vk': 'vulkan', 'spirv': 'vulkan', 'rsx': 'rsx', 'rdna': 'rdna', 'gcn': 'gcn', 'pica': 'pica',
          'psxgpu': 'psxgpu'}

CLEAN_TREE = {
    'src/isa/vk/package.lisp': '(defpackage :isa.vk (:use :cl))\n',
    'src/isa/spirv/package.lisp': '(defpackage :isa.spirv (:use :cl))\n',
    'src/isa/rsx/package.lisp': '(defpackage :isa.rsx (:use :cl))\n',
    'src/isa/rdna/package.lisp': '(defpackage :isa.rdna (:use :cl))\n',
    'src/isa/gcn/package.lisp': '(defpackage :isa.gcn (:use :cl))\n',
    'src/isa/pica/package.lisp': '(defpackage :isa.pica (:use :cl))\n',
    'src/isa/psxgpu/package.lisp': '(defpackage :isa.psxgpu (:use :cl))\n',
    'src/core/gfx/state.lisp': (
        ';;;; the abstract state: the RSX (isa.rsx::nv4097) and Vulkan (isa.vk:vk-cmd) read it\n'
        '#| a block comment: (isa.rsx::rsx-gfx r) #| nested (isa.vk::x) |# still |#\n'
        '(in-package :core)\n'
        '(defun gfx-say () (say 0 "isa.rsx::not-code \\" isa.vk:still-a-string"))\n'
        '(defun gfx-char () #\\; (list 1))\n'
        '(defun sys.like-name () (host-dev.x *os.flag* misc.isa.vk))\n'
    ),
    'src/present/vkgfx.lisp': (
        '(in-package :present)\n'
        '(defun vkgfx-draw (cmd) (isa.vk:vk-cmd-draw cmd) (isa.spirv::spv-op 1))\n'
        ';; the PS3 (sys.ps3.present::rsx-event) and the RSX (isa.rsx::fp-run) give the state\n'
    ),
    'src/present/vkpkg.lisp': '(defpackage :present (:use :cl :core :isa.vk) (:import-from :isa.spirv #:spv-op))\n',
    'src/present/am3d.lisp': '(in-package :present)\n(defun am3d-go () (isa.rdna:rd-emit 0))\n',
}


def write_tree(root, files):
    for rel, content in files.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content, encoding='utf-8')


def run_check(files, legacy=frozenset(), family=None):
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        write_tree(root, files)
        return [line for line in cab.check(root, FAMILY if family is None else family, legacy)]


def run_cli(files):
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        write_tree(root, files)
        done = subprocess.run([sys.executable, '-B', CHECK_PATH, '--root', str(root)], capture_output=True,
                              text=True, timeout=30)
        return done.returncode, [l for l in done.stdout.splitlines() if l.strip()]


def main():
    bad = []

    def expect(name, got, want_substrings):
        if not want_substrings:
            if got:
                bad.append(f'{name}: expected no failures, got {got}')
            return
        for w in want_substrings:
            if not any(w in g for g in got):
                bad.append(f'{name}: expected a failure with {w!r}, got {got}')
        if len(got) != len(want_substrings):
            bad.append(f'{name}: expected {len(want_substrings)} failure(s), got {len(got)}: {got}')

    expect('clean tree', run_check(CLEAN_TREE), [])

    def with_files(**extra):
        t = dict(CLEAN_TREE)
        t.update(extra)
        return t

    # rule 1: src/core names no ISA package, in any form
    expect('core qualified symbol', run_check(with_files(**{'src/core/a.lisp': '(defun f () (isa.rsx::fp-run 1))\n'})),
           ['src/core/a.lisp:1: src/core/ names the package isa.rsx'])
    expect('core single colon', run_check(with_files(**{'src/core/a.lisp': '\n(isa.vk:vk-cmd)\n'})),
           ['src/core/a.lisp:2: src/core/ names the package isa.vk'])
    expect('core :use', run_check(with_files(**{'src/core/a.lisp': '(defpackage :c2 (:use :cl :isa.rdna))\n'})),
           ['src/core/a.lisp:1: src/core/ names the package isa.rdna'])
    expect('core :import-from', run_check(with_files(**{'src/core/a.lisp': '(defpackage :c2 (:import-from #:isa.gcn #:op))\n'})),
           ['src/core/a.lisp:1: src/core/ names the package isa.gcn'])
    expect('core in-package', run_check(with_files(**{'src/core/b/a.lisp': '(in-package :isa.pica)\n'})),
           ['src/core/b/a.lisp:1: src/core/ names the package isa.pica'])
    expect('core quoted designator', run_check(with_files(**{'src/core/a.lisp': "(find-package 'isa.vk)\n"})),
           ['src/core/a.lisp:1: src/core/ names the package isa.vk'])
    expect('core sys is not rule 1', run_check(with_files(**{'src/core/a.lisp': '(sys.ps3.lv2::go)\n'})), [])

    # rule 2: src/present names no machine, device or OS
    expect('present sys', run_check(with_files(**{'src/present/p.lisp': '(sys.ps3.present::rsx-event r k)\n'})),
           ['src/present/p.lisp:1: src/present/ names the package sys.ps3'])
    expect('present dev', run_check(with_files(**{'src/present/p.lisp': '(defpackage :p (:use :cl :dev.gpu.nvgpu))\n'})),
           ['src/present/p.lisp:1: src/present/ names the package dev.gpu'])
    expect('present os', run_check(with_files(**{'src/present/p.lisp': '\n\n(os.android:apk-mount 1)\n'})),
           ['src/present/p.lisp:3: src/present/ names the package os.android'])

    # rule 3: one GPU family a presenter
    expect('present one family (vk + spirv)', run_check(with_files(**{'src/present/p.lisp': '(isa.vk:a) (isa.spirv:b)\n'})), [])
    expect('present guest x host (rsx + vk)',
           run_check(with_files(**{'src/present/p.lisp': '(isa.vk:vk-cmd 1)\n(isa.rsx::fp-run 2)\n'})),
           ['src/present/p.lisp:1: names the ISAs of 2 GPU families: isa.rsx (rsx, line 2), isa.vk (vulkan, line 1)'])
    expect('present one vendor, two families (gcn + rdna)',
           run_check(with_files(**{'src/present/p.lisp': '(defpackage :p (:use :cl :isa.rdna :isa.gcn))\n'})),
           ['names the ISAs of 2 GPU families'])
    expect('present unknown ISA', run_check(with_files(**{'src/present/p.lisp': '(isa.x86::emit 1)\n'})),
           ['src/present/p.lisp:1: src/present/ names isa.x86, which GPU_ISA_FAMILY'])
    expect('present names in comments and strings',
           run_check(with_files(**{'src/present/p.lisp': ';; isa.rsx::x sys.ps3::y\n(say "isa.gcn:z dev.a:b")\n#| (isa.pica:p) |#\n(isa.vk:a)\n'})),
           [])

    # rule 4: the legacy list only shrinks
    pair = with_files(**{'src/present/pcraster.lisp': '(isa.pica:pc-draw 1) (isa.psxgpu:gpu-covers 2)\n'})
    expect('legacy pair allowed', run_check(pair, legacy=frozenset({'src/present/pcraster.lisp'})), [])
    expect('legacy pair not listed', run_check(pair), ['src/present/pcraster.lisp:1: names the ISAs of 2 GPU families'])
    expect('legacy entry stale (one family now)',
           run_check(with_files(**{'src/present/pcraster.lisp': '(isa.pica:pc-draw 1)\n'}),
                     legacy=frozenset({'src/present/pcraster.lisp'})),
           ['src/present/pcraster.lisp: stale LEGACY_GPU_PAIR_FILES entry (names one GPU family now'])
    expect('legacy entry stale (file gone)', run_check(CLEAN_TREE, legacy=frozenset({'src/present/gone.lisp'})),
           ['src/present/gone.lisp: stale LEGACY_GPU_PAIR_FILES entry (file removed'])

    # the table names folders of src/isa
    expect('table entry with no folder', run_check(CLEAN_TREE, family=dict(FAMILY, mali='mali')),
           ['GPU_ISA_FAMILY lists mali, which src/isa/ has no folder of'])

    # the command line: a failing tree exits 1 and prints its lines
    rc, lines = run_cli(with_files(**{'src/core/a.lisp': '(isa.rsx::fp-run 1)\n'}))
    if rc != 1 or not any('src/core/a.lisp:1:' in l for l in lines):
        bad.append(f'cli failing tree: expected exit 1 with src/core/a.lisp:1, got {rc} {lines}')

    if bad:
        for b in bad:
            print(b)
        return 1
    print('OK: arch-boundary cases')
    return 0


if __name__ == '__main__':
    sys.exit(main())
