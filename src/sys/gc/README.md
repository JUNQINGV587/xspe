<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/gc: Nintendo GameCube (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=gc` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the ISA is in xspe, this CPU's model is not.

## The hardware

- CPU: IBM Gekko (PowerPC 750CXe-derived) at 486 MHz, 32-bit, with paired singles
- Memory: 24 MiB 1T-SRAM, 16 MiB ARAM (audio)
- GPU: ATI Flipper (the GX pipeline, TEV), 3 MiB embedded
- Audio: a custom 16-bit DSP (Macronix)

## What xspe has for it

- `src/isa/ppc`: 64-bit PowerPC with VMX, models `cell` and `ppc64le`

## What is missing, in order

1. A 32-bit PowerPC 750 model of `src/isa/ppc`: the 32-bit mode, BATs and the segment registers, HID0-2
2. Gekko's own: paired singles (ps_*), the quantized loads and stores (psq_l, psq_st) and their GQRs, the locked cache and its DMA, the write-gather pipe
3. The memory map, the processor interface, the video interface, the DSP interface, EXI, SI
4. Flipper's GX as a guest GPU (the command processor, XF, BP, the TEV stages)
5. The DSP's ISA (a new ISA area), or audio HLE of its microcodes

## Quirks to keep in mind

- Paired singles round to single precision on each operation; ps_ instructions see the FPR's two halves
- Games write GX commands to the write-gather pipe at 0xCC008000

## Inputs

- The IPL only for an LLE boot (local only); game images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
