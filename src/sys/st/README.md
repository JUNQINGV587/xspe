<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/st: Atari ST (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=st` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: Motorola 68000 at 8 MHz
- Memory: 512 KiB to 4 MiB
- Video: the Shifter (320x200 in 16 colours, 640x200 in 4, 640x400 mono); the GLUE and MMU chips
- Also: YM2149 sound, MFP 68901 (timers, interrupts), ACIA 6850 for the keyboard (an HD6301 controller), WD1772 floppy

## What xspe has for it

- `src/isa/m68k`: every 68k variant, model `m68000`

## What is missing, in order

1. The memory map (ROM at 0xFC0000 or 0xE00000), the bus errors of unmapped addresses
2. The Shifter, the MFP's timers, the YM2149, the ACIA and the keyboard controller, the floppy controller
3. TOS's boot (LLE, from its ROM); an HLE of TOS's GEMDOS/BIOS/XBIOS traps is possible for programs

## Quirks to keep in mind

- The 68000's cycle counts matter: demos time their code to the Shifter's scanlines

## Inputs

- TOS ROM (local only), disk images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
