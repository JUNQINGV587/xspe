<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/vita: the PlayStation Vita

`XSPE_MACHINE=vita`. Packages `SYS.VITA` (the machine, and its HLE in its
own area) and `SYS.VITA.MAIN` (the binary's entry). The Vita's CPU is a
Cortex-A9 running A32, T32 and T16: the guest `a32` (src/isa/a32),
interpreted (`XSPE_MACHINE_INTERP`). The machine is a behaviour model of the
console: its memory map, its loader of SELF and SCE ELF modules, the start of
a process, the display; the system's software (the kernel, the libraries a
game imports by NID) is high-level emulated in `hle/`, a detachable area
(`XSPE_MACHINE_HLE_AREAS`, docs/design.md "HLE and LLE"). Its facts and
behaviour come from ScarletNX's Vita driver, read, not translated
(docs/refs.md, [SCARLETNX]).

The build needs a ScarletNX tree (`-DXSPE_SCARLETNX_DIR=...`): the NID table
of the system's functions, their names and arguments, is generated from its
`src/vita/hle/*.hook` (`cmake/vita.cmake`, `tools/vnidgen`; not committed).

| File | What |
|---|---|
| `machine.cmake`, `files.cmake`, `package.lisp` | the machine: its guest, its modes (hle, lle), its areas |
| `params.lisp` | the memory map in the flat 4 GiB (the eboot at #x81000000, the shipped modules from #x71000000, the thunks at #x80000000, the kernel's data, user memory, CDRAM) and the clock (444 MHz) |
| `nidtab.lisp`, `<build>/gen/vitanid.lisp`, `nidname.lisp` | the NID table: `defvnid` forms (NID, name, family, each argument's AAPCS32 place), read at transpile time; a NID's name at run time |
| `loader/self.lisp` | the SELF container (segment infos: offset, length, zlib, encryption) and the ELF32 headers |
| `loader/reloc.lisp` | the PT_SCE_RELA streams: the ten entry formats, ARM ELF's relocation codes |
| `loader/module.lisp` | a module placed (ET_SCE_EXEC at its addresses, ET_SCE_RELEXEC at an origin), relocated, its module info, its exports |
| `loader/link.lisp` | the imports bound: a loaded module's export first (LLE), else the HLE (`hle-resolve`), else an unknown thunk; import stubs filled with MOVW, MOVT, BX R12; variable imports relocated |
| `loader/boot.lisp` | a game: the update over the game (app0:), the title ID (param.sfo), the eboot and `sce_module/`'s libc, libfios2, libult and libsmart, linked, the summary |
| `cpu.lisp` | the run loop: the A32 interpreter, the thunks (the kit's own, the HLE's, unknown imports), guest calls, the start chain (each module_start on the main thread, then the program's), the HLE's hooks |
| `display.lisp` | the frame buffer, vblanks on the guest's clock, a frame shown through the presenter |
| `main.lisp` | the binary: a game's folder and its update, the run interface's hooks |

## Memory and time

The guest's space is the core's flat 4 GiB (`params.lisp`). The guest's time
is the instructions run at 444 MHz (`+insns-per-usec+`); an HLE call counts
as one. Vblanks are 60 a virtual second.

## The loader

`(vita-load-game app len patch len)` reads the game in place: the update's
`eboot.bin` and `sce_module/` when it has them, the game's otherwise. The
eboot is module 0; the shipped modules follow at their slots; every module's
imports are bound; then it says what it found:

```
vita: module 0 LBP2_Final at 81000000-81BDE0C7 start 81006E8D type FE00 exports 3 tls 80
vita: module 1 SceLibc at 71000000-7103E380 start 710005B1 type FE04 exports 1588 tls 0
vita: 4 modules, 1815 exports, 16231 relocations; imports: 103 from modules, ... HLE, ... unknown ...
```

**LLE or HLE.** The modules a game ships (`sce_module/*.suprx`: its C
library, Fios2, ULT) are the game's code and run as guest code, as the
console runs them; an import that one of them exports is bound to it before
the HLE is asked, so a shipped module always wins. The system's modules
(SceLibKernel, SceThreadmgr, SceDisplay, SceGxm...) are firmware, which no
game carries: they are the HLE's, by NID. In lle mode (`XSPE_MODE=lle`) the
HLE area is not built: every import of the system is unknown, and the game
runs raw until it needs one.

**The start.** The main thread runs each shipped module's module_start, then
the eboot's (its C runtime's start, which calls main), as guest code with the
start thunk as their return address (`cpu.lisp`).

## Tests

To come with the HLE: fixtures made from our own assembly, and a test that
loads a game from a path given at configure time.
