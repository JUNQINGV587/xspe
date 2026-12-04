<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/jaguar: Atari Jaguar (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=jaguar` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU's ISA is not in xspe.

## The hardware

- CPUs: Motorola 68000 at 13.3 MHz; Tom (a 32-bit RISC GPU at 26.6 MHz, the object processor, the blitter); Jerry (a 32-bit RISC DSP, sound)
- Memory: 2 MiB

## What xspe has for it

- `src/isa/m68k`, model `m68000`

## What is missing, in order

1. The Jaguar's RISC ISA (Tom's and Jerry's: 64 registers in two banks; a new ISA area), with its pipeline hazards
2. The object processor and the blitter (the GPU part, if quick once the RISC is there)
3. The memory map, the boot ROM's check of the cartridge

## Quirks to keep in mind

- The RISC's delayed jumps and its MOVEI's word order
- Games run most of their work on Tom and Jerry, not the 68000

## Inputs

- The boot ROM (local only), cartridge images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
