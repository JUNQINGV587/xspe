#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""agcdefs.py - write src/sys/ps5/hle/agcregs.lisp: libSceAgc's register-default tables as data.

    agcdefs.py KYTY-INC MESA-GFX103-JSON OUT

KYTY-INC is KytyPS5's src/libs/agcRegisterDefaults.inc [KYTYPS5] (the tables' values, read
as data); MESA-GFX103-JSON is Mesa's src/amd/registers/gfx103.json [MESAREGS] (the registers'
names, by address). Table 0 holds context registers (address #x28000 + 4 * offset), table 1
SH registers (#xB000 + ...), table 2 UCONFIG registers (#x30000 + ...); table 3 (internal
only) mixes them. Each register line names the Mesa register at that address, or says that
gfx103.json has none there.

The .inc builds three tables with C++ helpers rather than literally; their rules are written
out here, as its comments state them: from version 11 on, table 0's register #x201 has bit 16
set (public v11, and v12, which is v10's tables so patched); internal version 13 is version
11 with table 1's #x81 = 1 and #x101 = 3.

Stops with what it does not understand.
"""
import json
import re
import sys

def main(inc_path, json_path, out_path):
    inc = open(inc_path).read()
    regs = {}
    for m in re.finditer(r'static ShaderRegister (\w+)\[\] = \{(.*?)\};', inc, re.S):
        regs[m.group(1)] = [(int(a, 16), int(b, 16))
                            for a, b in re.findall(r'\{(0x[0-9a-fA-F]+), (0x[0-9a-fA-F]+)\}', m.group(2))]
    u16 = {}
    for m in re.finditer(r'static const uint16_t (\w+)\[\] = \{(.*?)\};', inc, re.S):
        u16[m.group(1)] = [int(x, 16) for x in re.findall(r'0x[0-9a-fA-F]+', m.group(2))]
    u32 = {}
    for m in re.finditer(r'static uint32_t (\w+)\[\] = \{(.*?)\};', inc, re.S):
        u32[m.group(1)] = [int(x, 16) for x in re.findall(r'0x[0-9a-fA-F]+', m.group(2))]

    def patch201(rs):
        return [(o, v | 0x10000 if o == 0x201 else v) for o, v in rs]

    def v13(rs):
        return [(o, 1 if o == 0x81 else 3 if o == 0x101 else v) for o, v in rs]

    def resolve(name):
        if name == 'nullptr':
            return None
        m = re.fullmatch(r'(g_agc_public_reg_defaults_v\d+)_tbl0_effective\.data\(\)', name)
        if m:
            src = {'g_agc_public_reg_defaults_v11': 'g_agc_public_reg_defaults_v11_tbl0_regs',
                   'g_agc_public_reg_defaults_v12': 'g_agc_public_reg_defaults_v10_tbl0_regs'}[m.group(1)]
            return patch201(regs[src])
        if name == 'g_agc_internal_reg_defaults_v13_tbl1_regs.data()':
            return v13(regs['g_agc_internal_reg_defaults_v11_tbl1_regs'])
        for t in (regs, u16, u32):
            if name in t:
                return t[name]
        sys.exit(f'agcdefs: no table {name}')

    tables = {}
    for m in re.finditer(r'static CompactRegisterDefaults (\w+) = \{(.*?)\};', inc, re.S):
        items = [x.strip() for x in m.group(2).split(',') if x.strip()]
        if len(items) != 18:
            sys.exit(f'agcdefs: {m.group(1)} has {len(items)} fields, not 18')
        t = {'regs': [], 'ptrs': [], 'counts': []}
        for k in range(4):
            r, rn, p, pn = items[4 * k:4 * k + 4]
            rv, pv = resolve(r), resolve(p)
            rn, pn = int(rn, 0), int(pn, 0)
            if (rv is None) != (rn == 0) or (pv is None) != (pn == 0) or (rv and len(rv) != rn) or (pv and len(pv) != pn):
                sys.exit(f'agcdefs: {m.group(1)} table {k}: counts do not match')
            if pv and max(pv) >= rn:
                sys.exit(f'agcdefs: {m.group(1)} table {k}: a pointer past its registers')
            t['regs'].append(rv or [])
            t['ptrs'].append(pv or [])
        ty, tn = resolve(items[16]), int(items[17], 0)
        if len(ty) != 3 * tn:
            sys.exit(f'agcdefs: {m.group(1)}: {len(ty)} type words for {tn} types')
        t['types'] = ty
        tables[m.group(1)] = t

    order = {}
    for kind in ('public', 'internal'):
        m = re.search(r'static CompactRegisterDefaults\* g_agc_%s_reg_defaults_by_version\[\] = \{(.*?)\};' % kind, inc, re.S)
        names = re.findall(r'&(\w+)', m.group(1))
        if len(names) != 14:
            sys.exit(f'agcdefs: {kind}: {len(names)} versions, not 14')
        order[kind] = names

    d = json.load(open(json_path))
    names = {x['map']['at']: x['name'] for x in d['register_mappings'] if x['map']['to'] == 'mm'}
    bases = [0x28000, 0xB000, 0x30000]

    def regname(k, o):
        if k < 3:
            return names.get(bases[k] + 4 * o, '(no name in gfx103.json)')
        found = [f'{n} {names[b + 4 * o]}' for n, b in zip(('cx', 'sh', 'uc'), bases) if b + 4 * o in names]
        return ', '.join(found) or '(no name in gfx103.json)'

    used = []
    for kind in ('public', 'internal'):
        for n in order[kind]:
            if n not in used:
                used.append(n)
    out = []
    w = out.append
    w(';;;; agcregs.lisp - libSceAgc\'s register-default tables (sceAgcGetRegisterDefaults2, ...Internal) as data.')
    w(';;;; SPDX-License-Identifier: GPL-3.0-or-later')
    w(';;;;')
    w(';;;; Generated by tools/agcdefs/agcdefs.py from KytyPS5\'s src/libs/agcRegisterDefaults.inc')
    w(';;;; [KYTYPS5] and Mesa\'s src/amd/registers/gfx103.json [MESAREGS]; do not edit. Every value is')
    w(';;;; *unverified*: it rests on KytyPS5 alone. The offsets are checked against Mesa: each line names')
    w(';;;; the register at its address (table 0 context, #x28000 + 4 * offset; table 1 SH, #xB000 + ...;')
    w(';;;; table 2 UCONFIG, #x30000 + ...; table 3 any of them), or says that gfx103.json has none.')
    w(';;;;')
    w(';;;; *AGC-DEFS*, one table after another: the register counts of tables 0..3, their pointer')
    w(';;;; counts, the type count; the registers (offset, value); the pointers (indices into their')
    w(';;;; table\'s registers); the types (three words each). *AGC-DEF-AT*: where version V\'s table')
    w(';;;; starts, public V at V, internal V at 14 + V.')
    w('')
    w('(in-package :sys.ps5)')
    w('')
    flat, starts = [], {}
    body = []
    for n in used:
        t = tables[n]
        starts[n] = len(flat)
        head = [len(r) for r in t['regs']] + [len(p) for p in t['ptrs']] + [len(t['types']) // 3]
        flat += head
        body.append(f'  ;; {n[6:]}: registers {head[0:4]}, pointers {head[4:8]}, types {head[8]}')
        body.append('  ' + ' '.join(f'{x}' for x in head))
        for k in range(4):
            for o, v in t['regs'][k]:
                flat += [o, v]
                body.append(f'  #x{o:04X} #x{v:08X}   ; {k} {regname(k, o)}')
        for k in range(4):
            if t['ptrs'][k]:
                flat += t['ptrs'][k]
                body.append(f'  ;; table {k}\'s pointers')
                ps = t['ptrs'][k]
                for i in range(0, len(ps), 16):
                    body.append('  ' + ' '.join(str(x) for x in ps[i:i + 16]))
        flat += t['types']
        body.append('  ;; types')
        ty = t['types']
        for i in range(0, len(ty), 6):
            body.append('  ' + ' '.join(f'#x{x:08X}' for x in ty[i:i + 6]))
    at = [starts[n] for n in order['public']] + [starts[n] for n in order['internal']]
    w(f"(declaim (type (simple-array u32 ({len(flat)})) *agc-defs*) (type (simple-array u32 (28)) *agc-def-at*))")
    w(f"(defparameter *agc-defs* (make-array {len(flat)} :element-type 'u32 :initial-contents '(")
    out += body
    w('  )))')
    w('')
    w(';; public versions 0..13, then internal versions 0..13 (the .inc\'s by-version lists)')
    w(f"(defparameter *agc-def-at* (make-array 28 :element-type 'u32 :initial-contents '({' '.join(map(str, at))})))")
    open(out_path, 'w').write('\n'.join(out) + '\n')

if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
