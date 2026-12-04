<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/c64: Commodore 64 (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=c64` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: MOS 6510 at 0.985 MHz (PAL) or 1.023 MHz (NTSC), with its I/O port at 0x00/0x01 for banking
- Memory: 64 KiB RAM; ROMs: BASIC, KERNAL, the character set
- Chips: VIC-II (video, it steals cycles: bad lines), SID (sound), two CIA 6526
- The 1541 drive has a 6502 of its own

## What xspe has for it

- `src/isa/m6502`, models `mos6510` (and `mos8500`, `mos8502` for later machines)

## What is missing, in order

1. The memory map and its banking (the 6510's port, the PLA)
2. VIC-II (cycle-exact, with the bad lines and the sprites' DMA), SID, the CIAs
3. The 1541 (its 6502, its VIA chips, the GCR disk) for disk images

## Quirks to keep in mind

- VIC-II takes the bus on bad lines: the CPU stalls; demos rely on it

## Inputs

- The ROMs (local only), program and disk images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
