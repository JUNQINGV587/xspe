<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/threedo: Panasonic 3DO Interactive Multiplayer (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=threedo` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: ARM60, ARMv3, 12.5 MHz (big-endian in the 3DO: to check)
- Memory: 2 MiB DRAM, 1 MiB VRAM
- Custom chips: MADAM (the CEL engine, a 2D quad drawer; DMA; the math co-processor) and CLIO (DSP for audio, timers, I/O)
- Media: 2x CD-ROM

## What xspe has for it

- `src/isa/a32`: A32/T32/T16 from sail-arm, models `a9` (ARMv7-A) and `a57` (AArch32 of ARMv8)

## What is missing, in order

1. An ARMv3 model of `src/isa/a32`: no Thumb, no BX, no halfword or signed loads, no CLZ; MUL/MLA and the long multiplies only where ARMv3M has them; the 26-bit address modes if the 3DO uses them (to check)
2. The memory map, MADAM's CEL engine, CLIO's timers and interrupts
3. CLIO's DSP (a custom ISA of its own)
4. The OS (Portfolio): its kernel and folios, HLE or LLE from its BIOS

## Quirks to keep in mind

- ARMv3's PC reads as the instruction + 8, as later ARMs, but a store of R15 is implementation defined
- The CEL engine's pixel formats and its packed/coded cels

## Inputs

- The BIOS (local only, never in git)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
