<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/gb: Nintendo Game Boy (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=gb` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU's ISA is not in xspe.

## The hardware

- CPU: Sharp SM83 (in the LR35902 SoC) at 4.19 MHz: an 8080/Z80-like ISA of its own
- Memory: 8 KiB work RAM, 8 KiB VRAM, 127 bytes of high RAM
- Video: the PPU (backgrounds, a window, 40 sprites); sound: 4 channels
- Cartridges: MBC1, MBC2, MBC3 (with an RTC), MBC5, ...

## What xspe has for it

- Nothing yet.

## What is missing, in order

1. The SM83 (a new ISA area; the Neo Geo's Z80 is a cousin: `src/sys/neogeo`)
2. The memory map, the PPU's modes and its timing, the timer and the divider, the APU, the joypad, the serial port
3. The MBCs

## Quirks to keep in mind

- The boot ROM leaves the registers in a known state; without it, start in that state
- HALT has a bug when an interrupt is pending with IME off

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
