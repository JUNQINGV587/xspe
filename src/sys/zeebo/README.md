<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/zeebo: Zeebo (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=zeebo` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- SoC: Qualcomm MSM7201A: ARM1136EJ-S (ARMv6) at 528 MHz for applications, ARM926EJ-S for the modem
- GPU: Adreno 130 (OpenGL ES 1.x)
- OS: BREW (Qualcomm's Binary Runtime Environment for Wireless)
- Memory: 160 MiB RAM, 1 GiB NAND (to check)

## What xspe has for it

- `src/isa/a32` (ARMv7-A `a9`, ARMv8 AArch32 `a57`)

## What is missing, in order

1. An ARMv6 model of `src/isa/a32` (ARM1136: ARMv6 with the media instructions, no Thumb-2 beyond what ARMv6 has, VFPv2)
2. BREW as HLE: its module loader (MOD files) and its interfaces (IShell, IDisplay, ...)
3. The Adreno 130's GLES 1.x as a guest API (as `src/isa/vk` describes Vulkan for the RSX)

## Quirks to keep in mind

- Games are BREW applications: an HLE of BREW's interfaces is the main work, not the SoC

## Inputs

- Games and the system's files (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
