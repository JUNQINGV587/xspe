<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# USSE: the PS Vita's GPU shaders

Package `ISA.USSE`. The SGX543 of the PS Vita runs vertex and fragment
programs on its USSE: 64-bit instruction words, one invocation (a vertex,
a pixel) per instance. The description holds one invocation's state, every
encoding and its semantics, a reference interpreter and the GXP program
format.

Sources ([SCARLETNX], [VITA3K], `docs/refs.md`): ScarletNX's
`src/vita/gpu/usse.decode`, `sail/usse*.sail` and `usse.c` (its port of
Vita3K's translator), and Vita3K's patterns and translator for what
ScarletNX does not have (SOP3, the VLDST store, SMP queries). No document
of the SGX from Imagination is used. What no source gives is marked
*(unverified)* in the files.

| File | What |
|---|---|
| `state.lisp` | `defisa usse`, the state: the banks temp, pa, sa, out (256 words each), fpi (the internal registers, 4 of 4 words), the predicates P0-P3, the index registers, the link register; `defregs`, `defexceptions` (`:illegal`, `:unsupported`), `defcontrol`, `defmem` |
| `ops.lisp` | the operand model: bank decode, doubled registers, internal registers, the FPCONSTANT tables, swizzles, types, loads, stores, conversions, repeats |
| `defusse.lisp` | `defusse`, the forms of a body (`usse-src`, `usse-srcc`, `usse-vec-write`, `usse-int-write`), the texture and derivative hooks |
| `semf.lisp` | VMAD, VMAD2, V32NMAD and V16NMAD (an encoding for each ALU operation), VDP, VCOMP (one for each operation), VDUAL |
| `semd.lisp` | VMOV, VPCK, LIMM, SMLSI, SMBO, PHAS, NOP, SPEC |
| `semi.lisp` | VBW (one encoding for each operation), SOP2, SOP2M, SOP3, I16MAD, I32MAD, I32MAD2; I8MAD and I8MAD2 decode and are refused |
| `semt.lisp` | VTST, VTSTMSK |
| `semm.lisp` | VLDST (loads and stores of guest memory), SMP (reads, gathers, queries, cubes), KILL, DEPTHF, BR (and its call form) |
| `exec.lisp` | the decoder, the executor, the guard predicate, `usse-step`, `usse-run` |
| `gxp.lisp` | the GXP program in guest memory: `gxp-parse`, its tables, `gxp-setup`, `gxp-run`, `gxp-hash` |
| `asm.lisp` | `usse-assemble`, `usse-disassemble`, the field helpers of the tests |

## The choice: committed Lisp, written from usse.decode

The encodings are committed Lisp (the DEFUSSE strings), written from
`usse.decode` by hand, not generated at build time and not scaffolded with
`tools/sailscaf`:

- `usse.decode` is a QEMU decodetree file (formats, argument sets, `{ }`
  groups), which sailscaf does not read (it reads the SM53 decode syntax),
  and it has 35 patterns: a generator is more code than the table.
- The Sail of the USSE describes ScarletNX's translator (slots, values,
  `Load`, `Store`), not the hardware state, so sailscaf's stubs give little.
- A build-time table needs `XSPE_SCARLETNX_DIR` in every build, and the
  tests of each ISA run in every build.

`usse_sem` checks the fixed bits of 13 encodings against Vita3K's own
pattern strings (an independent source), and that every word decodes to the
most specific encoding that matches it (the order of usse.decode's groups).

Where one pattern holds several operations that a field selects (NMAD's ALU
operation, VCOMP's, VBW's), each value is its own encoding, so that each
body is one operation that `src/isel/ussespv.lisp` can match.

## The model

A value is a vec4 of 32-bit lanes, component x in lane 0 (core's VEC4):
a float type's components as f32 bits, an integer type's as the integer.
`usse-load` reads the components a mask enables in the slot's type (F32 a
word each, F16 two halves, U8 and I8 four bytes, C10 three 10-bit values,
U16 and I16 two halves), swizzled, with the modifiers; `usse-store` writes
them back. This is ScarletNX's `load` and `store` with the components kept
in their places.

Choices *(unverified)*, which the maintainer can change:

- a multiply-add rounds twice (Vulkan allows GLSL Fma either way);
- MIN and MAX keep the first operand on a NaN;
- float tests are ordered (false on a NaN);
- GLSL's Round in conversions to integers rounds half to even;
- BR with save_link is a call: the link register takes the next instruction;
  no return is described (no pattern in Vita3K);
- SMP's query writes (u, v, trilinear fraction) as unsigned bytes and the
  level as an integer.

## Not done

- I8MAD, I8MAD2: no source gives what they compute. A program with them is
  refused with the name.
- The index registers and the indexed banks as operands, the global
  registers: refused (`:unsupported`, `usse-why`).
- The return from a call.
