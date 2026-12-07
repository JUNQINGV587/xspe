<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/md: Sega Mega Drive / Genesis

The machine: the Motorola 68000 (src/isa/m68k's `m68000` model), the 315-5313 VDP, the
I/O chip with a 3-button pad on port 1, the YM2612's status register and timers, and the
cartridge. A build with `-DXSPE_MACHINE=md` runs it (`build-md/kit`,
[docs/run.md](../../../docs/run.md#the-mega-drive)).

The 68000 runs in its interpreter, on the machine's bus (`XSPE_M68K_BUS`,
`src/isa/m68k/bus.lisp`): each bus cycle moves the master clock by 28 clocks (4 68000
clocks of 7) and runs the VDP's line and HBlank events (`mem.lisp`, `vdp.lisp`). The
console has no firmware the games call (a TMSS boot ROM only shows a licence screen):
the machine starts the cartridge from the 68000's reset vectors at 0 and 4.

## The areas

| File | What it holds |
|---|---|
| `sched.lisp` | the master clock, the 68000's bus cycles, where each memory sits in guest memory, the event slots |
| `cart.lisp` | the cartridge ROM image read in, its header (regions, battery RAM) |
| `present.lisp` | BGR333 and shadow/highlight to RGB, the screen's hash (`--frame-hash`), a frame's end |
| `vdp.lisp` | the 315-5313 VDP's registers, data and control ports, DMA (68000 transfer, fill, copy), status register, HV counter, H and V interrupts |
| `render.lisp` | the line-by-line reference renderer: planes A and B, scroll modes, window, sprites (H40/H32 limits, collision, overflow, X=0 masking), priority, shadow/highlight |
| `io.lisp` | the I/O chip: version register, controller ports, 3-button pad on port 1 (TH protocol) |
| `ym.lisp` | the YM2612's register latch, status register and timers A and B (no sound yet); PSG write counter |
| `mem.lisp` | the 68000's memory map, mirrors, Z80 window and control registers, TMSS, SRAM, the bus functions and interrupt acknowledge |
| `boot.lisp` | power on and 68000 reset |
| `loop.lisp` | the run loop |
| `show.lisp` | the screen through the presenter (the binary's) |
| `main.lisp` | the binary's entry: its options, region choice, boot, a frame's run, status and summary |

## The facts and where they come from

Each fact is cited in [docs/refs.md](../../../docs/refs.md#sega-mega-drive--genesis-srcsysmd):
Sega's Genesis Software Manual (`[GENSOFT]`), Charles MacDonald's VDP documentation
(`[MDVDP]`), Plutiedev (`[PLUTIEDEV]`), and SpritesMind (`[SPRITESMIND]`). Genesis Plus
GX (`[GPGX]`) and MAME (`[MAME]`) are read as facts references only, never translated.

## Choices this description makes

- The console is a version 0 model without TMSS (`A10001h` bits 3-0 = 0); writes to
  `A14000h` are kept and do not lock the VDP.
- Work RAM and Z80 RAM start at 0 at power on.
- Each 68000 bus cycle takes 28 master clocks (4 CPU clocks); internal instruction cycles
  are not modelled (`src/isa/m68k` has no cycle model yet).
- Each active line is drawn whole at its start from the VDP's state then; the V counter
  steps at the line's start.
- VDP DMA completes at once when triggered and holds the 68000 for the VDP's transfer
  bandwidth time; the DMA busy bit and FIFO are not modelled.
- Colour levels use a linear 3-bit DAC scale (and linear half/half+half for shadow and
  highlight); the console's non-linear DAC curve is not modelled yet.

## What is not described yet

- **The Z80 CPU** (a new ISA, [docs/processors.md](../../../docs/processors.md)): its
  8 KiB RAM window and bus request/reset registers are present so 68000 code can upload
  to Z80 RAM and poll bus grant, and the run notes once when the Z80 is released from
  reset without running.
- **Audio:** YM2612 FM channels, DAC and LFO, and the SN76489 PSG (writes are counted).
- **6-button controller** (its TH counter), port 2 controller, external TH interrupt
  (level 2), and serial port transfers.
- **VDP features:** mode 4 (Master System), interlace mode 2 (double resolution), NTSC
  V30 rolling, HV counter latch (register 0 bit 1), mid-line register/CRAM changes, VDP
  FIFO and DMA busy polling, and the SAT internal cache.
- **Cartridge features:** interleaved `.smd` images, battery RAM save files on disk, and
  mappers larger than 4 MiB (SSF2 bankswitching).
- **68000 cycle model and recompiler:** `src/isa/m68k` runs interpreted with bus-cycle
  timing only.

## Options

The options of every machine are in
[docs/run.md](../../../docs/run.md#options-of-every-machine). This page has
the machine's own.

<!-- modes -->
Modes: `hle` (the default; `-DXSPE_MODE`). The console has no firmware the games call.

<!-- options -->
| Option | Default | |
|---|---|---|
| `--frame-hash N` | 0: never | print `frame F hash H size WxH` every N frames: an FNV-1a hash of the screen's RGB, row by row |
| `--region R` | `auto`: from the header | the console: `auto` (the Americas, else Europe, else Japan), `us` (NTSC, export), `eu` (PAL, export) or `jp` (NTSC, Japan) |

## Inputs

- Cartridge ROM images (`.md`, `.bin`, local only). No game, ROM, BIOS, firmware or key
  goes into git; `gamerun_md_game` takes the image through `xspe_test_input`
  (`XSPE_TEST_MD_GAME`, `tests/input.cmake`) and is not registered when absent
  ([docs/tests.md](../../../docs/tests.md)).
