#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tools/x86use/unread-forms-used.py on an object file built here (test x86use_unread): a function whose code
uses a form a small tree leaves unread, one it reads and one it has no form for; the same tree with the form
defined again outside gen/; the refusals. Prints OK, or each case that differs.

  test-unread-forms-used.py CC OBJDUMP"""

import os
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True  # the source tree stays as it is
HERE = os.path.dirname(os.path.abspath(__file__))
SCAN = os.path.join(HERE, "unread-forms-used.py")

GEN = """(defx86 vpaddd.xmm.xmm.xmm/m128 "VEX.128.66.0F.WIG FE /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPADDD xmm1, xmm2, xmm3/m128") (:page "PADDB/PADDW/PADDD/PADDQ") (:vlen 128) (:cpuid :avx)
  (setq dest (x86-lanes 32 4 (+ src1 src2))))

(defx86 vpmaskmovd.xmm.xmm.m128 "VEX.128.66.0F38.W0 8C /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm mem 128 :r :mem 128))
  (:asm "VPMASKMOVD xmm1, xmm2, m128") (:page "VPMASKMOV") (:vlen 128) (:cpuid :avx2)
  (:unread "the reason this test gives"))
"""
AGAIN = """;; the form defined again outside gen/, read
(defx86 vpmaskmovd.xmm.xmm.m128 "VEX.128.66.0F38.W0 8C /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm mem 128 :r :mem 128))
  (:asm "VPMASKMOVD xmm1, xmm2, m128") (:page "VPMASKMOV") (:vlen 128) (:cpuid :avx2)
  (setq dest src2))
"""
# VPMASKMOVD twice, VPADDD (read), VPSUBD (no form in the tree)
C = """void f(void *p)
{
    __asm__ volatile("vpaddd %%xmm1, %%xmm2, %%xmm3\\n\\t"
                     "vpmaskmovd (%0), %%xmm1, %%xmm2\\n\\t"
                     "vpsubd %%xmm1, %%xmm2, %%xmm3\\n\\t"
                     "vpmaskmovd 16(%0), %%xmm1, %%xmm2"
                     :
                     : "r"(p)
                     : "xmm2", "xmm3", "memory");
}
"""


def run(*args):
    r = subprocess.run([sys.executable, SCAN, *args], capture_output=True, text=True)
    return r.returncode, r.stdout, r.stderr


def main(cc, objdump):
    bad = []
    with tempfile.TemporaryDirectory() as d:
        gen = os.path.join(d, "src", "isa", "x86", "gen")
        os.makedirs(gen)
        with open(os.path.join(gen, "avx.lisp"), "w") as f:
            f.write(GEN)
        src, obj = os.path.join(d, "f.c"), os.path.join(d, "f.o")
        with open(src, "w") as f:
            f.write(C)
        r = subprocess.run([cc, "-c", "-O1", "-o", obj, src], capture_output=True, text=True)
        if r.returncode != 0:
            print(f"{cc} does not build the object: {r.stderr.strip()}")
            return 1

        rc, out, err = run("--src", d, "--objdump", objdump, obj)
        lines = out.splitlines()
        if rc != 0 or len(lines) != 1 or not lines[0].startswith("unread vpmaskmovd.xmm.xmm.m128: 2 at 0x"):
            bad.append(f"the unread form: exit {rc}, {out!r} {err!r}")
        elif not lines[0].endswith("(the reason this test gives)"):
            bad.append(f"the unread form's reason: {lines[0]!r}")

        rc, out, err = run("--src", d, "--objdump", objdump, "--all", obj)
        if rc != 0 or "no form named: vpsubd xmm xmm xmm: 1" not in out.splitlines() or "vpaddd" in out:
            bad.append(f"--all: exit {rc}, {out!r} {err!r}")

        with open(os.path.join(d, "src", "isa", "x86", "own.lisp"), "w") as f:
            f.write(AGAIN)
        rc, out, err = run("--src", d, "--objdump", objdump, obj)
        if rc != 0 or out != "":
            bad.append(f"the form defined again, read: exit {rc}, {out!r} {err!r}")

        rc, out, err = run("--src", d, "--objdump", objdump, src)
        if rc != 1 or "f.c" not in err:
            bad.append(f"a C source as the binary: exit {rc}, {err!r}")
        rc, out, err = run("--src", os.path.join(d, "none"), "--objdump", objdump, obj)
        if rc != 1 or "is not a folder" not in err:
            bad.append(f"--src of no checkout: exit {rc}, {err!r}")
        rc, out, err = run("--src", d, "--disasm", objdump, obj)
        if rc != 2 or "--disasm" not in err:
            bad.append(f"an unknown option: exit {rc}, {err!r}")
    for b in bad:
        print("FAIL " + b)
    if not bad:
        print("OK")
    return 1 if bad else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("usage: test-unread-forms-used.py CC OBJDUMP", file=sys.stderr)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2]))
