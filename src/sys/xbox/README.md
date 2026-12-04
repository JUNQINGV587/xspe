<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/xbox: Microsoft Xbox (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=xbox` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: Intel Pentium III (Coppermine-based) at 733 MHz: IA-32 with MMX and SSE
- Memory: 64 MiB, unified
- GPU: NVIDIA NV2A (GeForce 3-derived); MCPX: south bridge, audio (APU), the boot ROM
- OS: a kernel derived from Windows 2000's; executables are XBE

## What xspe has for it

- `src/isa/i386`: IA-32 in flat 32-bit protected mode, a guest and a host, models `i486`, `i586`, `i686`
- `src/isa/x86`: x86-64 from the Intel SDM (its SSE forms)

## What is missing, in order

1. The XBE loader and the kernel's exports (xboxkrnl.exe, by ordinal) as HLE
2. SSE and MMX in the `i686` model if not there yet (to check)
3. NV2A as a guest GPU: its push buffer and its register combiners, vertex programs
4. LLE (the MCPX boot ROM, the BIOS, paging, interrupts, the PCI devices) only after HLE

## Quirks to keep in mind

- Games run in kernel mode, flat; the kernel's exports are thunks the loader fills

## Inputs

- The BIOS and MCPX ROM for LLE, game images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
