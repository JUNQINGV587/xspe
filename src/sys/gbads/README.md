# The Game Boy Advance and the DS: what they share

`src/sys/gbads` is the base area of two machines, `XSPE_MACHINE=gba` and `nds` (their `XSPE_MACHINE_BASE`, as
`src/sys/orbis` is the PS4's and the PS5's). Both run one AArch32 CPU interpreted by the machine, through their
memory maps (the a32-bus switch), on a board whose clock and interrupts work the same way, and both have the same
BIOS calls for arithmetic, copies and decompression. Each machine keeps only its own: its memory map, its devices,
its event slots and interrupt bits, its BIOS's vectors and waits, its options.

| File | What |
|---|---|
| `package.lisp` | the SYS.GBADS package, which SYS.GBA and SYS.NDS use: a function a machine defines with one of its names is that hook |
| the machine's `base.lisp` | its parameters of this area (`XSPE_GBADS_PARAMS`), loaded right after the package: its name and its CPU's in messages, its event slots' count, the bits of IE and IF, the BIOS's range, the clock of an instruction and of the BIOS's code ([gba](../gba/base.lisp), [nds](../nds/base.lisp)) |
| `board.lisp` | the CPU's state, the clock (`*CYCLES*`), the event slots and `BOARD-SCHEDULE`, IME/IE/IF and the IRQ line, `ONCE`, `--saves` and `--deterministic` as the devices read them; the hooks the machine and its HLE BIOS define again (the bus's reads and writes, the registers, `BOARD-EVENT`, `BIOS-CALL`) |
| `cpu.lisp` | the CPU's privileged state for the machine and its BIOS, the trail and a stop's report, the run loop: a frame of events, halts, interrupts and instructions, a pc in the BIOS's range given to the BIOS |
| `bios.lisp` | the calls both BIOSes have: Div, Sqrt, CpuSet, CpuFastSet, BitUnPack, LZ77, Huffman, run length, the difference unfilters (the GBA's behaviours, which the DS's BIOS is taken to share: no test on a DS has checked it) |
| `runmain.lisp` | the run interface's functions (boot, a frame, the clock, the summary), loaded with the machine's entry after its `main.lisp` |

Each machine's `cpu.lisp` runs its events (`BOARD-EVENT`) and says its summary; its `main.lisp` has its options, its
screen's size, what a save state keeps, its clock rate (`+BOARD-HZ+`), its image's loader and its state hash.
