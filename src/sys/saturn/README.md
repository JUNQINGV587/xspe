<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/saturn: Sega Saturn (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=saturn` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPUs: two Hitachi SH-2 (SH7604) at 28.6 MHz; a Motorola 68EC000 at 11.3 MHz for sound; the SCU's DSP; an SH-1 in the CD block
- Video: VDP1 (sprites, distorted quads) and VDP2 (backgrounds, rotation)
- Sound: Yamaha SCSP
- Memory: 2 MiB work RAM, plus VRAM and sound RAM

## What xspe has for it

- `src/isa/sh`: SH-1, SH-2, SH-3, SH-4 (models `sh1`, `sh2`)
- `src/isa/m68k` (the 68EC000 runs the 68000's ISA: model `m68000`)

## What is missing, in order

1. The memory map of both SH-2s (the cache-through mirrors), the SH7604's on-chip devices (DMA, the division unit, FRT, WDT)
2. The SCU (its DMA, interrupts, its DSP: a new ISA area)
3. VDP1 and VDP2, the SCSP
4. The CD block (its SH-1 LLE, or HLE of its commands)

## Quirks to keep in mind

- The two SH-2s share the bus; the master and slave communicate through FRT input capture

## Inputs

- The BIOS (local only), disc images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
