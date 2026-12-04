# src/isa/sh: the Hitachi/Renesas SuperH family

Package `ISA.SH`. One description of the SuperH CPUs. Each CPU model is a
`defmodel` (`model/<name>.lisp`) and its own ISA on the one state (`sh`),
as for the 680x0. The build loads the models of `XSPE_SH_MODELS` (all by
default). A model's differences are `prop-case`, `feature-case` and
`model-case` forms, which ctil resolves when it transpiles.

| Model | Level | Byte order | Chips | FPU | MMU |
|---|---|---|---|---|---|
| sh1 | 1 | big | SH7032 class | - | - |
| sh2 | 2 | big | SH7604 (the Saturn's two CPUs) | - | - |

This description is of the CPU only: the instructions, the registers,
delay slots, exception and interrupt entry, reset. The machine supplies
the rest (see "The boundary").

## Files

| File | Contents |
|---|---|
| `package.lisp`, `model.lisp`, `model/*.lisp` | the package, the model properties, the models |
| `state.lisp` | the registers (R0-R15 and the second bank, SR, GBR, VBR, MACH/MACL, PR ...), exceptions, memory and its byte order, the address masks |
| `defsh.lisp`, `gen/opcodes.lisp` | the encodings (generated from binutils by `tools/shgen`), `defsh` and its guards (delay slot, privilege) |
| `alu.lisp` | arithmetic, logic, compare, shifts, multiply, MAC, DIV0/DIV1 |
| `move.lisp` | MOV in every addressing mode, MOVA, the cache hints |
| `flow.lisp` | the branches (delayed and not), RTE, TRAPA, SLEEP, LDC/STC/LDS/STS |
| `exc.lisp` | exception and interrupt entry per level, reset |
| `exec.lisp` | the guest role: executor, decoder, fetch, step, run (`define-sh-cpu`) |
| `asm.lisp` | `sh-assemble`: words from the same encodings, for tests |

## Use

`(<model>-start cpu pc sp)` starts a test program; `(<model>-reset cpu)`
is the processor's power-on reset (level 1 and 2: the PC and R15 from
vectors 0 and 1). `(<model>-step cpu)` and `(<model>-run cpu n)` run it.
The machine asserts an interrupt with `sh-irq` (its level, 1-15) and
`sh-ivec` (level 1 and 2: the vector number; level 3 and 4: the INTEVT
code), or an NMI with `sh-nmi`. `sh-stop` is 0 running, 1 waiting after
SLEEP, 3 refused (`sh-refused` names why).

Delay slots: a delayed branch writes the PC after next (core's
`branch-to`), so the next instruction runs in its slot. BT and BF have no
slot (core's `branch-now`). "PC" in an operand (MOV.L @(disp,PC), BRAF,
the branch targets) is the instruction's address + 4, the branch's
target + 2 in a delay slot (`op-pc`, state.lisp). An interrupt is not
accepted between a delayed branch and its slot.

## The boundary

The CPU core only. These are the machine's, outside this description:

- the SH7604's on-chip modules (Saturn): the INTC (it gives the vector
  number of an interrupt), the DMAC, the FRT, the WDT, the SCI, the
  division unit (DVSR/DVDNT), the BSC, the cache controller (CCR) and its
  address areas (the cache-through, purge, address and data arrays);
- the bus behind the address mask (level 1 and 2: an address below
  `#x40000000` is masked with `#xC7FFFFFF`, as the SH7604 and SH7032 see it
  [MAME]; above it the full address goes to the bus, where the machine
  maps the on-chip modules).

## HLE and LLE

`XSPE_MODE` selects with `build-case`. The LLE build alone has:

- the address error of a misaligned access (word or longword) and of an
  odd PC (`align-check`, state.lisp).

## Not described yet (named)

- the SH-2E, SH2-DSP, SH-2A, SH-3E, SH3-DSP, SH-4A, SH4AL-DSP (binutils'
  other architecture sets): no model;
- the SH-2's cache: the cache-through and purge areas are the machine's
  bus (see "The boundary").

## Regenerating gen/

`cmake -DXSPE_REGEN=ON` builds `tools/shgen` with binutils (cmake/deps.cmake)
and the test `sh_regen`; `ninja sh-regen` rewrites `gen/opcodes.lisp`.

## Tests

`tests/isa/sh`: `sh_sem` (hand-worked values per model), `sh_enc` (every
table encoding of every model, every 16-bit word, hand-checked words),
`sh_prog` and `lower_sh` (a program evaluated and lowered to C).
