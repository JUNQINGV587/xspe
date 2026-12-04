<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/wiiu: Nintendo Wii U (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=wiiu` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: IBM Espresso: 3 PowerPC 750-derived cores at 1.24 GHz with paired singles
- Memory: 2 GiB DDR3 (1 GiB for games), 32 MiB MEM1 (eDRAM)
- GPU: AMD Latte (R700-derived, TeraScale); Starbuck: an ARM926EJ-S running IOSU
- OS: Cafe OS; executables are RPX/RPL (ELF-based)

## What xspe has for it

- `src/isa/ppc` (64-bit, VMX)
- `src/isa/a32`

## What is missing, in order

1. Espresso: a multi-core model of the GameCube's PowerPC 750 work (`src/sys/gc`)
2. Cafe OS as HLE: the RPX/RPL loader, coreinit, gx2, the other libraries by export name
3. Latte as a guest GPU: GX2's command buffers (PM4-like) and the R700 shader ISA (a new ISA area)
4. IOSU as HLE; Starbuck LLE only if needed

## Quirks to keep in mind

- RPX sections are zlib-compressed; RPL imports are by library and name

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
