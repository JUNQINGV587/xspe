<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/dc: Sega Dreamcast (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=dc` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: Hitachi SH-4 (SH7091) at 200 MHz
- Memory: 16 MiB main, 8 MiB VRAM, 2 MiB sound
- GPU: NEC PowerVR2 (CLX2), tile-based, with its tile accelerator; Holly (the system bus)
- Sound: Yamaha AICA with an ARM7DI (ARMv3); media: GD-ROM

## What xspe has for it

- `src/isa/sh`, model `sh4`
- `src/isa/a32` (for the AICA's ARM7, with an ARMv3 model)

## What is missing, in order

1. The memory map (the SH-4's P0-P4 areas), the store queues, the SH-4's on-chip devices
2. Holly's interrupts and DMA, the tile accelerator and the PowerVR2's renderer (the GPU part)
3. The AICA and its ARM7 (an ARMv3 model, as the 3DO's)
4. The GD-ROM; the BIOS's syscalls as HLE, or the BIOS LLE

## Quirks to keep in mind

- The SH-4's FPSCR.SZ and PR switch the FPU's instruction meanings; games flip them often
- Store queues write 32 bytes at once to the tile accelerator

## Inputs

- The BIOS and flash (local only), disc images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
