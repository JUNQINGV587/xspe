# src/isa/mtl: Metal 4 GPU host ISA tables and limits

This directory holds the compile-time Apple Metal SDK tables (`gen/`),
lookup/layout registry (`registry.lisp`), build-time limit and feature
constants (`limits.lisp`), and Apple GPU family models (`model/apple7.lisp`
through `model/apple11.lisp`) for the Metal 4 baseline (`MTLGPUFamilyMetal4`,
`Apple7` and later, `[MTLFST]` Footnote 1).

## Generation (`tools/mtlgen/`)

- `tools/mtlgen/mtlgen.c`: parses curated Metal 3 and Metal 4 headers from
  Apple macOS SDK `[MTLSDK]` into `gen/{enums,types,structs,cmds}.lisp` under
  `-DXSPE_REGEN=ON` (target `mtl_gen` on macOS).
- `tools/mtlgen/limits.cmake`: encodes `[MTLFST]` (23 October 2026) limits,
  features, and pixel-format capability tables into `gen/limits.lisp` and
  `gen/formats.lisp` (target `mtl_limits_gen`, cross-platform).

## Build-time limits (`cmake/mtllimits.cmake`)

- `XSPE_MTL_LIMITS=device|spec`:
  - `device` (default on macOS with a Metal 4 GPU): compiles and runs
    `cmake/mtldevice.m` (Objective-C MRC, `-fno-objc-arc`) for `XSPE_MTL_GPU`,
    validates `supportsMetal4` and `XSPE_MTL_FAMILY`, and writes
    `<build>/gen/mtllimits.{lisp,h}`, `<build>/gen/mtlformats.lisp`, and
    `<build>/gen/mtlgpu.cmake`.
  - `spec` (default on Linux/CI or non-Metal-4 hosts): emits the pinned
    `[MTLFST]` values for `XSPE_MTL_FAMILY` (`apple7`..`apple11`) with no
    macOS hardware required.
- `(mtl-limit name)`, `(mtl-feature name)`, `(mtl-family)`, and
  `(mtl-family-at-least fam)` expand at compile time so `ctil` folds them to
  constants with zero run-time tables.

## Validation (`tests/isa/mtl/`)

- `mtl_registry`: checks enums, types, structs, descriptors, commands, and
  format entries.
- `mtl_models`: verifies `apple7`..`apple11` `defmodel` entries and
  `model-has` / `feature-case` folding.
- `mtl_layout`: checks Lisp LP64 struct sizes and member offsets against
  `<Metal/Metal.h>` compiled by Clang Objective-C (on macOS).
- `mtl_limits`, `mtl_limits_fold`, `mtl_limits_spec`, `mtl_limits_device`:
  check limit loading, constant folding in emitted C and `mtllimits.h`,
  pinned `apple7` spec values, and live Metal device compliance.
- `mtl_gen_fresh`, `mtl_limits_gen_fresh`: verify committed `gen/` matches a
  fresh generator run (`-DXSPE_REGEN=ON`).
