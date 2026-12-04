<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/gba: Nintendo Game Boy Advance (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=gba` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: ARM7TDMI (ARMv4T) at 16.78 MHz
- Memory: 32 KiB IWRAM (32-bit bus), 256 KiB EWRAM (16-bit bus), 96 KiB VRAM, 1 KiB palette, 1 KiB OAM
- Video: tile modes 0-2 and bitmap modes 3-5, sprites, affine backgrounds
- Also: 4 DMA channels, 4 timers, the Game Boy's sound channels plus two DMA sound channels; an SM83 for Game Boy software (see `src/sys/gbc`)

## What xspe has for it

- `src/isa/a32` with its A32 and T16 encodings (ARMv7-A `a9`, `a57`)

## What is missing, in order

1. An ARMv4T model of `src/isa/a32`
2. The memory map with its wait states (the cartridge's are set by WAITCNT), the open bus
3. The PPU (the scanline renderer), DMA, timers, interrupts, the APU
4. The BIOS calls (SWI 0x00-0x2A) as HLE; or the BIOS run LLE

## Quirks to keep in mind

- Most games run Thumb code from the cartridge: the 16-bit bus's wait states decide their speed
- Reads of unmapped memory give the open bus (the last fetched opcode)
- Unaligned loads rotate (ARMv4T)

## Inputs

- Games (local only); the BIOS only for an LLE run (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
