<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/gbc: Nintendo Game Boy Color (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=gbc` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU's ISA is not in xspe.

## The hardware

- CPU: the Game Boy's SM83 with a double-speed mode (8.39 MHz)
- Memory: 32 KiB work RAM in banks, 16 KiB VRAM in two banks
- Video: the Game Boy's PPU with colour palettes and a second tile attribute map; HDMA

## What xspe has for it

- Nothing yet.

## What is missing, in order

1. The Game Boy first (`src/sys/gb`, a skeleton); the Color as a machine on it (`XSPE_MACHINE_BASE sys/gb`, as the PS5 on `sys/orbis`)
2. The double-speed switch (STOP with KEY1), the banked memories, the palettes, HDMA

## Quirks to keep in mind

- The Color runs Game Boy games in a compatibility mode with palettes the boot ROM picks

## Inputs

- Game images (local only); the boot ROM is optional (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
