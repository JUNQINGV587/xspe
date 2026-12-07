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
| `gen/ir3.lisp` | ir3 (generated): 37 roots, 313 leaves (265 instructions across the generations, 48 cases of field sub-encodings), each flattened: fixed bits, don't-care bits, fields, generations, override cases |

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
| M-1 | `ir3-cat6.xml` | `ldl`, `ldp`, `ldlw`, `stl`, `stp`, `stlw` (gen 300 and up) and `ldib.b`, `stib.b` (gen 600 and up) fix bits that some words satisfy for both: 9 pairs on a6xx, 10 on a7xx (with `ray_intersection`) | listed by `adreno_tables_*`; isaspec's decoder refuses such a word ("bitset conflict"), and so does this one. Mesa's reference decodes of real shaders never hit one |
| M-2 | `ir3-cat1.xml` | on a8xx, `mova-r-immed` and `mova-r-gpr` (gen 800) are `mov-immed`, `mov-gpr`, `movs-*`, `mov-rel*` with DST a0.x and DST_REL fixed: 6 more pairs | as M-1 |
| M-3 | `adreno_pm4.xml` | `INDEX_SIZE_INVALID` (`pc_di_index_size`) has no value: `rnn.c` keeps it without one, `gen_header.py` gives it 0 | `nil`; `adreno-enum-value-of` refuses it (`adreno_refuse_enum`) |
| M-4 | `a6xx.xml` | fields typed `a3xx_regid`, which no file defines | a builtin type, as `gen_header.py` has it |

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
| `adreno_refuse_field`, `_enum`, `_chip`, `_fit` | what the lookups refuse, each naming the value given and what the chip has |
| `adreno_regen` | REGEN mode: `gen/` against a fresh adrenogen run |
