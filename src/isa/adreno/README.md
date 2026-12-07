# src/isa/adreno: Qualcomm Adreno GPUs (a6xx, a7xx, a8xx)

Package `ISA.ADRENO`. The GPUs of Snapdragon phones, described as the kit describes any GPU: the command
processor's packets and registers (what a command stream writes), and the shader ISA ir3. The first
target is the a6xx (the Poco M3's Adreno 610, model `a610`); the tables cover the a7xx and a8xx too (the
POCO F8's Adreno 830, model `a830`). The goal (scarletnx/xspe#574) is a GPU host with no Vulkan in
between: the kit writes the command streams and the shader words itself, and a resolute hands them to
the kernel's devices (msm DRM on Linux, KGSL on Android).

Nothing here is typed from a manual: Qualcomm publishes no register or shader documentation. The facts
come from Mesa's freedreno driver ([MESAFD], MIT), which describes both in XML; `tools/adrenogen` reads
the XML and writes `gen/`. Qualcomm's own kernel driver KGSL ([QCKGSL], GPL-2.0-only, facts only) is
the cross-check for registers and packets; it has no shader ISA.

| File | What |
|---|---|
| `package.lisp` | `ISA.ADRENO` |
| `model/a610.lisp`, `model/a830.lisp` | the models (core `defmodel`, role `:gpu`): `:chip` (the register database's variant, 6 or 8), `:isa-gen` (ir3's generation, 600 or 800), Mesa's device properties |
| `defregs.lisp` | `defadreno-enum`, `-bitset`, `-domain`, `-reg`, `-array`, their registry, and the lookups on the model's chip (`adreno-reg-spec`, `adreno-reg-fields`, `adreno-reg-name-at` ...); the run-time macros `adreno-reg`, `adreno-reg-value`, `adreno-field`, `adreno-enum-value` |
| `gen/regs.lisp` | the register database (generated): 183 enums, 101 bitsets, 78 domains (A6XX, the GPU's, and one per PM4 packet payload), 2147 registers, 184 arrays; each form with the chips it exists on |
| `defir3.lisp` | `defir3-enum`, `-expr`, `-root`, `-leaf`, their registry, the model's leaves (`ir3-type-leaves`), `ir3-overlaps`, `ir3-encode-ct`, `ir3-fields-ct` |
| `gen/ir3.lisp` | ir3 (generated): 37 roots, 313 leaves (265 instructions across the generations, 48 cases of field sub-encodings), each flattened: fixed bits, don't-care bits, fields, generations, the mnemonics its display templates print, override cases |
| `pm4.lisp` | the command processor's packet headers both ways: `adreno-pkt4` (register writes), `adreno-pkt7` (opcodes), their fields, `adreno-pkt-valid` (the parity bits), `adreno-op` / `adreno-op-name` by chip |
| `host.lisp` | the a6xx as an abstract graphics host: `defa6xx` (a register's value as effects on the abstract graphics state, src/core/gfx.lisp), the reference command processor `a6xx-cp-run`, the planner `a6xx-plan` |
| `ir3.lisp` | ir3's decoder for the model's generation (`ir3-decode`: core's decision tree over the leaves' fixed bits; `ir3-decode-type` for a field's sub-encoding), `ir3-say-op`, the encoder macro `ir3-encode` and `ir3-field` |

## Generating the tables

`tools/adrenogen` (C99, built only with `-DXSPE_REGEN=ON`) reads Mesa's release tarball, which
`cpmfile.json` pins (`mesa`, 26.3.1, SHA-512), through `tools/xmlr`, the XML reader it shares with
`tools/vkgen`:

* `src/freedreno/registers/adreno/a6xx.xml` and what it imports (rules-ng-ng): every enum, bitset,
  domain, register and array in the files' order, as `defadreno-*` forms. A form's `:chip (lo hi)` is the
  chips it exists on, from its `variants` and those of the elements around it (`A6XX-A7XX` is `(6 7)`,
  `A8XX-` is `(8 nil)`); the variants of another varset (the descriptors' `DESC_*`) stay as written.
* `src/freedreno/isa/ir3.xml` and what it imports (isaspec): every leaf bitset (one no other extends),
  its ancestors' patterns, fields and asserts merged into its own, its generations (isaspec's gpu id, 100
  times the chip's generation, as `ir3_shader.c` sets it), its override cases.

It reads data only (names, numbers, bit positions, the sources' type names); Mesa's display templates
and encoder maps (C for its compiler) and its documentation are not read. Every element and attribute
the two formats have is known to it: a new one stops it with the file, the line and the name. It
repeats the checks isaspec's `isa.py` makes (a bit defined twice, a leaf bit no pattern or field covers,
a pattern of the wrong length, a field of an unknown type or of a sub-bitset of another size) and the
register database's (an unknown type, a variant naming no chip, a field outside its register, a boolean
wider than a bit).

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build --target adreno-regen`; the
test `adreno_regen` (REGEN mode) requires identical files.

## Errata

What Mesa's XML says that a reader must not take as it stands, each found by a check above:

| # | Where | What | Here |
|---|---|---|---|
| M-1 | `ir3-cat6.xml` | `ldl`, `ldp`, `ldlw`, `stl`, `stp`, `stlw` (gen 300 and up) and `ldib.b`, `stib.b` (gen 600 and up) fix bits that some words satisfy for both: 9 pairs on a6xx, 10 on a7xx (with `ray_intersection`) | listed by `adreno_tables_*`; isaspec's decoder refuses such a word ("bitset conflict"; ir3-disasm prints "no match: c060000000e18001" for ldl's and ldib.b's), and so does this one (`-2`). Mesa's reference decodes of real shaders never hit one |
| M-2 | `ir3-cat1.xml` | on a8xx, `mova-r-immed` and `mova-r-gpr` (gen 800) are `mov-immed`, `mov-gpr`, `movs-*`, `mov-rel*` with DST a0.x and DST_REL fixed: 6 more pairs | as M-1 |
| M-3 | `adreno_pm4.xml` | `INDEX_SIZE_INVALID` (`pc_di_index_size`) has no value: `rnn.c` keeps it without one, `gen_header.py` gives it 0 | `nil`; `adreno-enum-value-of` refuses it (`adreno_refuse_enum`) |
| M-4 | `a6xx.xml` | fields typed `a3xx_regid`, which no file defines | a builtin type, as `gen_header.py` has it |
| M-5 | `a6xx.xml` | the debug controller's DBGC_* registers (for every chip up to a7xx) are at 635h-665h; Qualcomm's KGSL puts them at 640h-69Eh (`a6xx_reg.h`, `gen7_reg.h`): 5 differ on a6xx, 10 on a7xx | kept as Mesa has them (no description here uses them); which is right is a device's read |

Qualcomm's KGSL ([QCKGSL]) checks the register offsets wherever both name a register (its
`A6XX_`, `GEN7_` and `GEN8_` defines against the database on chips 6, 7 and 8; the script and its
output are in the task's notes, not in the tree, as KGSL is GPL-2.0-only): 322 of 327 agree on a6xx,
255 of 265 on a7xx, 435 of 435 on a8xx; the others are M-5. Its packet headers agree with
`pm4.lisp`'s (the same layout and parity; its decoder reads 19 bits of a PKT4's register, as Mesa's).

## Decoding and encoding

A word is the leaf whose fixed bits it has (isaspec's rule); a word that two leaves' fixed bits accept
(M-1, M-2) is refused, `-2`, as isaspec refuses it. Which override case of the leaf the word is in is
its expressions' business: `ir3-eval` reads isaspec's expressions (C's operators over the fields and
derived fields, `ISA_GPU_ID()`, the parameters a sub-encoding's field passes), and `ir3-case-of` picks,
at each level of the leaf's chain, the first case that holds; its fields and asserts replace the default
case's on their bits, and a narrower field there leaves the rest unread (a 16-bit immediate in a 32-bit
field). `ir3-reencode` writes a word back from that reading. The run-time decoder names the leaf; the
case reading is compile-time so far (the semantics will need it at run time).

Mesa's own decoders judge all of it (REGEN mode):

* its reference decodes (`src/freedreno/tests/reference/*.log`: cffdump on command streams recorded on
  an a630 and an a640, two on an a840; the ir3 disassembler's text for every shader word): every shader
  word is decoded to the instruction whose name or display mnemonic Mesa printed and written back to
  itself; every register cffdump named (rnndec's rules: the first register or array element in the
  database's order, `NAME_HI` or `NAME+0x1` for a 64-bit register's second dword, `ARRAY[i]+off` where no
  member is, the offset in hex where nothing is), every opcode and every packet header is read the same,
  and every value a PKT4 writes is printed by `adreno-format-reg` exactly as cffdump printed it (rnndec's
  rules: a bitset's set booleans by name and the other fields as `NAME = value`, enums by name, C's `%#x`,
  `%f` and `%lf` from the exact values, the bits no field has appended);
* its ir3-disasm, built from the same tarball (`-DXSPE_MESA_IR3_DISASM=`; Meson, `-Dtools=freedreno`,
  target `src/freedreno/isa/ir3-disasm`), on one word of every instruction of the model.

| | a610 (a630, a640 streams) | a830 (a840 streams) |
|---|---|---|
| shader words of real shaders | 4305, all agree | 2248, all agree |
| register names, opcodes, packet headers | 581, 236, 811, all agree | 97, 51, 147, all agree |
| register values (each PKT4's, decoded field by field as cffdump prints it) | 837, all agree | 142, all agree |
| ir3-disasm on every instruction | 218, all agree | 231, all agree |

## As a graphics host

`src/isa/vk` describes a Vulkan command by what it does to the abstract graphics state; here a register
value does it, the command processor's PKT4 writes being the host's instructions and a draw packet
reading what they left (the shape of src/isa/vk, mtl and dx12, one level lower: no API, the registers):

```lisp
(defa6xx "GRAS_SU_CNTL" (cull_front cull_back front_cw)
  (setf (gs raster cull-mode) (logior cull_front (ash cull_back 1))
        (gs raster front-face) (if (= front_cw 1) (gfx-code front-face clockwise) (gfx-code front-face counter-clockwise))))
```

The fields named are checked against the database on the model's chip (the a8xx has GRAS_SU_CNTL at
8209h, the a6xx at 8090h: one description serves both). The same description runs both ways:

* **guest to state**: `a6xx-cp-run` runs a command stream (PKT4 writes through `a6xx-apply`,
  `CP_DRAW_INDX_OFFSET`, `CP_NOP`; any other packet counted, a header that is no packet stopping the run)
  and leaves the abstract state, as src/isa/pm4 does for the PS4's GPU;
* **state to host**, what isel needs: `a6xx-plan` gives the register value whose effects put the state's
  places at the values a plan wants, by trying the fields' values (the search, not a hand-written
  inverse); `adreno_host_*` runs each plan back through the command processor.

Described so far: cull mode and front face (GRAS_SU_CNTL), depth test, write and compare (RB_DEPTH_CNTL),
the stencil test and both faces' compare and operations (RB_STENCIL_CNTL), scissor 0
(GRAS_SC_SCREEN_SCISSOR[0]), the draw's topology and index count (CP_DRAW_INDX_OFFSET). The database's
compare functions and stencil operations are in the abstract state's order; its primitive types map by
name (`*adreno-gfx-names*`), and a value the abstract state has no name for is counted, never guessed.

### Next: what isel needs beyond this PR

1. The rest of the draw state as `defa6xx`: viewports (GRAS_CL_VIEWPORT: offset and scale, floats, so
   the planner solves them, not enumerates), blend (RB_MRT[i].CONTROL, BLEND_CONTROL), the render
   targets (RB_MRT[i].BUF_INFO, PITCH, BASE; formats from `a6xx_format` to src/core/texfmt.lisp), the
   vertex input (VFD_*), primitive restart (PC_*).
2. The programs: a guest shader translated into ir3 words (isel's SAT search over ir3's semantics, as
   #569 does for RDNA) and loaded with `CP_LOAD_STATE6`; ir3's semantics, written from Mesa's ir3
   compiler's reading of each instruction (facts) and checked on the device; `ir3-case-of` at run time.
3. The plan as a stream: the planner's register values grouped into PKT4 runs (`CP_SET_DRAW_STATE`
   groups for the state that changes per draw), the events and waits Mesa's turnip emits between passes
   (CCU flushes, `CP_WAIT_FOR_IDLE`), GMEM and its bins (sysmem rendering first).
4. A cost model of role `:gpu` (`src/isa/adreno/cost/`): the price of a register write, a packet, an
   ir3 instruction (measured on the a610 and the a830).
5. `XSPE_GPU=adreno`, once a machine's GPU can be lowered onto it, and the resolute below.

## Next: the resolute on the kernel's devices (the next PR)

A resolute `tools/ctil/resolute/adreno`, a derivative of the unix one, gives the description's host
functions the GPU through the kernel's own interface, with no Vulkan driver in between: a buffer object
for each command stream and each resource, a submission, a fence.

| Step | msm DRM (Linux: freedreno's kernel driver) | KGSL (Android: Qualcomm's) |
|---|---|---|
| uapi | `include/uapi/drm/msm_drm.h` (MIT; Mesa ships it as `include/drm-uapi/msm_drm.h`) | `include/uapi/linux/msm_kgsl.h` ([QCKGSL], GPL-2.0 WITH Linux-syscall-note: the ioctl numbers and structs are the interface, used as such) |
| open | `/dev/dri/renderD128`, the driver named "msm" | `/dev/kgsl-3d0` |
| which GPU | `DRM_IOCTL_MSM_GET_PARAM` with `MSM_PARAM_CHIP_ID`, `MSM_PARAM_GPU_ID`, `MSM_PARAM_GMEM_SIZE`: the model is checked against it, refused when it differs | `IOCTL_KGSL_DEVICE_GETPROPERTY` with `KGSL_PROP_DEVICE_INFO` (`struct kgsl_devinfo`: the chip id) |
| a context | `DRM_IOCTL_MSM_SUBMITQUEUE_NEW` | `IOCTL_KGSL_DRAWCTXT_CREATE` |
| memory | `DRM_IOCTL_MSM_GEM_NEW`, `DRM_IOCTL_MSM_GEM_INFO` (`MSM_INFO_GET_OFFSET` for mmap, `MSM_INFO_GET_IOVA` for the GPU address; `DRM_IOCTL_MSM_VM_BIND` where the kernel has it) | `IOCTL_KGSL_GPUOBJ_ALLOC`, `IOCTL_KGSL_GPUOBJ_INFO` (the GPU address), mmap of the object, `IOCTL_KGSL_GPUOBJ_SYNC`, `IOCTL_KGSL_GPUOBJ_FREE` |
| submit | `DRM_IOCTL_MSM_GEM_SUBMIT`, a command of type `MSM_SUBMIT_CMD_BUF` (the stream's buffer and size) and the buffers it reads | `IOCTL_KGSL_GPU_COMMAND`, a `kgsl_command_object` flagged `KGSL_CMDLIST_IB` |
| wait | `DRM_IOCTL_MSM_WAIT_FENCE` (or the fence fd) | `IOCTL_KGSL_DEVICE_WAITTIMESTAMP_CTXTID`, `IOCTL_KGSL_TIMESTAMP_EVENT` |

The command streams the description writes are indirect buffers: the kernel's ring and its preamble
(KGSL's `adreno_a6xx_ringbuffer.c`, msm's `a6xx_gpu.c`) stay the kernel's. The first device run is a
command stream that writes a value to memory (`CP_MEM_WRITE`) and one that draws a triangle into a
linear target, read back; on the Poco M3 (a610, KGSL) and the POCO F8 (a830, KGSL), each needing the
maintainer's OK. A desktop Linux box with an Adreno (msm DRM) runs the same tests, and Mesa's drm-shim
(`-Dtools=drm-shim`) lets CI submit without a GPU.

## The models

`-DXSPE_ADRENO_MODEL=<model>` picks `model/<model>.lisp` (a610 by default). A model is the chip the
register lookups and the packet opcodes resolve for, and the ir3 generation the decoder is made for.

| Model | GPU | `:chip` | `:isa-gen` |
|---|---|---|---|
| `a610` | Adreno 610, the Snapdragon 662's (the Poco M3) | 6 | 600 |
| `a830` | Adreno 830, the Snapdragon 8 Elite's (the POCO F8) | 8 | 800 |

## Tests (`tests/isa/adreno`)

| Test | What |
|---|---|
| `adreno_tables_a610`, `adreno_tables_a830` | the tables on each model: counts, the registers a command stream writes (offsets agree with KGSL's `a6xx_reg.h` and `gen8_reg.h`), array elements, the names cffdump gives offsets, enum values and opcodes by chip, ir3's leaves and the pairs one word matches (M-1, M-2), instructions encoded and read back |
| `adreno_host_a610`, `adreno_host_a830` | a command stream (cull, depth, stencil, scissor, a draw, a packet not run, a bad header) through the reference command processor: the abstract state it leaves; plans for two states, equal to the values written by hand, run back to the same state |
| `adreno_refuse_field`, `_enum`, `_chip`, `_fit`, `_plan` | what the lookups and the planner refuse, each naming the value given and what the chip has |
| `adreno_ir3_a610`, `adreno_ir3_a830` | every leaf of every type, 16 words each with random fields (a sub-encoding's field gets a word of its type), through the run-time decoder: named right, written back in its case; 20000 random words: each one named is that leaf's and writes itself back; the encoder macro on add.f r1.x, r2.x, r3.x (40100004_000C0008, as ir3-disasm reads it) |
| `lower_adreno` | the decoder and the headers lowered to C, on an a640's words |
| `adreno_regen` | REGEN mode: `gen/` against a fresh adrenogen run |
| `adreno_mesa_a610`, `adreno_mesa_a830` | REGEN mode: Mesa's reference decodes, as above (`mesalog.c` reads the logs, `mesa.lisp` judges) |
| `adreno_disasm_a610`, `adreno_disasm_a830` | REGEN mode with `XSPE_MESA_IR3_DISASM`: ir3-disasm on a word of every instruction (`words.lisp`, `disasm.cmake`) |
