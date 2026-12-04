<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/xone: Microsoft Xbox One (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=xone` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: AMD Jaguar, 8 cores at 1.75 GHz (x86-64)
- Memory: 8 GiB DDR3 and 32 MiB ESRAM
- GPU: AMD GCN (12 CUs)
- OS: a hypervisor with Windows-based partitions; games run in the game OS

## What xspe has for it

- `src/isa/x86` as a guest (the PS4's Jaguar is the same core: `src/sys/ps4`)
- `src/isa/gcn`: GCN's shader ISA (the PS4's)

## What is missing, in order

1. The executable format and loader of the game OS (to research)
2. The game OS's libraries as HLE (Direct3D 11.x / 12 for Xbox and the system APIs)
3. The GPU's command streams; GCN shaders are already described

## Quirks to keep in mind

- Close to the PS4 in hardware; the OS and its APIs are the work

## Inputs

- Game files and any keys (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
