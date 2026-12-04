<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/a2600: Atari 2600 (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=a2600` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: MOS 6507 (a 6502 with 13 address lines, no interrupts) at 1.19 MHz
- Memory: 128 bytes of RAM in the RIOT (6532), which also has the I/O ports and a timer
- Video and sound: the TIA, raced by the program line by line (no frame buffer)
- Cartridges: 4 KiB, larger ones bank-switched (F8, F6, F4, E0, 3F, ...)

## What xspe has for it

- `src/isa/m6502`, model `mos6507`

## What is missing, in order

1. The memory map with its mirrors (13 bits), the RIOT, the TIA (its WSYNC, the object positions, the collisions)
2. The bank-switching schemes, detected by size or named

## Quirks to keep in mind

- The program times itself to the TIA's colour clocks: the CPU must be cycle-exact with the TIA (3 colour clocks per CPU cycle)

## Inputs

- Cartridge images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
