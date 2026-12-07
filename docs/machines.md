<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Machines

Every machine of `src/sys`, and how far it is. A **skeleton** is future planning work: a
README that says what the machine is, what xspe has for it and where work can start, and a
`machine.cmake` that stops a build of it and names what is missing (`tests/sys/skeleton.cmake`
checks that it does). Replace both when the machine's first area is written.

## Machines with code

| Machine | `XSPE_MACHINE` | Where |
|---|---|---|
| PlayStation | `ps1` | `src/sys/ps1` |
| PlayStation 2 | `ps2` | `src/sys/ps2` |
| PlayStation 3 | `ps3` | `src/sys/ps3` |
| PlayStation 4 | `ps4` | `src/sys/ps4` |
| PlayStation 5 (CPU-drawn programs; no GPU) | `ps5` | `src/sys/ps5` |
| PlayStation Vita | `vita` | `src/sys/vita` |
| PlayStation Portable (programs load and run their threads; files, the GE, the display and audio not described yet) | `psp` | `src/sys/psp` |
| Nintendo Switch | `nx` | `src/sys/nx` |
| Nintendo Switch 2 (the machine and its loader; the Cortex-A78C at EL0; the Switch's GPU for now) | `ounce` | `src/sys/ounce` |
| Nintendo 64 | `n64` | `src/sys/n64` |
| Nintendo GameCube (a DOL as the IPL leaves one; GX not described yet) | `gc` | `src/sys/gc` |
| Nintendo DS | `nds` | `src/sys/nds` |
| Nintendo Game Boy Advance | `gba` | `src/sys/gba` |
| Nintendo Game Boy | `gb` | `src/sys/gb` |
| Nintendo Game Boy Color (on the Game Boy's machine) | `gbc` | `src/sys/gbc` |
| Nintendo Entertainment System (NTSC) | `nes` | `src/sys/nes` |
| Nintendo 3DS | `ctr` | `src/sys/ctr` |
| Atari 2600 | `a2600` | `src/sys/a2600` |
| Sega Mega Drive / Genesis | `md` | `src/sys/md` |
| Microsoft Xbox (the machine, the XBE loader and the kernel's exports, mle; the guest stops at IA-32 forms not described yet; NV2A not connected) | `xbox` | `src/sys/xbox` |
| Java (JVM) | `jvm` | `src/sys/jvm` |
| Adobe Flash Player (AVM1 and AVM2) | `flash` | `src/sys/flash` |

## Skeletons

| Machine | `XSPE_MACHINE` | CPU family | CPU status |
|---|---|---|---|
| Panasonic 3DO Interactive Multiplayer | `threedo` | ARM | the ISA is in xspe, this CPU's model is not |
| Zeebo | `zeebo` | ARM | the ISA is in xspe, this CPU's model is not |
| Nokia N-Gage | `ngage` | ARM | the ISA is in xspe, this CPU's model is not |
| Generic Android arm64 phone | `android` | ARM | the CPU is in xspe |
| Samsung Galaxy S20+ 5G (Snapdragon 865) | `s20p` | ARM | the CPU is in xspe |
| Nintendo Wii | `wii` | PowerPC | the ISA is in xspe, this CPU's model is not |
| Nintendo Wii U | `wiiu` | PowerPC | the ISA is in xspe, this CPU's model is not |
| Microsoft Xbox 360 | `x360` | PowerPC | the ISA is in xspe, this CPU's model is not |
| Fujitsu FM Towns Marty | `towns` | x86 | the ISA is in xspe, this CPU's model is not |
| Generic Q35 machine | `q35` | x86 | the CPU is in xspe |
| Microsoft Xbox One | `xone` | x86 | the CPU is in xspe |
| Microsoft Xbox Series X | `xsx` | x86 | the CPU is in xspe |
| Atari ST | `st` | 68k | the CPU is in xspe |
| Commodore Amiga (500, OCS) | `amiga` | 68k | the CPU is in xspe |
| Apple Macintosh Quadra 800 | `quadra800` | 68k | the CPU is in xspe |
| Atari Jaguar | `jaguar` | 68k | the CPU's ISA is not in xspe |
| SNK Neo Geo (MVS / AES) | `neogeo` | 68k | the CPU's ISA is not in xspe |
| Sega Saturn | `saturn` | SH | the CPU is in xspe |
| Sega Dreamcast | `dc` | SH | the CPU is in xspe |
| Commodore 64 | `c64` | 8-bit | the CPU is in xspe |
| NEC TurboGrafx-16 / PC Engine | `pce` | 8-bit | the ISA is in xspe, this CPU's model is not |
| NEC PC-FX | `pcfx` | V810 | the CPU's ISA is not in xspe |

## Shared work across the skeletons

Work that more than one skeleton waits on, so it is worth doing once:

- **ARM models of `src/isa/a32`:** ARMv3 (3DO, the Dreamcast's AICA) is missing; the ARMv4T, ARMv5TE and
  ARMv6K models are there (`arm7tdmi`: the GBA, the DS's ARM7, the N-Gage; `arm946e`: the DS's and the 3DS's
  ARM9, the Wii's Starlet; `arm11`: the Zeebo, the 3DS's ARM11).
- **The 32-bit PowerPC 750 of `src/isa/ppc`** (model `gekko`, with paired singles and its operating
  environment) runs the GameCube (`src/sys/gc`); Broadway (Wii) and Espresso (Wii U) are models of it to
  come, and `src/sys/gc`'s devices the Wii's base.
- **The x86's system level** (real mode, segments, paging, interrupts): FM Towns Marty, Q35, the Xbox's LLE
  (`src/sys/xbox` is mle).
- **New ISAs** ([processors.md](processors.md) lists every processor and its public source): Z80 (Neo Geo)
  is a cousin of the GBSM83 (`src/isa/gbsm83`); V810 (PC-FX); the Jaguar's RISC;
  HuC6280 is a model of `src/isa/m6502`, not a new ISA; Allegrex and its VFPU a model of `src/isa/mips`.
- **OS HLE:** BREW (Zeebo), Symbian (N-Gage), bionic (Android), the 3DS's Horizon, IOS and Cafe OS,
  the Xbox 360's kernel (the Xbox's is in `src/sys/xbox/kernel`); the Vita's NID machinery (`src/sys/vita/hle`) is the pattern for the PSP.
