# src/isa/pdp11: the DEC PDP-11 family

Package `ISA.PDP11`. One description of the PDP-11 CPUs. Each CPU model
is a `defmodel` (`model/<name>.lisp`) and its own ISA on the one state
(`pdp11`), as for the 680x0 and the SuperH. The build loads the models of
`XSPE_PDP11_MODELS` (all by default). A model's differences are
`prop-case`, `feature-case` and `model-case` forms, which ctil resolves
when it transpiles.

| Model | Modes | MMU | Stack limit | JMP R vector | FP | Table (binutils sets) |
|---|---|---|---|---|---|---|
| lsi11 | kernel only | - | - | 4 | FIS (KEV11) | basic leis mxps eis fis |
| pdp1134 | kernel, user | KT11-D, 18 bits | fixed 400 | 4 | FP11 | basic leis eis mxps fpp |
| pdp1145 | kernel, super, user | KT11-C, 18 bits | register | 10 | FP11 | basic leis eis spl fpp |
| pdp1170 | kernel, super, user | KT11-C, 22 bits | register | 10 | FP11 | basic leis eis spl fpp |
| j11 | kernel, super, user | KDJ11, 22 bits | fixed 400 | 10 | FP11 | basic leis csm eis mfpt mproc mxps spl fpp |

The model sets and register masks are [SIMH]'s (docs/refs.md); each is
named in `model.lisp`.

## Files

| File | Contents |
|---|---|
| `package.lisp`, `model.lisp`, `model/*.lisp` | the package, the model properties, the models |
| `state.lisp` | R0-R7 (R6 SP, R7 PC), the register sets, the stack pointers of each mode, PSW, MMR0-3, PAR/PDR, AC0-AC5, FPS; exceptions; the access macros |
| `defpdp11.lisp`, `gen/opcodes.lisp` | the encodings (generated from binutils by `tools/pdp11gen`), `defpdp11` |
| `mmu.lisp` | relocation (KT11, 18 and 22 bits), the access control, the processor registers in the I/O page, word and byte access, the odd address |
| `ea.lisp` | the eight addressing modes and the PC's modes, MMR1 |
| `alu.lisp` | the double and single operand instructions |
| `eis.lisp` | MUL, DIV, ASH, ASHC |
| `flow.lisp` | branches, SOB, JMP, JSR, RTS, MARK, the traps, RTI/RTT, HALT, WAIT, RESET, SPL, MFPT, the condition code operators, MTPS/MFPS, MFPx/MTPx, CSM, TSTSET, WRTLCK |
| `fpp.lisp` | the FP11: not described yet (refused) |
| `exc.lisp` | the trap requests in priority order, the vectors, the entry, interrupts |
| `exec.lisp` | the guest role: executor, decoder, step, run, start (`define-pdp11-cpu`) |
| `asm.lisp` | `pdp11-assemble`: words from the same encodings, for tests |

## State and the step

R7 is the `defcontrol` npc place: a write to R7 is a branch. The step
follows [SIMH]'s loop: serve a trap request or an interrupt, else fetch,
step R7 and execute. A raise becomes a trap request served before the
next instruction. An abort keeps the register changes the addressing
modes made, as the hardware does (MMR1 records them on MMU models).

## Not described yet (refused, `+refused-undescribed+`)

- FIS (FADD, FSUB, FMUL, FDIV) and the whole FP11 (F and D formats,
  FEC, the -0 and undefined variable traps, vector 244).
- The CIS, the microcode instructions (LDUB, MED, XFC).
- Lowering a program to C (a `lower_` test), the encoders, the costs,
  the host role and the pdp11->pdp11 pair.

## Open questions

See the final report of the branch `pdp11`; each is also a comment at the
place it applies (`model-choice`, "design question").
