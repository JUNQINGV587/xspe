# src/isa/pm4: the command processor of the PS4's GPU (Liverpool, gfx7) and the PS5's (gfx10)

Package `ISA.PM4`. The command processor of the PS4's GPU reads PM4
packets from command buffers in the guest's memory and writes the GPU's
registers, draws, dispatches, fences and interrupts; it is an ISA of its
own (as the RSX's methods are, `src/isa/rsx`), a guest of the PS4
(`XSPE_GUESTS x86 gcn pm4`). The shaders the registers point at are GCN
(`src/isa/gcn`). Nothing here depends on the HLE: in lle mode the game's
own libSceGnmDriver would write the same packets.

| File | What |
|---|---|
| `package.lisp` | `ISA.PM4` |
| `regs.lisp` | the register spaces (config, sh, context, uconfig) and the registers named so far |
| `state.lisp` | the machine `lvp` (`*lvp*`): every register of the 64 Ki dword space, the abstract graphics state, the draw state no register holds, pending interrupts, counters; `pm4-event`, the hook a consumer defines again |
| `tile.lisp` | memory layouts: `tile-offset` (where texel (x, y) of a surface of a tile mode is: linear, 1D and 2D/3D/PRT macro tiling after AMD's addrlib), `tile-pitch-align`, `tile-height-align`; the PS4's tile mode and macro tile mode tables |
| `packet.lisp` | `defpm4` (a type-3 opcode's semantics), the packets |
| `gfx10.lisp` | gfx10's packets (the PS5's): SET_UCONFIG_REG_INDEX, WAIT_REG_MEM_64, and the indirect register sets of the PS5's libSceAgc (*unverified*, [KYTYPS5]) |
| `run.lisp` | the dispatch of the opcodes, `pm4-run` (a buffer, its indirect buffers) |

## The processor

`(pm4-run lvp address dwords)` runs a command buffer whole, at once:
type 0 (register runs), type 2 (filler), type 3 packets. Run: NOP (the
one-dword form too), SET_CONFIG/CONTEXT/SH/UCONFIG_REG, CLEAR_STATE,
CONTEXT_CONTROL, INDEX_BASE, INDEX_BUFFER_SIZE, INDEX_TYPE,
NUM_INSTANCES, DRAW_INDEX_2, DRAW_INDEX_OFFSET_2, DRAW_INDEX_AUTO,
DISPATCH_DIRECT, WRITE_DATA (registers, memory), WAIT_REG_MEM, EVENT_WRITE,
EVENT_WRITE_EOP, EVENT_WRITE_EOS, RELEASE_MEM, DMA_DATA (fill, copy),
ACQUIRE_MEM, SURFACE_SYNC, PFP_SYNC_ME, INDIRECT_BUFFER (a stack of 4;
INDIRECT_BUFFER_CONST, the constant engine's, is skipped). Any other
opcode is counted (`lvp-unknown`) and skipped.

* **Synchronous.** A submission runs to its end before the call that
  submitted it returns, so a WAIT_REG_MEM whose condition does not hold
  now never will: it is counted (`lvp-waits-failed`), not waited for.
* **Fences and interrupts.** EOP and RELEASE_MEM write their data (32 or
  64 bits, or the GPU's clock `lvp-clock`, set by the machine) and, with
  an interrupt select, set `+irq-eop+` in `lvp-irq`; the machine takes
  it (`src/sys/ps4/gpu.lisp`) and its libraries turn it into events.
* **User data.** A write of SQ_THREAD_TRACE_USERDATA_2 (UCONFIG #x342), the
  register the PS5's libSceAgc writes its markers to (a flip among them), is
  the event `+pm4-event-userdata+`.
* **Events.** Each draw and dispatch calls `(pm4-event lvp kind)` while
  the registers are those of the draw. It does nothing here; the
  presenter's pair (to come: `src/isel/pm4vk*.lisp`) defines it again.

## Not done yet

* The registers' derivation into the abstract graphics state (`gfx`:
  targets from CB_COLOR*, viewport, scissor, depth, blend, primitive), and
  the draw path: GCN programs to SPIR-V, fetch shaders, V#/T#/S#.
* Indirect draws and dispatches, the compute rings (`sceGnmMapComputeQueue`,
  DingDong), the constant engine, predication, occlusion queries, GDS.
* Thick tile modes beyond slice 0; the bank swizzle of a surface.
* The registers are hand-named from AMD's register reference (Mesa's
  register database, `src/amd/registers/gfx7.json`, would let a generator
  write `regs.lisp` as gcngen writes the GCN encodings: not pinned yet).

## Sources

* AMD Sea Islands PM4 packets and registers, as Mesa's
  `src/amd/common/sid.h` and register database spell them (MIT).
* AMD's addrlib (`src/amd/addrlib/src/r800/egbaddrlib.cpp` in Mesa, MIT):
  the address computation of tiled surfaces.
* shadPS4 [SHADPS4] (GPL-2.0-or-later): `src/video_core/amdgpu/pm4_cmds.h`,
  `pm4_opcodes.h`, `liverpool.cpp`, `tiling.{h,cpp}`,
  `texture_cache/tile.h` (the macro tile table `tests/isa/pm4/tile.lisp`
  agrees with), `host_shaders/tiling.comp`; facts only, no code taken.

## Tests (`tests/isa/pm4`)

| Test | What |
|---|---|
| `pm4_tile` | the macro tile of every tile mode and texel size (the table shadPS4 lists), offsets of Display2DThin texels, every texel of a 2D surface at its own offset |
| `pm4_packets` | a hand-built command buffer: registers, memory, an indirect buffer, draws, a dispatch, fences, the interrupt, waits, NOP forms, an unknown opcode |
