<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/ctr: Nintendo 3DS (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=ctr` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPUs: ARM11 MPCore (ARMv6K), 2 cores at 268 MHz (New 3DS: 4 at 804 MHz); ARM946E-S (ARMv5TE) for security; ARM7TDMI for DS and GBA software
- Memory: 128 MiB FCRAM (New 3DS: 256), 6 MiB VRAM
- GPU: DMP PICA200
- OS: Horizon (the 3DS's; not the Switch's `src/sys/horizon`, though related)

## What xspe has for it

- `src/isa/a32` (ARMv7-A `a9`, `a57`)

## What is missing, in order

1. An ARMv6K model of `src/isa/a32` (ARM11 MPCore: ARMv6 media instructions, LDREX/STREX of every size, VFPv2)
2. An HLE of the 3DS's Horizon: its SVCs and its services over IPC (fs, gsp, hid, apt, ...); the loader of NCCH/ExeFS/CXI
3. PICA200 as a guest GPU: its command lists and its vertex shader ISA (a new ISA area)
4. LLE of the ARM9 and its crypto only if HLE is not enough

## Quirks to keep in mind

- Game images are encrypted: AES keys are needed (local only)
- The services' IPC command headers say how many normal and translate parameters follow

## Inputs

- AES keys and game images (local only, never in git)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
