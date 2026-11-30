# src/sys/ps1: the PlayStation (PS1)

The PS1 as a machine of the kit (`-DLPS3_MACHINE=ps1`): its CPU is the
R3000A of `src/isa/mips` (model `r3000a`, with the GTE), its GPU the ISA of
`src/isa/psxgpu`; this area is the hardware around them, and
`src/sys/ps1/bios` its BIOS, high-level emulated. Facts from [PSXSPX] (the
pinned psx-spx, docs/refs.md), chapter by chapter in each file; behaviour
compared with [XPS1EMU] (xps1emu, built on the host).

```sh
cmake -S . -B build-ps1 -DLPS3_MACHINE=ps1 && cmake --build build-ps1 --target kit
build-ps1/kit "/tank/ps1/Vib Ribbon (Europe) (En,Fr,De,Es,It)/Vib-Ribbon (Europe) (En,Fr,De,Es,It).cue"
```

([docs/run.md](../../../docs/run.md), "The PS1", has the options.)

Package `SYS.PS1` (uses `CL`, `CORE`, `LIB`, `ISA.MIPS`, `ISA.PSXGPU`);
the BIOS is `SYS.PS1.BIOS`, the binary's entry `SYS.PS1.MAIN`.

| File | Role |
|---|---|
| `machine.cmake` | the build: guests `mips` and `psxgpu`, interpreted (`LPS3_MACHINE_INTERP`), the CPU's accesses through the memory map (`LPS3_MIPS_BUS`), its own presenter glue (`LPS3_MACHINE_PRESENTER OFF`), the BIOS area, `main.lisp` |
| `package.lisp` | the package and its exports |
| `hosts.lisp` | the host interfaces it calls: pads, audio, the Vulkan device layer (declared again: the PS3's areas and the RSX presenter are not loaded) |
| `sched.lisp` | the clock (CPU cycles), device events, video timing (lines, hblank, vblank), the interrupt controller, the run loop and the HLE trap range |
| `disc.lisp` | disc images: CUE sheets and their BIN tracks, raw sectors, the ISO 9660 file system through `src/lib/iso.lisp` |
| `rcnt.lisp` | the three root counters (timers) |
| `dma.lisp` | the DMA controller: seven channels, block and linked-list modes, OTC, DICR and IRQ3 |
| `cdrom.lisp` | the CD-ROM controller: commands, responses, queued interrupts, reads, CD-DA play, XA-ADPCM routing |
| `sio.lisp` | SIO0: the controller and memory card ports, a digital pad on port 1 |
| `spu.lisp` | the SPU: 24 ADPCM voices, ADSR, noise, pitch modulation, SPU RAM and transfers, IRQ9, CD audio (CD-DA, XA-ADPCM) mixing, audio out at 48 kHz |
| `bus.lisp` | the memory map: RAM mirrors, scratchpad, I/O ports, the BIOS ROM, bus errors, cache isolation; the CPU's loads, stores and fetches (`mips-bus-*`) |
| `present.lisp` | showing the display area of VRAM through Vulkan at each vblank; frame hashes |
| `main.lisp` | the emulator binary's entry: options, boot, the run, the summary |
| `bios/` | the HLE BIOS (below) |

## The machine

* **Memory.** The core's flat guest memory holds the PS1's physical
  space: RAM at 0 (2 MiB, mirrored to 8 MiB), the scratchpad at 1F800000h,
  the ROM's range at 1FC00000h; staging buffers of the loaders live past
  them (60000000h, `src/lib/util.lisp`). KUSEG, KSEG0 and KSEG1 map to it
  by masking (KSEG2: the cache control register only). Every load, store
  and fetch of the CPU goes through `bus.lisp` (src/isa/mips/bus.lisp
  routes them there in this build); I/O accesses of 8, 16 and 32 bits go
  to the devices' ports. Bus errors (DBE) for unmapped addresses; stores
  are dropped while SR.Isc isolates the cache.
* **Time.** CPU cycles in `*now*`, each instruction `*cpi*` of them
  (default 2, `--cpi`): caches, wait states, the multiplier's and the GTE's
  latencies are not modelled. Devices keep event slots; the run loop runs
  them when due. Video: 3413/3406 GPU clocks a line (NTSC/PAL), 263/314
  lines, vblank (IRQ0) at line 240, as [XPS1EMU]; GPU clocks to CPU cycles
  by the exact ratio of 53.693175/53.203425 MHz to 33.8688 MHz. A run is a
  function of the image and the input only.
* **Interrupts.** I_STAT/I_MASK drive Cause.IP2; the CPU takes them in
  `r3000a-sys-step` (src/isa/mips/cop0r3k.lisp).
* **Timers.** Counted lazily (brought up to now when read, written or at
  their event); sources system clock, /8, hblank, dotclock; target and
  overflow IRQs, one-shot/repeat, pulse/toggle. Synchronisation modes:
  timer 2's stop modes, timer 1's reset at vblank; the others run free.
* **DMA.** A transfer moves its words at once and completes after one
  cycle a word (at least 64): CHCR.24 clears, DICR's flag and IRQ3.
  Channels: MDEC (stubbed), GPU (block, linked list, VRAM reads), CD-ROM,
  SPU, OTC.
* **CD-ROM.** Command acknowledgement after 50401 cycles (Init 81102),
  second responses after the documented delays, reads at 75 or 150
  sectors a second, queued interrupts (INT1 replaced by a newer sector),
  BFRD into the data FIFO (800h or 924h bytes), GetlocL/GetlocP,
  GetTN/GetTD from the CUE, GetID with the region of the disc's license
  sector, Play (CD-DA) with report and auto-pause, XA filter and
  routing.
* **SIO0.** Port 1 is a digital pad (the platform's pad 0); memory cards
  and port 2 do not answer (no card).
* **SPU.** Voices, envelopes, noise, pitch modulation, the CD input and
  the main volume; reverb and the capture buffers are not applied yet.
  Output: 44.1 kHz to 48 kHz, 256-frame blocks to the platform
  (`KIT_AUDIO_OUT` writes them raw).
* **GPU.** `src/isa/psxgpu`; GPUSTAT's odd-line and field bits come from the
  video timing. The picture: the display area converted to RGBA8 and
  shown by the vulkan resolute's device layer (a window, or offscreen: PPMs
  with `--dump-frames`; with `--width`/`--height` the display's size, they
  are its exact pixels).

## The HLE BIOS (`bios/`)

No BIOS image is needed. The kernel's RAM (0000h-FFFFh) is laid out as the
real one's ([PSXSPX] "BIOS Memory Map"): vectors at 80h/A0h/B0h/C0h jump
into a trap range of the ROM's addresses (BFC10000h-BFC1FFFFh) that the run
loop hands to the HLE; the A, B and C tables in RAM point there (games
patch them). Functions are Lisp (`calls.lisp`): the C library (strings,
memory, numbers, heap, printf to the console), files on the disc's ISO
9660 (cdrom: paths), PS-X EXE loading and Exec, events (EvCBs in RAM:
open, enable, test, wait, deliver), threads (TCBs), root counters, the
pads (InitPAD/StartPAD buffers at vblank), the GPU helpers, interrupt
chains (SysEnqIntRP), SetCustomExitFromException, memory cards (absent),
and the exception handler (interrupts, syscalls 1-3, breaks).

Guest functions the BIOS calls (event callbacks, interrupt handlers,
qsort's comparison) run on the machine as the real BIOS's do: the HLE sets
the CPU up to call one with its return address at BFC1FFF0h, and resumes
from a continuation frame when it returns (`kernel.lisp`); the host never
recurses into the machine.

The boot: the hardware as the BIOS leaves it, SYSTEM.CNF's BOOT, TCB, EVENT
and STACK, the executable loaded and started in kernel mode with
interrupts off. `--exe` side-loads a PS-X EXE instead.

## State

Vib-Ribbon (Europe) boots: its loader reads its files through the CD-ROM
controller, Execs the title program, which shows the "Sony Computer
Entertainment Europe" screens, the NanaOn-Sha logo and the title's
animations; its frames 100 to 700 equal [XPS1EMU]'s byte for byte (frame
300 differs by a step of its fade), later ones show the same scenes at
other animation phases (the two time the CPU differently).

## Tests (`tests/sys/ps1`, in a ps1 build)

| Test | What |
|---|---|
| `ps1_dev` | the devices on hand-made cases: the interrupt controller, a timer's target IRQ and prescaler, DMA6 (OTC) and DICR, the CD-ROM without a disc, the pad's SIO sequence, an SPU voice |
| `ps1_disc` (label `disc`) | `LPS3_TEST_PS1_CUE` (Vib-Ribbon) booted in the binary, headless, deterministic, 1000 frames: the hashes of every 100th frame and the run's counts against `tests/golden/ps1_disc.out`; skipped without the image |
