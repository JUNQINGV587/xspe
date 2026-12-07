# src/isa/i915: Intel GPUs (gen 4 to Xe3P)

Package `ISA.I915`. Intel's integrated GPUs, described below their API: the command streamer's commands
(what a batch buffer holds), the MMIO registers, and the EU shader ISA's encodings. The goal is a GPU host
with no Mesa in between on FreeBSD and Linux: the kit writes the batch buffers and the shader words itself,
and the freebsd-drm host hands them to the kernel's driver, i915 or xe. The tables cover every generation
Mesa's genxml describes, gen 4 to Xe3P; the EU's encodings every generation Mesa's compilers write.

There is a model for each generation; `XSPE_I915_MODEL` selects one (default `cfl`, the UHD 630 of
fbsd-srv's i5-9400). The ids are from Mesa's PCI tables ([MESAPCI]: `crocus_pci_ids.h` to gen 7.5,
`iris_pci_ids.h` from gen 8):

| Model | GPU | Device | :gen | :eu-encoding |
|---|---|---|---|---|
| `i965` | Broadwater, 965G | 29A2 | 40 | Gen4 |
| `g4x` | Eaglelake, G45/G43 | 2E22 | 45 | Gen45 |
| `ilk` | Ironlake, HD Graphics | 0042 | 50 | Gen5 |
| `snb` | Sandy Bridge GT2, HD 3000 | 0126 | 60 | Gen6 |
| `ivb` | Ivy Bridge GT2, HD 4000 | 0162 | 70 | Gen7 |
| `hsw` | Haswell GT2, HD 4600 | 0412 | 75 | Gen75 |
| `bdw` | Broadwell GT2, HD 5500 | 1616 | 80 | Gen8 |
| `cfl` | Coffee Lake GT2, UHD 630 | 3E98 | 90 | Pre_Xe |
| `icl` | Ice Lake GT2, Iris Plus | 8A52 | 110 | Pre_Xe |
| `tgl` | Tiger Lake GT2, Iris Xe | 9A49 | 120 | Xe |
| `mtl` | Meteor Lake U | 7D40 | 125 | Xe |
| `lnl` | Lunar Lake (Xe2) | 64A0 | 200 | Xe2 |
| `ptl` | Panther Lake (Xe3), Arc B390 | B080 | 300 | Xe2 |
| `nvl` | Nova Lake P (Xe3P) | D750 | 350 | Xe3P |

`cfl` and `tgl` also have Mesa's topology (slices, EUs, threads); the others give the generation, the
encoding, the id and, where the xe driver runs them (`tgl` on), `:pat-wc`, the PAT index a VM_BIND of a
write-combined buffer takes.

The name: "i915" is the kernel driver of gens 4 to 12.5; Xe2 and later run on the xe driver only, and
Intel calls the generations "Gfx" (Mesa: `GFX_VER`) or "Xe". The name fits the newer parts badly; it
is kept until decision (f) is taken.

Nothing here is typed from a manual. The facts come from Mesa's Intel driver ([MESAINTEL], MIT): genxml
for the commands, registers, enums and structs, and the JSON encodings and opcode table of its EU
compiler. `tools/i915gen` reads them and writes `gen/`.

| File | What |
|---|---|
| `package.lisp` | `ISA.I915` |
| `model/<name>.lisp` | the models (core `defmodel`, role `:gpu`), one a generation: `:gen` (genxml's generation as Mesa's verx10: 40 to 350), `:eu-encoding`, the device ID, `:pat-wc` (gen 12 on) and, for `cfl` and `tgl`, Mesa's device properties |
| `genxml.lisp` | `defi915-enum`, `-struct`, `-cmd`, `-reg`, their registries, the lookups on the model's generation (`i915-cmd-spec`, `i915-field-spec`, `i915-pack-dword`, `i915-cmd-opcode`, `i915-cmd-of` ...); the run-time macros `i915-cmd-header`, `i915-cmd-length`, `i915-dword`, `i915-reg`, `i915-field`, `i915-enum-value` |
| `gen/structs.lisp` | the enums and structs (generated): 29 enum forms, 163 struct forms |
| `gen/cmds.lisp` | the commands (generated): 774 forms |
| `gen/mmio.lisp` | the MMIO registers (generated): 159 forms |
| `defeu.lisp` | `defi915-encoding`, `defi915-op`, the lookups (`i915-encoding-spec`, `i915-eu-field-spec`, `i915-op-hw`, `i915-op-of-hw`), `i915-eu-put` / `i915-eu-get` (fields to and from the 128-bit word as two 64-bit halves); the run-time macros `i915-eu-word`, `i915-eu-opcode` |
| `gen/eu.lisp` | the EU (generated): 12 encodings (elk's Gen4, Gen45, Gen5, Gen6, Gen7, Gen75, Gen8; Pre_Xe, Xe, Xe2, Xe3P, Xe3P_64bit) with their fields, sub-fields and compact fields, 92 opcodes with each encoding's number, format, sources and properties |
| `kmd.lisp` | the kernel's drivers, i915 and xe: 41 argument structs (drm.h's version and gem_close are core's), 32 request numbers (Linux and FreeBSD), the constants; over core's `defkmd-struct` and `kmd-ioc` (src/core/kmd.lisp) |
| `drm.lisp` | the freebsd-drm host: the driver's steps on i915 or xe, picked by its name (open the render node, check the device, a context or a VM and a queue, buffers mapped write-combined at addresses of their own, a batch, a wait of one second at most) over core's `host-dev-*` primitives (the unix resolute's open, ioctl, mmap and clock); FreeBSD's request numbers; a reference kernel for `ctil --eval` of either driver that runs MI_STORE_DATA_IMM |

Each generated form carries `:gens`, the generations on which it reads the same. The forms per generation:

| Gen | command | register | enum | struct |
|---|---|---|---|---|
| 40 (BW) | 29 | 0 | 8 | 15 |
| 45 (G4X) | 30 | 0 | 8 | 15 |
| 50 (ILK) | 33 | 0 | 8 | 16 |
| 60 (SNB) | 95 | 13 | 8 | 19 |
| 70 (IVB) | 136 | 45 | 8 | 22 |
| 75 (HSW) | 163 | 52 | 9 | 25 |
| 80 (BDW) | 177 | 50 | 11 | 28 |
| 90 (SKL, CFL) | 228 | 55 | 12 | 46 |
| 110 (ICL) | 230 | 48 | 12 | 53 |
| 120 (TGL) | 260 | 72 | 12 | 57 |
| 125 (DG2, MTL) | 278 | 82 | 16 | 65 |
| 200 (Xe2) | 283 | 83 | 19 | 65 |
| 300 (Xe3) | 283 | 83 | 21 | 65 |
| 350 (Xe3P) | 291 | 83 | 23 | 69 |
| all, distinct forms | 774 | 159 | 29 | 163 |

Gen 12.5 and later count the structs of their ray-tracing file (`gen125_rt.xml` ...: 6 at 12.5 to Xe3,
10 at Xe3P).

The EU, opcodes and fields (sub-fields, compact fields) per encoding:

| Encoding | Generations | Opcodes | Fields | Sub-fields | Compact |
|---|---|---|---|---|---|
| Gen4 | 4 | 48 | 149 | 0 | 14 |
| Gen45 | 4.5 | 51 | 148 | 0 | 15 |
| Gen5 | 5 | 50 | 150 | 0 | 15 |
| Gen6 | 6 | 51 | 147 | 0 | 15 |
| Gen7 | 7 | 62 | 151 | 0 | 14 |
| Gen75 | 7.5 | 64 | 151 | 0 | 14 |
| Gen8 | 8 | 65 | 158 | 0 | 29 |
| Pre_Xe | 9 to 11 | 68 | 83 | 61 | 28 |
| Xe | 12, 12.5 | 64 | 86 | 1 | 22 |
| Xe2 | Xe2, Xe3 | 66 | 86 | 1 | 22 |
| Xe3P | Xe3P | 64 | 88 | 1 | 22 |
| Xe3P_64bit | Xe3P (a second form) | 66 | 92 | 1 | 22 |

Gen4 to Gen8 are elk's (`src/intel/compiler/elk`, the compiler Mesa keeps for them): its field names, not
the JSON's. Gen75's fields are Gen7's (elk reads ver >= 7 for both); it is an encoding of its own because
its opcodes differ (`dim`, `calla`).

## Generating the tables

`tools/i915gen` (C99, built only with `-DXSPE_REGEN=ON`) reads Mesa's release tarball, which
`cpmfile.json` pins (`mesa`, 26.3.1, SHA-512), through `tools/xmlr`:

* `src/intel/genxml/gen40.xml` to `xe3p.xml`, every generation `meson.build` lists, each with what it
  imports, merged as `intel_genxml.py` merges them: a local item replaces an imported one of the same
  tag and name, an `exclude` drops one; from gen 12.5 on with its ray-tracing file (`gen125_rt.xml` ...,
  structs only, no name in both). Every enum, struct, instruction and register, as `defi915-*` forms;
  one form for the generations where it is the same text. A file's `gen` attribute is checked against
  the verx10 i915gen gives it.
* `src/intel/compiler/gen/pre_xe.json` and `xe.json`: each encoding's fields, flattened as
  `gen_inst_info.py` flattens an import (the encoding's own fields first, an imported field it sets to
  null dropped).
* `src/intel/compiler/gen/gen_opcodes.py`: each opcode's numbers per encoding (a missing key takes the
  one before, as `normalize_hw_opcode` does), its format, sources and properties.
* `src/intel/compiler/elk/elk_inst.h`: gens 4 to 8, the macro calls at the start of a line (F, FC, FJ,
  F8, FF, ELK_IA1_ADDR_IMM, ELK_IA16_ADDR_IMM) with their arguments evaluated for each generation (a
  number, MD(n), `devinfo->ver`, `devinfo->verx10`, the comparisons, `&&`, `||`): a range of -1 or a
  false condition is a field the generation does not have. The compact fields are those after the
  `#define` that writes `elk_compact_inst`. `elk_eu.c`'s `opcode_descs` give the opcodes, their
  generations read through `intel_gfx_ver_enum.h`'s bits; an opcode is gen_opcodes.py's when its IR
  name is that one's enum name (elk's `cont` is `continue`), else one of format `ELK`.

It reads data only. Every tag and attribute of genxml is known to it: a new one stops it with the file,
the line and the name. It checks that a field's type is a builtin, a fixed-point type or an enum or
struct of the same generation. A field or group past its element's length is kept, marked `:outside`,
and listed at the end of `gen/cmds.lisp` (Mesa's pack writes the length only; these are mostly video
commands and the variable-length MI commands).

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build --target i915-regen`; the test
`i915_regen` (REGEN mode) requires identical files.

## Tests (tests/isa/i915)

| Test | What |
|---|---|
| `i915_tables_<model>` (14) | the forms per kind; every command's header read back to the command on its engines (`i915-cmd-of`); the headers, opcodes, lengths and engines of the common commands; every register by offset; the macros, where the generation has the command |
| `i915_eu_<model>` (14) | the model's encoding: its fields, its opcodes (each number names one opcode), every field written and read back (a field whose ranges share a bit named, not written) |
| `i915_kmd` | every request number on Linux and FreeBSD, every struct's layout |
| `i915_drm`, `i915_drm_xe` | the smoke program's steps against the reference kernel, on i915 (`cfl`) and on xe (`lnl`) |
| `i915_refuse_cmd`, `_field`, `_fit`, `_enum`, `_op` | the refusals: a command not on the generation, an unknown field, a value too wide, an unknown enum value, an opcode not in the encoding |
| `i915_regen` (REGEN) | `gen/` regenerated is identical |
| `i915_kmd_layout` (REGEN) | `kmd.lisp` against Mesa's `i915_drm.h`, `xe_drm.h` and `drm.h`: sizes, offsets, request numbers (the OS the test runs on), constants |
| `i915_pack_<model>` (14, REGEN) | the tables against Mesa's own pack and unpack functions (`gen_pack_header.py` on the same genxml files): lengths, biases, offsets, each command's header, each field packed alone (where it starts) and unpacked from all ones (where it ends); on `ivb` and `hsw` the pack alone (Mesa's `--unpack` fails there) |

## The freebsd-drm host

`drm.lisp` talks to the kernel's i915 driver (FreeBSD's drm-kmod `i915kms`) with no Mesa and no Vulkan
between, through core's device primitives (`src/core/kmd.lisp`: `host-dev-open`, `-ioctl`, `-map` ...,
which the unix resolute gives on every POSIX host). It is not a resolute of its own: the steps are Lisp,
the request numbers FreeBSD's.

The driver is picked by its name (DRM_IOCTL_VERSION): the first render node whose driver is `i915` or
`xe`. On xe the same steps take its own ioctls: the device id from DEVICE_QUERY's CONFIG, a VM, the
system memory's placement (MEM_REGIONS), a queue on the render engine, each buffer bound in the VM at its
address with the model's `:pat-wc`, DRM_XE_EXEC, and a syncobj (drm.h) signalled by each bind and batch
and waited for with an absolute timeout one second ahead (`host-dev-now-ns`, CLOCK_MONOTONIC). xe is not
run on a device here: FreeBSD's drm-kmod has no xe driver, and fbsd-srv's UHD 630 is i915's. The test
`i915_drm_xe` runs the steps against the reference kernel.

The smoke run (`tests/isa/i915/smoke.lisp`) writes a batch of MI_STORE_DATA_IMM (C0FFEE15 to a second
buffer) and MI_BATCH_BUFFER_END, runs it on the render engine and reads the value back. The test
`i915_drm` runs it against the reference kernel. On the device:

```sh
cmake --build build --target i915_smoke && build/tests/i915_smoke    # "i915: PASS"
```

The render node (`/dev/dri/renderD128`) is `root:video 0660`: the user that runs it must be in the
group `video`.

The reference kernel refuses a command that the genxml tables do not name, an MI_STORE_DATA_IMM whose
length does not agree with its "Store Qword" bit, and a qword store that is not 8-aligned. Every batch
that the device is given is first run there.

## The PS3's RSX on the i915 (XSPE_GPU=i915)

With `-DXSPE_GPU=i915` a machine's presenter is `src/present/i9frame.lisp`. It opens the render node
(and only the render node: no mode setting, no register of the device written) and has two buffers of
16 MiB, the batch and the fill target. `present-i9-fill-guest` fills a rectangle of guest memory with one
value: MI_STORE_DATA_IMM commands of a qword each (two pixels), at most 262144 pixels a batch, each batch
waited for (1 s at most), each row then copied to guest memory. A failed batch or wait turns the GPU off
for the rest of the run; no batch is submitted again.

The PS3 (`src/sys/ps3/presenti9.lisp`) gives the GPU its clears of colour target 0 (A8R8G8B8, A8B8G8R8
and their X8 forms). It refuses and counts other targets, partial colour masks and other formats. It
counts depth clears and draws, which it does not do. A flip shows the display buffer from guest memory.

| Test | What |
|---|---|
| `i915_fill` | the presenter's fill against the reference kernel: a 5 x 3 fill (an odd count, so a dword store ends the batch) and a 7 x 5 fill in three batches; guest memory read back |
| `i915_filldev` (target, not a ctest) | the same fill on the device in steps (5 x 3, 512 x 512, 1280 x 720), each step only when the one before held its value |

```sh
cmake -S . -B build-ps3i9 -G Ninja -DXSPE_MACHINE=ps3 -DXSPE_GPU=i915 -DXSPE_MACHINE_INTERP=ON
timeout 900 build-ps3i9/kit.ps3.cell.hle --shot --frames 120 --deterministic game.iso
```

## Not yet described

* The EU's semantics, a decoder and an encoder over whole instructions (the sub-fields' places in a
  word, the compaction tables).
* What Mesa does not describe as data: the MI commands of gens 4 to 5 (no MI_NOOP or
  MI_BATCH_BUFFER_END in `gen40.xml` to `gen50.xml`: crocus writes them as constants) and their MMIO
  registers (none before gen 6); elk's message descriptor (`elk_inst_send_desc`) and immediates, written
  as C functions, not field macros; the topology of the models other than `cfl` and `tgl`.
* What Mesa describes oddly, kept as it is: Xe3P's and Xe3P_64bit's UNCOMP_2SRC_DATATYPE has bit 39
  twice (`xe.json`; listed at the end of `gen/eu.lisp`); elk's 3-source fields exist on gens 4 and 5
  too (elk_inst.h asserts nothing there); `gen_pack_header.py --unpack` fails on `gen70.xml` and
  `gen75.xml` (a field of no name) and writes a call to a missing `_mbo_unpack` for `gen110.xml`'s
  3DSTATE_3D_MODE.Mask; its pack writes one address a dword (xe2.xml's RENDER_SURFACE_STATE: Append
  Counter Address is under Auxiliary Surface Base Address).
* A 3D pipeline (the RSX's draws): on Gen9 a clear or a draw needs EU shaders. Gen9 has no blitter
  fill command in genxml (XY_COLOR_BLT and the like are in the Gen12 files only).
