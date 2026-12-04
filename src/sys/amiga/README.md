<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/amiga: Commodore Amiga (500, OCS) (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=amiga` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: Motorola 68000 at 7.09 MHz (PAL) or 7.16 MHz (NTSC)
- Memory: 512 KiB chip RAM
- Custom chips: Agnus (DMA, copper, blitter), Denise (bitplanes, sprites), Paula (4-channel DMA audio, floppy, interrupts); two 8520 CIAs

## What xspe has for it

- `src/isa/m68k`, model `m68000`

## What is missing, in order

1. The memory map and the custom chip registers at 0xDFF000
2. The DMA slots of each scanline, the copper, the blitter, the bitplanes and sprites, Paula's audio and floppy
3. Kickstart's boot (LLE, from its ROM); AROS's ROM is a free replacement

## Quirks to keep in mind

- The chips share the bus with the CPU by DMA slots: the timing is the machine

## Inputs

- Kickstart ROM (local only), ADF disk images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
