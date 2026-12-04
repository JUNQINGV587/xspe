<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/q35: Generic Q35 machine (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=q35` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- Chipset: Intel Q35 (MCH) and ICH9, as QEMU's `q35` machine models it
- CPU: an x86-64 core; devices: PCIe, AHCI (SATA), the LPC bus, HPET, the local and I/O APICs
- Firmware: SeaBIOS or OVMF (EDK II), not part of the machine

## What xspe has for it

- `src/isa/x86`: x86-64 in 64-bit mode from the Intel SDM, a guest and a host
- `src/isa/i386`: flat 32-bit protected mode

## What is missing, in order

1. The x86's system level: real mode, protected mode, long mode, paging, interrupts and exceptions, the MSRs, CPUID
2. The chipset: PCI(e) configuration (ECAM), the APICs, HPET, the PIT and RTC, AHCI, a serial port
3. Firmware loading (a ROM image at the top of 4 GiB) and fw_cfg-style tables if OVMF/SeaBIOS want them

## Quirks to keep in mind

- A machine for running operating systems: it is LLE by nature; there is no HLE layer

## Inputs

- The firmware image (local, or built from its sources), a disk image (local)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
