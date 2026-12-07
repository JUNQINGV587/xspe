<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/xbox: Microsoft Xbox

The original Xbox as an mle machine (`docs/design.md`, "HLE, MLE and LLE"): the hardware's
memory and CPU, and the system's kernel (xboxkrnl.exe) answered by its exports. A build:
`-DXSPE_MACHINE=xbox -DXSPE_MODE=mle`. The binary boots a disc image (an XISO), loads its
`default.xbe` and runs it. Facts are cited in `docs/refs.md`, "Microsoft Xbox"; the ones not
checked against a source are marked *(unverified)* where they are used.

## State

- Boots: the XISO (`src/lib/xdvdfs.lisp`), `default.xbe` loaded (its sections, TLS, the kernel
  thunk table with the retail or the debug keys, its libraries' versions logged).
- The kernel: 120 exports have a body or contents. Of the 112 that Mafia imports, 108 have;
  the other 4 (`IofCompleteRequest`, `NtDeviceIoControlFile`, `NtFsControlFile`, `RtlUnwind`)
  are refused by name when called: the run stops there and says so. An ordinal with no body is
  refused in the same way.
- The CPU: `src/isa/i386`, model `i686` with MMX, FXSR and SSE, interpreted, on the machine's
  bus (`bus.lisp`, the `i386-bus` switch). Forms that it does not describe yet stop the guest,
  named (`cpu.lisp`). An access that reaches no RAM and no device is counted; the first is said
  with its address and the instruction's (each one at `--log 2`).
- NV2A: not connected. `bus.lisp` has the stub that counts and names accesses by block.
- Mafia: 9394 instructions and 138 kernel calls; it selects its cache partition (Partition5, the
  table in the config area) and stops at `NtDeviceIoControlFile`, the first call of the
  partition's format. Its XAPI reads the kernel's image header at 80010000h (the `INIT`
  section): that view is RAM again (no paging), physical 10000h holds the XBE, so the 3 reads
  past it reach nothing and the program goes on without the section.

## Files

| File | What |
|---|---|
| `params.lisp` | the memory map: 64 MiB of RAM, its 80000000h view, the NV2A, APU and ACI, the kernel's part, the traps |
| `mem.lisp` | RAM's pages and allocations (no paging), the 80000000h mirror |
| `bus.lisp` | the bus: RAM, the NV2A and APU stubs (accesses counted and named), the accesses of nothing |
| `cpu.lisp` | the guest threads' CPU states, the run loop, the traps, the stops by name, the kernel's hooks |
| `xbe.lisp` | the XBE loader and the boot |
| `main.lisp` | the binary's entry: options, the run, the summary |
| `kernel/` | the kernel's exports (a service area, below) |

## The kernel (`kernel/`)

- `gen/exports.lisp`: every export by ordinal, its calling convention and argument bytes, made
  by `tools/xkgen` from nxdk's `xboxkrnl.exe.def` (`cmake/xbox.cmake`; `-DXSPE_REGEN=ON
  -DXSPE_NXDK_DIR=...` makes it again, test `xbox_krnl_regen`).
- `abi.lisp`: `defkernel`, the arguments by convention (stdcall, fastcall, cdecl), the return,
  the NTSTATUS values, the refusal by name.
- `data.lisp`: the kernel's part of RAM (data exports, KPCRs, ETHREADs, object bodies).
- `thread.lisp`: threads, the scheduler (priorities, a quantum), waits, the clock, timers, DPCs.
- `obj.lisp`: handles, waits and events, critical sections, threads' calls, IRQL, DPCs and
  timers' calls, interrupts (connected, never raised yet).
- `mm.lisp`: contiguous, system and virtual memory, the pool.
- `io.lisp`: object names, the drive letters, D: on the disc, the hard disk's partitions 1 to 5 as
  host directories `xbox/hdd/partitionN` below `--fs-root`; Partition0, the disk itself, as the host
  file `xbox/hdd/partition0`: its config area (80000h bytes [XBOXDEVWIKI-HDD]), where the XAPI keeps
  its cache partitions' table (sector 4). An access past the config area is refused by name.
- `misc.lisp`: the video encoder, the settings (a European console), the HAL, Rtl, Xc SHA-1 and
  HMAC, the XBE's sections, DbgPrint.
- `last.lisp`: the dispatch and the machine's hooks.

Each kernel call is logged by name at `--log 3`; the summary counts the calls by name at
`--log 1`.

## Tests

- `xbox_kernel` (`tests/sys/xbox`): `mkxbe.c` writes an XISO whose XBE calls 29 exports
  (memory, files on D: and on the hard disk, a directory, a thread, an event, a critical
  section, a timer with a DPC, a sleep, the pool, a section loaded, a sector of the config area
  written and read) and ends with `HalReturnToFirmware`. No console's or game's file.
- `lib_xdvdfs` (`tests/lib`): the XDVDFS reader on an image that the test makes.
- `gamerun_mafia`: a target, not a test. It boots `XSPE_TEST_XBOX_ISO` (a local XISO) for 600
  frames and shows the end of its log.

## What remains, in order

1. In `src/isa/i386` (not this area): the forms that Mafia meets, first `MOV moffs`, then the
   x87 and MMX; an IA-32 bus (as `src/isa/a32/bus.lisp`), so that MMIO reaches `bus.lisp`.
2. The NV2A glue when `src/isa/nv2a` is in main: `gpu-mmio-read`/`-write` to `nv2a-mmio-*`,
   the RAM hooks it needs, the pusher after a DMA_PUT write, its interrupt and vblank.
3. The kernel calls that Mafia still refuses, in the order it calls them; APCs; interrupts.
4. The APU, the USB pads (XInput through XAPI's hooks or the OHCI), the EEPROM settings as a file.
5. HLE (the XDK libraries' hooks): not started.
6. LLE (the MCPX ROM, the BIOS, paging, PCI) only after this.

## Inputs

- Game images stay local; tests take them through `xspe_test_input` (`tests/input.cmake`).
- No game, ROM, BIOS, firmware or key goes into git. The kernel's key exports are zero.
