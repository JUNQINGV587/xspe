<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/nes: Nintendo Entertainment System

The machine: the 2A03 (src/isa/m6502's `rp2a03` model: the NMOS 6502 core without
decimal mode), its APU, the 2C02 PPU, the controllers and the cartridge. A build with
`-DXSPE_MACHINE=nes` runs it (`build-nes/kit`, docs/run.md). The bar it is built to is
AccuracyCoin's 147 tests, which Amberlith runs (`tools/autotests.py accuracycoin`).

The 2A03 runs in its interpreter, on the machine's bus as the Atari 2600's 6507 does
(`XSPE_M6502_BUS`): each read or write of the CPU is a cycle of twelve master clocks,
in which the PPU makes its dots and the APU its cycle (`mem.lisp`). The machine has no
firmware the games call: hle, mle and lle are the same machine.

## The areas

| File | What it holds |
|---|---|
| `sched.lisp` | the master clock, the CPU's cycles, where each memory sits in guest memory, the IRQ sources |
| `cart.lisp` | the iNES header, NROM, the nametables' wiring, the PRG RAM of a battery-backed board |
| `present.lisp` | the 512 colours from the 2C02's signal, the screen's hash (`--frame-hash`), a frame's end |
| `ppu.lisp` | the PPU's registers, its I/O latch and its decay, its memory, VBlank and the NMI, dot by dot |
| `render.lisp` | the picture dot by dot: the background's fetches and shifters, sprite evaluation, the sprite units, the pixel, sprite 0 hit |
| `apu.lisp` | the frame counter and its IRQ, the channels' length counters, envelopes, sweeps and linear counter, the DMC (timer, output unit, reader, IRQ), `$4015`, the channels' sound and the mixer at 48 kHz |
| `pad.lisp` | the two controllers' shift registers and their strobe |
| `mem.lisp` | the memory map, the data bus, a CPU cycle's clocks and the NMI's sampling, the sprite DMA and the DMC's |
| `boot.lisp` | power on and reset |
| `loop.lisp` | the run loop |
| `show.lisp` | the screen through the presenter (the binary's) |
| `main.lisp` | the binary's entry: its options, boot, a frame's run, the status and the summary |

## The facts and where they come from

Each fact is [NESDEV]'s (docs/refs.md) unless a file names another; the files name the
page they used. AccuracyCoin's tests ([ACCURACYCOIN]), each checked on an NTSC console
(RP2A03G, RP2C02G), are what the timings are held to.

## Choices this description makes

- The memories start at 0 at power on; the CPU and PPU clocks are aligned at the
  master clock's 0.
- A CPU read's access falls five master clocks into its cycle, a write's seven.
- The APU's get cycles are the even CPU cycles.
- The PPU's I/O latch decays after 600 ms.
- The colours come from the 2C02's measured signal levels decoded as YUV, with no
  copied palette (`present.lisp`).

## What is not described yet

- The picture's odd corners: the OAM corruption a mid-frame rendering change makes,
  $2007's read buffer two dots after the read and its conflicts with the fetches,
  the stale units after rendering is turned off at dot 339 (AccuracyCoin's "OAM
  Corruption", "$2007 Stress Test", "Stale BG Shift Registers").
- The console's other audio filters (a 667 Hz high-pass, a 14 kHz low-pass); the DMC DMA's
  overlap with the sprite DMA and its aborts to the cycle; the APU registers' bus
  conflicts (AccuracyCoin's "DMC DMA + OAM DMA", "Explicit/Implicit DMA Abort",
  "DMC DMA Bus Conflicts", "APU Register Activation").
- Every mapper but NROM (milestone 4): an image that names another is refused by its
  number.
- PAL (the 2A07 and the 2C07, milestone 5).

## Options

The options of every machine are in
[docs/run.md](../../../docs/run.md#options-of-every-machine). This page has
the machine's own.

<!-- modes -->
Modes: `hle`, `mle`, `lle` (the first is the default; `-DXSPE_MODE`). They are the same machine: it has no firmware
the games call.

<!-- options -->
| Option | Default | |
|---|---|---|
| `--saves` | off: none kept | battery RAM kept in `FS-ROOT/nes/NAME.sav`, NAME the image's file name |
| `--frame-hash N` | 0: never | print `frame F hash H size 256x240` every N frames: an FNV-1a hash of the screen's RGB, row by row |
| `--tv N` | 1: NTSC | the TV standard; 2 (PAL) is refused until it is described |

## Inputs

- Cartridge images (local only). No game, ROM, BIOS, firmware or key goes into git;
  tests take them through `xspe_test_input` (`tests/input.cmake`) or are left out
  (docs/tests.md).
