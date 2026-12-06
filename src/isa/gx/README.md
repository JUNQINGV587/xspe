<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/isa/gx: the GameCube's graphics processor, described as an ISA

GX, the GameCube's graphics processor, takes a byte stream: the CPU writes
it to the write-gather pipe (0C008000h, `src/sys/gc/gx.lisp`) or leaves it
in memory as a display list. The stream is opcodes and what they take:
loads of the command processor's (CP), the transform unit's (XF) and the
raster's (BP) registers, display list calls, and draws of vertices in one
of eight vertex formats. This area describes all of it with a reference
rasterizer: every pixel of a triangle through the texture environment
(TEV), the alpha and depth tests and blending into the embedded frame
buffer (EFB), and the EFB's copies to the external frame buffer (XFB) and
to textures in memory.

Package `ISA.GX` (uses `CL` and `CORE`). The register layouts are
[LIBOGC]'s (`gx.c` writes every word the SDK sends; [YAGCD] chapter 5 names
the same); the integer arithmetic where no document gives it (the TEV's,
blending's, the copy filter's, CMPR's third and fourth colours, the RGB to
Y'CbCr conversion) is [DOLPHIN]'s, measured on consoles. Each file's header
names what it takes and what it leaves out.

| File | Role |
|---|---|
| `package.lisp` | the package and its exports |
| `state.lisp` | the machine (`flipper`): the CP, XF and BP registers, the stream's parse, four vertex slots, the EFB (colour and depth, 640 x 528), texture memory's TLUT half; the gaps; memory reads and writes |
| `tex.lisp` | the eleven texture formats' tiles and texels, the TLUTs, sampling (nearest, linear), the wrap modes |
| `raster.lisp` | the reference rasterizer: coverage in 12.4, the scissor, culling, the attributes, the TEV's stages, the alpha and depth tests, blending and logic operations, the EFB's formats |
| `vtx.lisp` | a vertex's size from the descriptor and format, its attributes (direct or indexed), the transform to the screen, the colour channels, the texture coordinate generators |
| `copy.lisp` | the EFB's copies (the vertical filter, the box filter, the XFB's Y'CbCr, the texture copy formats), its clear, the CPU's reads and writes of it |
| `cmd.lisp` | the opcodes, the CP, XF and BP writes, display lists, draws and their primitives (quads, triangles, strips, fans) |

## The interface for the machine

```lisp
(make-flipper) (gx-reset g)          ; power on
(gx-fifo-push g bytes value)         ; a write of 1, 2, 4 or 8 bytes to the pipe, high byte first
(gx-call g addr size)                ; a display list
(fl-finish g) (fl-token g) (fl-token-int g)  ; draw-dones, the last token, tokens with an interrupt
(gx-peek-color g x y alpha-read)     ; the EFB as the CPU reads it: #xAARRGGBB
(gx-peek-depth g x y) (gx-poke-color g x y argb) (gx-poke-depth g x y z)
```

GX reads its arrays, display lists, textures and TLUTs and writes its
copies in MEM1 by physical address (`mem-read`, `mem-write`, big-endian).
Everything runs when the byte that completes it arrives: GX takes no time,
and a draw-done or a token is raised at once.

## Gaps

Counted and said once each (`gx-gap-count`): a command byte that is no
command (skipped); lighting (a lit channel gives its material colour);
lines and points (not drawn); clipping (a triangle with a vertex behind the
eye is not drawn); indirect texturing; fog; pixel formats other than
RGB8_Z24 and RGBA6_Z24, copy formats not described (RG8, GB8, the depth
formats but Z24X8), a gamma other than 1.0; a display copy that scales its
lines or makes fields (copied one line to one); reads and writes past
MEM1; a display list called from a display list; the textures' level of
detail (the base level through the magnification filter); culling's
winding (front faces taken as clockwise on the screen, unconfirmed). The
coverage rule (a pixel's centre inside, top and left edges taken) and the
colour interpolation's precision are the usual ones: no document gives GX's,
so a game's exact edges may differ by a pixel.

## Next

The presenter's Vulkan path, as Fuddles and Phee chose it: GX's TEV states
through `src/present/envshade.lisp` extended to GX's combiner (a shader per
state, its cache key small, compiled ahead from the states a run records),
the EFB in Vulkan images with this rasterizer as the oracle (the pixels that
differ counted per Amberlith case), the XFB from memory now and straight from
the GPU once the EFB is there.

## Tests

`tests/isa/gx`: `gx_cmd`, the stream on hand-made cases whose values are
worked out by hand in each label (a rectangle's coverage, the finish and the
token, the TEV's add, lerp and sixteen stages, an I8 and a CMPR texture, an RGBA8 copy, a
display copy). The whole of it runs Amberlith's GameCube suites on the gc
kit: its gcgx suite's 41 cases (drawing, the TEV, every texture format, the
copies) all pass.
