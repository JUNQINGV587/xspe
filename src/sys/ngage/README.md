<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/ngage: Nokia N-Gage (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=ngage` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: ARM920T (ARMv4T) at 104 MHz
- OS: Symbian OS 6.1 with the Series 60 platform
- Display: 176x208, no GPU

## What xspe has for it

- `src/isa/a32` with its A32 and T16 encodings

## What is missing, in order

1. An ARMv4T model of `src/isa/a32` (shared with the GBA's and the DS's ARM7)
2. Symbian as HLE: the E32 image loader (EXE/APP/DLL), the executive calls, the servers (window, file, font) over their client-server IPC
3. The N-Gage's own APIs for games

## Quirks to keep in mind

- Games are Symbian applications: Symbian's HLE is the work, as BREW for the Zeebo

## Inputs

- Games, and the phone's ROM only if LLE is wanted (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
