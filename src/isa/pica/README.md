<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# PICA: the 3DS's GPU (the DMP PICA200)

Package `ISA.PICA`. The PICA200 has two parts that xspe describes here:

- its **shader units**, which run the vertex shader and the geometry
  shader: 32-bit instruction words over vec4 registers of floats, one
  vertex (or one primitive) per run;
- its **command processor**, which reads command lists of register writes
  from memory: the registers are the GPU state, and some writes act (a draw,
  an upload, a jump to another list).

Sources ([SCARLETNX], [AZAHAR], [NIHSTRO], [3DBREW], `docs/refs.md`):
ScarletNX's `src/3ds/gpu` (pica.decode, pica.c, shader.c, its port of
Azahar's PICA core and shader interpreter, with nihstro's instruction
formats). No document of DMP is used. What no source gives is marked
*(unverified)* in the files; what is from memory is cited [3DBREW] and
marked *(unverified)*.

| File | What |
|---|---|
| `state.lisp` | `defisa pica`, one shader unit: the program memory (4096 words), 128 operand descriptors, 96 float uniforms, 16 bool and 4 int uniforms, the inputs, temporaries, the two output banks, a0.x a0.y aL, the conditional codes, the IF/CALL/LOOP stacks, the emitter's fields; `defregs`, `defexceptions`, `defcontrol` |
| `float.lisp` | float24, float16, float20, float31 to f32 (Azahar's `Float<M,E>::FromRaw`); the PICA's multiply (`pica-mul-lane`: 0 * inf = +0); MOVA's conversion |
| `ops.lisp` | `defpica`; the operands: the registers a source field reaches, the uniforms through an address register, the operand descriptor's swizzles, negations and mask (`pica-operand-value`, a `defvec`); `pica-src`, `pica-write`; the conditions of format 2 |
| `sem.lisp` | the 39 instructions of pica.decode: arithmetic (formats 1, 1i, 1c, 5, 5i) and flow control (formats 2, 3) |
| `exec.lisp` | the decoder, the executor, `pica-step` with the scopes' closing, `pica-run` |
| `asm.lisp` | `pica-assemble`, `pica-opdesc-word`, `pica-disassemble` |

## The choice: committed Lisp, written from pica.decode

The encodings are committed Lisp (the DEFPICA strings), written from
ScarletNX's `pica.decode` by hand, not scaffolded with `tools/sailscaf`
(the reasons are those of `src/isa/usse`):

- `pica.decode` is a QEMU decodetree file (formats, argument sets), which
  sailscaf does not read, and it has 39 patterns: a generator is more code
  than the table.
- ScarletNX's `sail/pica.sail` describes its SPIR-V translator (variables,
  `IfBegin`, `CallSub`, `Untranslated`), not the unit's state: its
  operations are the translator's back end (`pica_spirv.h`), so
  sailscaf's stubs would give nothing that `shader.c` does not give
  better.
- A build-time table needs `XSPE_SCARLETNX_DIR` in every build.

`pica_sem` checks every opcode against nihstro's table and that each
encoding decodes to itself.

## The model

A value is core's VEC4 (four f32 lanes, x in lane 0). The registers are
stored as four words, x first, as `src/core/shade.lisp` stores them.

Choices *(unverified)*, which the maintainer can change:

- **f32, not float24.** The values are f32, as Azahar and ScarletNX compute.
  The hardware computes with float24 (a 16-bit mantissa) [3DBREW]
  *(unverified)*: uploads and immediate attributes in float24 are converted
  to f32 exactly, but no result is rounded to float24. Rounding each result
  (with `fround-parts` to 17 bits of precision and 7 of exponent) is a
  change of `pica-write`; it would make the reference interpreter differ
  from the SPIR-V translation, which computes in f32.
- the PICA's multiply (0 * inf = +0, in MUL, DP*, MAD) [SCARLETNX];
- MAX is `a > b ? a : b`, MIN `a < b ? a : b` (the NaN results ScarletNX
  says the hardware gives);
- a dot product sums from +0 in order, each step rounded;
- RCP, RSQ, EX2 and LG2 compute on x and write every enabled component;
  RSQ is `1 / sqrt(x)`, rounded twice;
- the scopes close in the order CALL, IF, LOOP; the stacks drop their
  oldest entry when full; a fourth CALL closing at once leaves the pc;
- a word of no instruction does nothing (counted in `pica-unknown`).

## Not done

- DST, DSTI, LITP: neither ScarletNX nor Azahar gives what they compute.
  A program that runs one stops with `:unsupported` and `pica-why`
  (`+why-dst+`, `+why-litp+`).
- The geometry shader's emitter is a hook (`pica-emit`): the command
  processor defines it again.

## Tests

| Test | What |
|---|---|
| `pica_sem` | the decoder, the opcodes against nihstro's, the float formats, each instruction on hand-computed values, the flow control (IF, LOOP, BREAKC, CALL, CALLU, JMPU), the address registers |
| `pica_prog`, `lower_pica` | a vertex shader of our own (a matrix transform, a colour, a loop), evaluated and lowered to C: the same output |
