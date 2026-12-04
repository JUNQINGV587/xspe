# src/isa/pdp11: the DEC PDP-11 family

Package `ISA.PDP11`. One description of the PDP-11 CPUs. Each CPU model
is a `defmodel` (`model/<name>.lisp`) and its own ISA on the one state
(`pdp11`), as for the 680x0 and the SuperH. The build loads the models of
`XSPE_PDP11_MODELS` (all by default). A model's differences are
`prop-case`, `feature-case` and `model-case` forms, which ctil resolves
when it transpiles.

Each variant sold is a model of its own, as for the 680x0 (the
maintainer chose this):

| Model | Modes | MMU | Stack limit | JMP R vector | FP | Table (binutils sets) |
|---|---|---|---|---|---|---|
| lsi11 | kernel only | - | - | 4 | - | basic leis mxps |
| lsi11kev | kernel only | - | - | 4 | FIS (KEV11) | basic leis mxps eis fis |
| pdp1134 | kernel, user | KT11-D, 18 bits | fixed 400 | 4 | - | basic leis eis mxps |
| pdp1134f | kernel, user | KT11-D, 18 bits | fixed 400 | 4 | FP11-A | + fpp |
| pdp1145 | kernel, super, user | KT11-C, 18 bits | register | 10 | - | basic leis eis spl |
| pdp1145f | kernel, super, user | KT11-C, 18 bits | register | 10 | FP11-B | + fpp |
| pdp1170 | kernel, super, user | KT11-C, 22 bits | register | 10 | - | basic leis eis spl |
| pdp1170f | kernel, super, user | KT11-C, 22 bits | register | 10 | FP11-C | + fpp |
| j11 | kernel, super, user | KDJ11, 22 bits | fixed 400 | 10 | FP11 (microcode) | basic leis csm eis mfpt mproc mxps spl fpp |

The J-11 has the FP11 set in its microcode [PDP11AH] 6; the FPJ11 only
makes it faster, so it is one model.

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
| `enc.lisp` | the host role's encoders: `pdp11-enc/NAME`, `pdp11-enc-spec`, `pdp11-emit16` |
| `cost.lisp` | each model's instruction times from [PDP11PH] Appendix B (the 11/34A and the 11/70; others a gap) |

## State and the step

R7 is the PC: the `defcontrol` place `npc`, as A32's R15. `gpr` and
`set-gpr` read and write R0-R7; slot 7 of the register file is unused,
and a write of R7 is a branch. The step follows [SIMH]'s loop: serve a
trap request or an interrupt, else fetch, step R7 and execute. A raise
becomes a trap request served before the next instruction.

Aborts are precise (the maintainer chose the kit's rule): the step backs
out the register changes of the addressing modes (`undo`, in MMR1's
form) and sets R7 back to the instruction, so the trap pushes the
instruction's address. MMR1 and MMR2 still record what the hardware
records. The processor itself leaves the registers stepped ([PDP11AH]
Appendix B items 28-30).

The I/O page: the processor's registers (PSW, stack limit, PIRQ,
MMR0-3, the PARs and PDRs) are described; every other I/O page address
is refused (`+refused-iopage+`) until a machine describes its bus.

CSM follows [PDP11AH] Table 5-1 (the maintainer chose the handbook).

## Not described yet (refused, `+refused-undescribed+`)

- FIS (FADD, FSUB, FMUL, FDIV) and the whole FP11 (F and D formats,
  FEC, the -0 and undefined variable traps, vector 244): waiting for
  the shared DEC float formats in core.
- The CIS, the microcode instructions (LDUB, MED, XFC).
- The LSI-11's FMUL/FDIV push of one word under R6 ([PDP11AH] Appendix
  B item 22).
- Timing tables of the LSI-11, the 11/45 and the J-11 (cost.lisp), and
  the FP11's times.
- The host role's tiles: src/isel/p11.lisp and the pair p11p11.lisp
  exist (pair name p11), but no instruction is a tile yet: every
  instruction with a general operand reads it through M-OPERAND, which
  symexec does not see into, and isel's assumptions know register and
  flag fields, not a 6-bit operand specifier (isel_p11: 0 tiles).
