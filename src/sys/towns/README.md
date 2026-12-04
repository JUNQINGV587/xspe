<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/towns: Fujitsu FM Towns Marty (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=towns` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: Intel 386SX at 16 MHz (16-bit external bus)
- Memory: 2 MiB
- Video: FM Towns graphics: two layers, sprites, a CRTC
- Media: CD-ROM, floppy; sound: YM2612 FM and RF5c68 PCM

## What xspe has for it

- `src/isa/i386`: IA-32 in flat 32-bit protected mode (no real mode, no segments, no paging yet)

## What is missing, in order

1. The x86's system level in `src/isa/i386`: real mode, segmented protected mode, the descriptor tables, interrupts and exceptions, paging (Towns OS and DOS extenders use them)
2. The 386SX model: the 16-bit bus's timing, no FPU
3. The memory map and I/O ports, the video layers and sprites, the CD-ROM controller
4. The boot ROM (LLE)

## Quirks to keep in mind

- Games boot from CD through the ROM; many run under Towns OS with a DOS extender (Phar Lap)

## Inputs

- The system ROMs (local only), CD images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
