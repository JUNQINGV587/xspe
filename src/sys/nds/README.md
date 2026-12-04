<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/nds: Nintendo DS

The DS as xspe runs it: the ARM9 (an ARM946E-S, `src/isa/a32`'s model `arm946e`,
interpreted) runs a game's card image from the state the firmware leaves it in (a direct
boot); the ARM7 is not run, its side is answered by an HLE. A port of [SCARLETNX-NDS]'s
`src/nds` (`docs/refs.md`). Build with `-DXSPE_MACHINE=nds`; run
`build-nds/kit [--bios7 FILE] [--saves] IMAGE.nds`.

## Areas

| Area | Files | What |
|---|---|---|
| `sys/nds` (the machine) | `params.lisp`, `sched.lisp` | the board's constants, its clock (two instructions a bus cycle), its events, IE/IF/IME, the hooks of the HLE areas |
| | `vram.lisp` | the nine VRAM banks, their mapping from VRAMCNT, the GPU's view (`nds-vram-read`, `-write`, `nds-pal-read`, `nds-oam-read`) |
| | `bus.lisp` | the ARM9's memory map (`src/isa/a32/bus.lisp`, the a32-bus switch): ITCM, DTCM, main memory, the shared WRAM by WRAMCNT, the registers, palettes, VRAM, OAM |
| | `timers.lisp`, `dma.lisp` | the four timers (count-up cascade), the four DMA channels and their start modes |
| | `key1.lisp`, `card.lisp` | the card image's loader (the header, the two programs, the backwards LZ, the module parameters, the overlays and the FAT checked, the secure area: KEY1 only with `--bios7`), the card slot (ROMCTRL, the commands B7h, B8h, 90h, the data port), AUXSPI (nothing answers) |
| | `lcd.lisp` | 2130 cycles a line, 263 lines: DISPSTAT, VCOUNT, their interrupts, the DMA starts, `nds-gpu-line`, `nds-gpu-vblank` |
| | `io.lisp` | the registers: keys, the divider, the square root, the IPC sync and FIFO, VRAMCNT, WRAMCNT, POSTFLG, EXMEMCNT; the GPU's ranges go to `nds-gpu-io-read`, `-write` |
| | `gpustub.lisp` | the GPU's interface until the ndsgpu branch's files: counts its calls, says once that the GPU is not described |
| | `cpu.lisp`, `boot.lisp`, `main.lisp` | CP15, the run loop (a frame until line 192), the direct boot, the program (options, frame hashes, the state hash) |
| `sys/nds/bios` (HLE) | `bios.lisp` | the ARM9 BIOS: the IRQ vector's entry and return, the SWIs (Div, Sqrt, CpuSet, CpuFastSet, GetCRC16, BitUnPack, LZ77, Huffman, RL, the diff filters, WaitByLoop, Halt, IntrWait, VBlankIntrWait, IsDebugger, CustomPost) |
| `sys/nds/arm7` (HLE) | `pxi.lisp`, `sound.lisp`, `hooks.lisp` | the ARM7's services over the FIFO: the handshake, the firmware's flash, the RTC (the host's clock, UTC), touch, power, mic (silent), the save memory (`--saves`), the sound driver's command lists and alarms; wireless gets no answer |

The machine calls the HLE only through the hooks `sched.lisp` declares (`bios-call`,
`arm7-send`, ...): without the hle mode they say what is missing, once.

## Not described yet

- The GPU (2D engines, 3D engine, capture, the display): the ndsgpu branch; until then frames
  hash VRAM, palettes and OAM.
- The sound driver's sequence player and the sound hardware: sequences end at once, nothing
  plays.
- An LLE mode (the BIOS and firmware run, an ARM7 interpreted).
- The arm946e model's CP15 hook: until it lands, `cpu.lisp` takes the unconditional A32
  MRC/MCR p15 that raise as UNDEFINED to its CP15 (`cp15-bridge`).
- The protection unit's checks, the caches, wait states (the cycle counts are flat).

## Inputs

Card images, and the ARM7 BIOS for an encrypted secure area, are the user's: no game, BIOS,
firmware or key goes into git; tests take them through `xspe_test_input` (`tests/input.cmake`,
`tests/sys/nds/tests.cmake`).
