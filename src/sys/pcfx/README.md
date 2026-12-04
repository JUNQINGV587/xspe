<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/pcfx: NEC PC-FX (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=pcfx` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU's ISA is not in xspe.

## The hardware

- CPU: NEC V810 (a 32-bit RISC) at 21.5 MHz
- Memory: 2 MiB
- Video: two HuC6270 VDCs, the HuC6261, the KING chip (its RAINBOW motion-JPEG decoder, backgrounds)
- Media: CD-ROM

## What xspe has for it

- Nothing yet.

## What is missing, in order

1. The V810 (a new ISA area: 32 registers, a 16/32-bit encoding, its FPU-like float instructions and bit-string instructions)
2. The memory map, the VDCs (as the PC Engine's), KING and RAINBOW
3. The BIOS's boot (LLE)

## Quirks to keep in mind

- Most games are motion-JPEG video and backgrounds: RAINBOW decoding is the main graphics work

## Inputs

- The BIOS (local only), CD images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
