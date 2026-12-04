<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/nds: Nintendo DS (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=nds` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPUs: ARM946E-S (ARMv5TE) at 67 MHz with an MPU and ITCM/DTCM; ARM7TDMI (ARMv4T) at 33 MHz
- Memory: 4 MiB main RAM, VRAM banks mapped by the program, shared WRAM
- Video: two 2D engines (A, B) and a 3D engine (a geometry engine and a rasteriser)
- Media: game cards (encrypted command protocol), a touch screen, Wi-Fi

## What xspe has for it

- `src/isa/a32` with its A32 and T16 encodings (ARMv7-A `a9`, `a57`)

## What is missing, in order

1. ARMv4T and ARMv5TE models of `src/isa/a32` (no Thumb-2, no ARMv6 media instructions; ARMv5TE adds CLZ, BLX, QADD..., LDRD/STRD, the DSP multiplies)
2. The ARM946E-S's CP15: MPU regions, the TCMs and their placement
3. The memory map of both CPUs, VRAM bank mapping, IPC FIFO, DMA, timers, interrupts
4. The 2D engines, then the 3D engine
5. The BIOS calls (SWI) as HLE, or the BIOS run LLE

## Quirks to keep in mind

- ARMv4T's interworking: BX switches state, a load to PC does not on ARMv4T but does on ARMv5T
- The ARM9's data aborts and the unaligned loads' rotation (pre-ARMv6)
- The two CPUs' clocks: the ARM9 runs at twice the ARM7's

## Inputs

- The BIOS and firmware (local only), game images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
