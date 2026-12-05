<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/isa/gxm: the PS Vita's GPU as SceGxm drives it

Package `ISA.GXM`, a guest of the Vita (`XSPE_GUESTS a32 gxm`). The Vita's
GPU (an SGX543MP4+) is driven by command streams that the firmware's driver
writes and that nothing public describes. This area describes the GPU's state
in the units of the SceGxm interface instead: what a scene and a draw hold.
The driver (the HLE's SceGxm, `src/sys/vita/hle/gxm.lisp`) writes it; the
machine (`src/sys/vita/gpu.lisp`) derives each draw and gives it to the
presenter (`src/isel/gxmvk*.lisp`). Nothing here depends on the HLE.

| File | What |
|---|---|
| `package.lisp` | `ISA.GXM` |
| `gxp.lisp` | a GXP program in guest memory: its header and parameters; an attribute's vertex input location (its rank among the attributes), a uniform buffer's size (the end of its last uniform) |
| `format.lisp` | texture, colour surface, depth/stencil surface and vertex attribute formats as the core's texel formats (codes #x15000 up), texture swizzles as view mappings, refused formats named |
| `layout.lisp` | swizzled (`morton-yx`) and tiled (`tile32`) element indices, each one integer form: a Lisp function and the presenter's compute shader; mip levels' offsets, strides and spans; cube faces |
| `texture.lisp` | SceGxmTexture's four control words |
| `state.lisp` | the machine `sgx` (`*sgx*`): the scene's surfaces, the programs, vertex streams, textures, uniform buffers, the fixed-function state, the draw; `gxm-event`, the hook a consumer defines again |
| `cmd.lisp` | SceGxm's calls as instructions (DEFGXM): each call's parameters, their domains from gxm.h, its body on the state; the HLE's setters run these bodies |
| `plan.lisp` | the planner, loaded where the SGX is the GPU host: the calls that give wanted gfx places, found by running each command and deriving (probes, enumeration, affine solve); refused places named |
| `derive.lisp` | a draw's abstract graphics state (docs/gfx.md): targets, programs, topology, viewport, region clip, depth, stencil faces, cull, polygon modes, blend, samples; a texture unit and its sampler |

## Sources

* vita-headers `include/psp2/gxm.h` [VITAHEADERS]: the enumerations.
* ScarletNX `src/vita/gpu` [SCARLETNX]: the layouts, levels, cube faces,
  control words and GXP layout, after Vita3K [VITA3K].

## Not done

* The GPU's own command streams (an lle driver's): not described anywhere public.
* MSAA targets are drawn at one sample; YUV420 and YUV422 textures are not
  converted; PVRTC, ETC1, BC4 and BC5, X8U24, SE5M9M9M9, U2F10F10F10 are refused.
* Visibility queries: every primitive counts as visible.
* *(unverified)*: the bit layouts of U8U3U3U2, S5S5U6, X8S8S8U8, F32M; the
  LOD bias's scale; the place this driver keeps a texture's gamma mode.

## Tests (`tests/isa/gxm`)

| Test | What |
|---|---|
| `gxm_layout` | swizzled and tiled indices (each a permutation), level offsets, cube faces, format codes and swizzles, each checked by hand |
| `gxm_plan` | ten wants planned into calls, the calls run again on a fresh state, each want checked |
