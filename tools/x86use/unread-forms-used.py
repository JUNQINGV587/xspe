#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""unread-forms-used.py: the x86 forms an x86-64 program's code uses that src/isa/x86 leaves unread.

  unread-forms-used.py [--src TREE] [--objdump PROGRAM] [--all] BINARY

BINARY is an x86-64 ELF (a program, a module or an object file). PROGRAM (objdump by default: GNU's or LLVM's)
disassembles its code in Intel syntax; each instruction's operands become kinds (xmm, ymm, r64, r32, m8 ...
m256, imm8), and the form it is is the form of src/isa/x86 whose name has its mnemonic and whose operands each
take its kind ("xmm/m128" takes xmm and m128). The forms are TREE's (this checkout by default): those of gen/,
then each defined again in src/isa/x86's own files, which take the generated one's place.

Prints each unread form the code uses, by how often: its count, the first address and why the form is unread
(its :unread). With --all, then each instruction no form is named for, by how often: a row sdmgen did not make
a form of, or a name objdump gives that the SDM does not (VCMPLTSD for VCMPSD with an immediate, an implicit
operand), which is for a look.

Exit 0; 1 when the disassembler fails or BINARY is not x86-64 (its words, or the format it has); 2 on an
argument refused (argparse's words)."""

import argparse
import collections
import os
import re
import subprocess
import sys

MEMORY = {
    "BYTE": "m8",
    "WORD": "m16",
    "DWORD": "m32",
    "QWORD": "m64",
    "TBYTE": "m80",
    "XMMWORD": "m128",
    "YMMWORD": "m256",
    "ZMMWORD": "m512",
}
# what no form describes, and a prefix objdump writes as an instruction of its own
SKIP = ("nop", "nopw", "nopl", "int3", "data16", "cs", "ds", "es", "ss", "fs", "gs", "rex", "rex.w", "lock", "bnd")


def forms_of(tree):
    """{form name: why it is unread, or None}: gen/'s forms, then the ones src/isa/x86's files define again"""
    x86 = os.path.join(tree, "src", "isa", "x86")
    gen = os.path.join(x86, "gen")
    if not os.path.isdir(gen):
        raise SystemExit(f"unread-forms-used.py: {gen} is not a folder: --src names a checkout of xspe")
    forms = {}
    files = [os.path.join(gen, f) for f in sorted(os.listdir(gen)) if f.endswith(".lisp")]
    files += [os.path.join(x86, f) for f in sorted(os.listdir(x86)) if f.endswith(".lisp")]
    for path in files:
        with open(path, encoding="utf-8") as f:
            text = f.read()
        starts = [m.start() for m in re.finditer(r"^\s*\(defx86 ", text, re.M)] + [len(text)]
        for a, b in zip(starts, starts[1:]):
            m = re.match(r'\s*\(defx86 (\S+) "', text[a:b])
            if m:
                u = re.search(r'\(:unread "((?:[^"\\]|\\.)*)"\)', text[a:b])
                forms[m.group(1)] = u.group(1) if u else None
    return forms


def kind(op):
    op = op.strip()
    m = re.match(r"([A-Za-z]+) ptr", op, re.I)  # GNU's XMMWORD PTR, LLVM's xmmword ptr
    if m:
        return MEMORY.get(m.group(1).upper(), "m")
    if re.fullmatch(r"xmm\d+", op):
        return "xmm"
    if re.fullmatch(r"ymm\d+", op):
        return "ymm"
    if re.fullmatch(r"zmm\d+", op):
        return "zmm"
    if re.fullmatch(r"k[0-7]", op):
        return "k"
    if re.fullmatch(r"st(\(\d\))?", op):
        return "st"
    if re.fullmatch(r"r[0-9]+[dwb]|e[a-z]{2}|[a-d][xl]|[sd]il?|[sb]pl?", op):
        return "r32"
    if re.fullmatch(r"r[a-z0-9]+", op):
        return "r64"
    if re.fullmatch(r"0x[0-9a-f]+|\d+", op):
        return "imm8"
    return "?"


def takes(spec, k):
    """does the form's operand SPEC (its name's part: xmm, r/m64, xmm/m128, imm8...) take an operand of kind K?"""
    if spec.startswith("r/m"):
        return k in ("r64", "r32") or (k.startswith("m") and k[1:] == spec[3:])
    for alt in spec.split("/"):
        if (
            alt == k
            or (alt.startswith("imm") and k == "imm8")
            or (alt in ("r32", "r64", "reg") and k in ("r32", "r64"))
        ):
            return True
    return False


def form_of(mn, ops, by_mnemonic):
    hit = None
    for name in by_mnemonic.get(mn, ()):
        parts = name.split("~")[0].split(".")[1:]
        if len(parts) == len(ops) and all(takes(p, k) for p, k in zip(parts, ops)):
            if "~" not in name:
                return name
            hit = hit or name
    return hit


def main(argv):
    p = argparse.ArgumentParser(prog="unread-forms-used.py", description=__doc__.split("\n")[0])
    here = os.path.dirname(os.path.abspath(__file__))
    p.add_argument("--src", default=os.path.dirname(os.path.dirname(here)), help="the xspe checkout (this one)")
    p.add_argument("--objdump", default="objdump", help="the disassembler (objdump)")
    p.add_argument("--all", action="store_true", help="also the instructions no form is named for")
    p.add_argument("binary")
    a = p.parse_args(argv)
    forms = forms_of(a.src)
    by_mnemonic = collections.defaultdict(list)
    for name in forms:
        by_mnemonic[name.split(".")[0]].append(name)
    try:
        # its words in English, whatever the locale: the format line is read
        r = subprocess.run(
            [a.objdump, "-d", "--no-show-raw-insn", "-M", "intel", a.binary],
            capture_output=True,
            text=True,
            env=dict(os.environ, LC_ALL="C"),
        )
    except OSError as e:
        print(f"unread-forms-used.py: {a.objdump} does not run: {e}", file=sys.stderr)
        return 1
    if r.returncode != 0:
        print(f"unread-forms-used.py: {a.objdump} failed ({r.returncode}): {r.stderr.strip()}", file=sys.stderr)
        return 1
    fmt = re.search(r"file format (\S+)", r.stdout)
    if not fmt or fmt.group(1) not in ("elf64-x86-64", "elf64-x86_64"):
        print(
            f"unread-forms-used.py: {a.binary} is {fmt.group(1) if fmt else 'no format objdump names'}, "
            "not elf64-x86-64",
            file=sys.stderr,
        )
        return 1
    used, unnamed, first = collections.Counter(), collections.Counter(), {}
    for line in r.stdout.splitlines():
        m = re.match(r"\s+([0-9a-f]+):\s+(\S+)\s*(.*)", line)
        if not m:
            continue
        addr, mn, rest = m.groups()
        if mn in SKIP or mn.startswith(("rep", "(bad)")):
            continue
        rest = re.sub(r"\s*(#|<).*", "", rest)
        ops = [kind(o) for o in re.split(r",(?![^\[]*\])", rest) if o.strip()]
        name = form_of(mn, ops, by_mnemonic)
        if name is None:
            unnamed[f"{mn} {' '.join(ops)}".strip()] += 1
        elif forms[name] is not None:
            used[name] += 1
            first.setdefault(name, addr)
    for name, n in used.most_common():
        print(f"unread {name}: {n} at 0x{first[name]} ({forms[name]})")
    if a.all:
        for k, n in unnamed.most_common():
            print(f"no form named: {k}: {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
