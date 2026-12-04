<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/wii: Nintendo Wii (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=wii` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: IBM Broadway (Gekko's successor) at 729 MHz
- Memory: 24 MiB 1T-SRAM (MEM1), 64 MiB GDDR3 (MEM2)
- GPU: ATI Hollywood (Flipper's design); Starlet: an ARM926EJ-S (ARMv5TEJ) running IOS
- Shares most of its design with `src/sys/gc` (a skeleton)

## What xspe has for it

- `src/isa/ppc` (64-bit, VMX)
- `src/isa/a32` (for Starlet, with an ARMv5TE model)

## What is missing, in order

1. The GameCube's work first (`src/sys/gc`): Broadway is Gekko with more of the same
2. IOS as HLE: its resource managers (/dev/fs, /dev/es, /dev/di, /dev/usb, ...) over IPC
3. MEM2 and Hollywood's registers, the AES and SHA engines
4. Starlet LLE (ARMv5TE) only if HLE is not enough

## Quirks to keep in mind

- Disc images are encrypted: the common key is needed (local only)

## Inputs

- The common key, NAND image for LLE, game images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
