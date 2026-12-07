# src/isa/i915: Intel GPUs (Gen9.5 to Gen12.5)

Package `ISA.I915`. Intel's integrated GPUs, described below their API: the command streamer's commands
(what a batch buffer holds), the MMIO registers, and the EU shader ISA's encodings. The goal is a GPU host
with no Mesa in between on FreeBSD and Linux: the kit writes the batch buffers and the shader words itself,
and a resolute hands them to the kernel's i915 driver. This is the scaffolding: the tables, the lookups
and the driver's interface. No semantics, no host and no resolute yet.

The first model is the Coffee Lake UHD 630 (8086:3E98, Gen9.5, model `cfl`), the iGPU of fbsd-srv's
i5-9400; the second is Tiger Lake's Iris Xe (8086:9A49, Gen12, model `tgl`). `XSPE_I915_MODEL` selects one.

Nothing here is typed from a manual. The facts come from Mesa's Intel driver ([MESAINTEL], MIT): genxml
for the commands, registers, enums and structs, and the JSON encodings and opcode table of its EU
compiler. `tools/i915gen` reads them and writes `gen/`.

| File | What |
|---|---|
| `package.lisp` | `ISA.I915` |
| `model/cfl.lisp`, `model/tgl.lisp` | the models (core `defmodel`, role `:gpu`): `:gen` (genxml's generation as Mesa's verx10: 90, 120), `:eu-encoding` (`Pre_Xe`, `Xe`), the device ID and Mesa's device properties |
| `genxml.lisp` | `defi915-enum`, `-struct`, `-cmd`, `-reg`, their registries, the lookups on the model's generation (`i915-cmd-spec`, `i915-field-spec`, `i915-pack-dword`, `i915-cmd-opcode`, `i915-cmd-of` ...); the run-time macros `i915-cmd-header`, `i915-cmd-length`, `i915-dword`, `i915-reg`, `i915-field`, `i915-enum-value` |
| `gen/structs.lisp` | the enums and structs (generated): 17 enum forms, 78 struct forms |
| `gen/cmds.lisp` | the commands (generated): 427 forms |
| `gen/mmio.lisp` | the MMIO registers (generated): 119 forms |
| `defeu.lisp` | `defi915-encoding`, `defi915-op`, the lookups (`i915-encoding-spec`, `i915-eu-field-spec`, `i915-op-hw`, `i915-op-of-hw`), `i915-eu-put` / `i915-eu-get` (fields to and from the 128-bit word as two 64-bit halves); the run-time macros `i915-eu-word`, `i915-eu-opcode` |
| `gen/eu.lisp` | the EU (generated): 5 encodings (Pre_Xe, Xe, Xe2, Xe3P, Xe3P_64bit) with their fields, sub-fields and compact fields, 78 opcodes with each encoding's number, format, sources and properties |
| `kmd.lisp` | the kernel's i915 driver: 21 argument structs (drm.h's two are core's), 20 request numbers (Linux and FreeBSD), the constants; over core's `defkmd-struct` and `kmd-ioc` (src/core/kmd.lisp) |
| `drm.lisp` | the freebsd-drm host: the driver's steps (open the render node, check the device, a context, buffers mapped write-combined and pinned, a batch, a wait) over core's `host-dev-*` primitives (the unix resolute's open, ioctl and mmap); FreeBSD's request numbers; a reference kernel for `ctil --eval` that runs MI_STORE_DATA_IMM |

Each generated form carries `:gens`, the generations on which it reads the same. The forms per generation:

| Kind | Forms | gen 90 (SKL, CFL) | gen 110 (ICL) | gen 120 (TGL) | gen 125 (DG2, MTL) |
|---|---|---|---|---|---|
| command | 427 | 228 | 230 | 260 | 278 |
| register | 119 | 55 | 48 | 72 | 82 |
| enum | 17 | 12 | 12 | 12 | 16 |
| struct | 78 | 46 | 53 | 57 | 59 |

The EU: Pre_Xe (Gen9 to Gen11) has 68 opcodes, 83 fields, 61 sub-fields and 28 compact fields; Xe (Gen12
to Gen12.5) has 64 opcodes, 86 fields, 1 sub-field and 22 compact fields.

## Generating the tables

`tools/i915gen` (C99, built only with `-DXSPE_REGEN=ON`) reads Mesa's release tarball, which
`cpmfile.json` pins (`mesa`, 26.3.1, SHA-512), through `tools/xmlr`:

* `src/intel/genxml/gen90.xml`, `gen110.xml`, `gen120.xml`, `gen125.xml` and what each imports (down
  to `gen40.xml`), merged as `intel_genxml.py` merges them: a local item replaces an imported one of
  the same tag and name, an `exclude` drops one. Every enum, struct, instruction and register, as
  `defi915-*` forms; one form for the generations where it is the same text.
* `src/intel/compiler/gen/pre_xe.json` and `xe.json`: each encoding's fields, flattened as
  `gen_inst_info.py` flattens an import (the encoding's own fields first, an imported field it sets to
  null dropped).
* `src/intel/compiler/gen/gen_opcodes.py`: each opcode's numbers per encoding (a missing key takes the
  one before, as `normalize_hw_opcode` does), its format, sources and properties.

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
| `i915_tables_cfl`, `_tgl` | the forms per kind; every command's header read back to the command on its engines (`i915-cmd-of`); the headers, opcodes, lengths and engines of the common commands; every register by offset; the macros |
| `i915_eu_cfl`, `_tgl` | the model's encoding: its fields, its opcodes (each number names one opcode), every field written and read back |
| `i915_kmd` | every request number on Linux and FreeBSD, every struct's layout |
| `i915_refuse_cmd`, `_field`, `_fit`, `_enum`, `_op` | the refusals: a command not on the generation, an unknown field, a value too wide, an unknown enum value, an opcode not in the encoding |
| `i915_regen` (REGEN) | `gen/` regenerated is identical |
| `i915_kmd_layout` (REGEN) | `kmd.lisp` against Mesa's `i915_drm.h` and `drm.h`: sizes, offsets, request numbers (the OS the test runs on), constants |
| `i915_pack_cfl`, `_tgl` (REGEN) | the tables against Mesa's own pack and unpack functions (`gen_pack_header.py` on the same genxml file): lengths, biases, offsets, each command's header, each field packed alone (where it starts) and unpacked from all ones (where it ends) |

## The freebsd-drm host

`drm.lisp` talks to the kernel's i915 driver (FreeBSD's drm-kmod `i915kms`) with no Mesa and no Vulkan
between, through core's device primitives (`src/core/kmd.lisp`: `host-dev-open`, `-ioctl`, `-map` ...,
which the unix resolute gives on every POSIX host). It is not a resolute of its own: the steps are Lisp,
the request numbers FreeBSD's.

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
* The genxml generations Xe2 and later (`xe2.xml` ...), which the i915 driver does not run: they need
  the xe driver's interface.
* A 3D pipeline (the RSX's draws): on Gen9 a clear or a draw needs EU shaders. Gen9 has no blitter
  fill command in genxml (XY_COLOR_BLT and the like are in the Gen12 files only).
