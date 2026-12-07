<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/neogeo: SNK Neo Geo (MVS / AES) (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=neogeo` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU's ISA is not in xspe.

## The hardware

- CPUs: Motorola 68000 at 12 MHz; Zilog Z80 at 4 MHz for sound
- Video: the LSPC (sprites only: 380 sprites, a fixed layer); 64 KiB VRAM (to check)
- Sound: YM2610

## What xspe has for it

- `src/isa/m68k`, model `m68000`

## What is missing, in order

1. The Z80 (a new ISA area; the Game Boy's GBSM83 is a cousin, `src/sys/gb`)
2. The memory map, the cartridge's banks, the LSPC, the YM2610
3. The BIOS's boot (LLE)

## Quirks to keep in mind

- Cartridges are several ROMs (P, S, M, V, C); C ROMs' sprite data is interleaved

## Inputs

- The BIOS (local only), game ROMs (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
