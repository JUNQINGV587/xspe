<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/x360: Microsoft Xbox 360 (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=x360` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: IBM Xenon: 3 64-bit PowerPC cores at 3.2 GHz, 2 threads each, with VMX128
- Memory: 512 MiB GDDR3, unified
- GPU: ATI Xenos (unified shaders) with 10 MiB eDRAM
- OS: the Xbox 360 kernel; executables are XEX

## What xspe has for it

- `src/isa/ppc`: 64-bit PowerPC with VMX; the `cell` model (the PS3's PPU, also IBM, also in-order)

## What is missing, in order

1. A Xenon model of `src/isa/ppc`: VMX128 (128 vector registers, its own encodings, the D3D pack/unpack and dot products)
2. The XEX loader (encryption and compression of its basefile, imports by ordinal)
3. The kernel's exports (xboxkrnl.exe, xam.xex) as HLE, by ordinal
4. Xenos as a guest GPU: its command buffers (PM4) and its shader microcode (a new ISA area)

## Quirks to keep in mind

- The cell model's PPU and Xenon are close: start from it
- Xenon's memory is big-endian; textures are tiled

## Inputs

- Keys and game images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
