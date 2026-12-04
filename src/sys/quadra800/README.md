<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/quadra800: Apple Macintosh Quadra 800 (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=quadra800` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: Motorola 68040 at 33 MHz (with its FPU and MMU)
- Memory: 8 MiB on board, up to 136 MiB
- Video: on-board (the DAFB, to check); SCSI (NCR 53C96, to check); NuBus slots; ADB
- OS: System 7.1 to Mac OS 8.1

## What xspe has for it

- `src/isa/m68k`, model `m68040`

## What is missing, in order

1. The 68040's MMU and its FPU's coverage in `src/isa/m68k` (to check)
2. The memory map and the devices: the VIA(s), the video, SCSI, ADB, the sound chip, the RTC/PRAM
3. The boot from its ROM (LLE)

## Quirks to keep in mind

- The 68040's FPU lacks the 68881's transcendental instructions: Mac OS traps them to software

## Inputs

- The ROM (local only), disk images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
