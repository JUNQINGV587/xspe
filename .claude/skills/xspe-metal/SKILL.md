---
name: xspe-metal
description: "Native Metal 4 GPU host skill for xspe on macOS and iOS (`XSPE_GPU=mtl`). It covers `src/isa/mtl`, `src/isa/air`, `src/present/mtl*.lisp`, `tools/ctil/resolute/metal`, Apple Silicon TBDR, Metal 4, AIR 2.9, and strict validation. Use it for Metal commands, AIR shaders, Objective-C resolutes, Apple GPU limits, or Metal validation."
---

# Native Metal 4 host for xspe

xspe treats the Metal 4 API and binary Metal IR (AIR 2.9) as host ISAs, just like Vulkan and SPIR-V (`docs/isa.md`). On Apple Silicon macOS and iOS, `XSPE_GPU` defaults to `mtl`.

## Architecture in xspe

- **API ISA (`src/isa/mtl/`)**: Each Metal 4 command acts on the shared abstract graphics state (`src/core/gfx.lisp`). Generated SDK definitions live in `src/isa/mtl/gen/` (`tools/mtlgen`).
- **Shader ISA (`src/isa/air/`)**: AIR 2.9 LLVM bitcode wrapped in `MTLB` containers uses the 4-lane vocabulary of `src/core/shade.lisp` with a `:role :gpu` cost model.
- **Objective-C resolute (`tools/ctil/resolute/metal/`)**: Thin MRC (`-fno-objc-arc`) files connect lowered C to `Metal.framework` and `QuartzCore.framework`. The `sdl3` resolute handles `SDL_WINDOW_METAL` and `CAMetalLayer`.
- **Zero-cost limits (`cmake/mtllimits.cmake`)**: Configure-time device probes (`XSPE_MTL_LIMITS=device|spec`) and `defmodel` entries fold Apple GPU family features (`apple7` through `apple11`) into compile-time constants (`<build>/gen/mtllimits.{lisp,h}`).
- **Shared presenter (`src/present/`)**: One backend-neutral presenter core (`common.lisp`) serves `vk` (`frame.lisp`) and `mtl` (`mtlframe.lisp`) through build-time selection with zero runtime dispatch.

## Authoritative sources (`docs/refs.md`)

- `[MTLFST]`: Metal Feature Set Tables.
- `[MTLSDK]`: macOS SDK `Metal.framework` and `QuartzCore.framework` headers.
- `[MTLVAL]`: `MetalValidation(1)` manual page.
- `[MTLTBDR]`: Apple Silicon TBDR and Unified Memory Architecture guides.
- `[MTLPROF]`: Metal Performance HUD and `MTLCaptureManager` `.gputrace` capture.
- `[SDL3MTL]`: SDL3 `CAMetalLayer` and `SDL_WINDOW_METAL` integration.

## Mandatory Metal rules

- **Zero runtime capability dispatch**: Fold `MTLGPUFamily` limits and features through `defmodel` and `build-case` at transpile time (`CLAUDE.md`).
- **TBDR and unified memory discipline**: Set exact `MTLLoadAction` and `MTLStoreAction` values (`[MTLTBDR]`). Use `MTLStorageModePrivate` for render targets, `MTLStorageModeMemoryless` for transient depth or MSAA, and `MTLStorageModeShared` for unified-memory uploads. Avoid `MTLStorageModeManaged` on Apple Silicon and iOS (`[MTLSDK]`).
- **Modern binding and residency**: Use `MTL4ArgumentTable` and `MTLResidencySet` on Metal 4 (`[MTLSDK]`).
- **Strict-first validation**: Run `MTL_DEBUG_LAYER=1` in assert mode for `present_mtl_gpu`, `present_mtl_cleargpu`, and `mtl_resolute` (`[MTLVAL]`).
- **No silent wrong pixels**: Refuse, count, or name an unsupported format or feature once.
