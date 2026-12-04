<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/s20p: Samsung Galaxy S20+ 5G (Snapdragon 865) (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=s20p` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- SoC: Qualcomm Snapdragon 865 (SM8250): Kryo 585 (1 Cortex-A77-based at 2.84 GHz, 3 at 2.42 GHz, 4 Cortex-A55-based at 1.8 GHz), ARMv8.2-A
- GPU: Adreno 650; DSP: Hexagon 698
- Memory: 12 GiB LPDDR5
- The Snapdragon variant is the US, Chinese and Korean model (SM-G986U and others); the international S20+ uses an Exynos 990 (to check per model number)

## What xspe has for it

- `src/isa/a64` (AArch64 at EL0 only)
- `src/sys/android` (a skeleton) for the OS's HLE side

## What is missing, in order

1. LLE: AArch64 at EL1, EL2 and EL3 (system registers, MMU, exceptions, GIC, generic timer), ARMv8.2's extensions
2. The boot chain: PBL (in ROM), XBL, the TrustZone OS (QSEE), ABL, then Linux
3. The SoC's devices: the SMMU, UFS storage, the clock and power controllers
4. The Adreno 650's command streams and its shader ISA (a new ISA area); the Hexagon DSP (a new ISA area)

## Quirks to keep in mind

- The boot ROM, firmware images and keys are required and are the user's (local only, never in git)
- Secure boot checks signatures at every stage

## Inputs

- The boot ROM, the phone's firmware images and keys (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
