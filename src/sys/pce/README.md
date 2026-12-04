<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/pce: NEC TurboGrafx-16 / PC Engine (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=pce` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: Hudson HuC6280 (a 65C02 derivative) at 7.16 or 1.79 MHz, with an MMU of 8 banks, a timer, the PSG
- Memory: 8 KiB RAM, 64 KiB VRAM
- Video: HuC6270 VDC and HuC6260 VCE

## What xspe has for it

- `src/isa/m6502`: the 65C02 models (`r65c02`, `w65c02s`, ...)

## What is missing, in order

1. A HuC6280 model of `src/isa/m6502`: its added instructions (SXY, SAX, SAY, CLA, CLX, CLY, ST0-ST2, TAM, TMA, the block transfers TII/TDD/TIN/TIA/TAI, CSL, CSH, SET, BSR, TST) and the MMU's 21-bit addresses
2. The VDC (backgrounds, sprites, its VRAM DMA) and the VCE (palette), the PSG, the CD-ROM² system for CD games

## Quirks to keep in mind

- The block transfers run with interrupts held off for their whole length
- SET makes the next ALU instruction work on memory at X, not on A

## Inputs

- HuCard images (local only); the System Card BIOS for CD games (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
