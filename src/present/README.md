# src/present: the abstract graphics state on Vulkan, shown

The presenter draws what the abstract graphics state says
(`src/core/gfx.lisp`, [docs/gfx.md](../../docs/gfx.md)), whatever GPU
wrote it, with Vulkan commands recorded by the emitter of `src/isa/vk`,
and shows each frame in an SDL3 window or offscreen. Every machine uses
it: the device layer's host interfaces are declared once, here
(`hosts.lisp`), and nothing in it names a GPU. What only one GPU needs is
that GPU's pair with Vulkan: the RSX's draws from guest memory, its
programs, textures and surfaces are `src/isel/rsxvk*.lisp` (package
`RSXVK`), loaded when the build's guests include the RSX.

Package `PRESENT` (uses `CL`, `CORE`, `ISA.VK`; the SPIR-V builder of
`ISA.SPIRV` by qualified names). It loads after the Vulkan and SPIR-V
areas, before `src/isel` (whose pairs use it).

| File | Role |
|---|---|
| `package.lisp` | the package and its exports |
| `hosts.lisp` | the device layer as `defhost`s (`host-vkp-*`): open, images, upload buffer, frames, pixels, dump |
| `shader.lisp` | the placeholder SPIR-V vertex and fragment shaders, built at run time (kept as a fallback and for tests) |
| `frame.lisp` | the presenter: frames, renderings to the state's targets, clears, pipelines (`present-pass`, `present-clear`, `present-pipeline`, `present-frame-end`); `present-gpu-open`/`-close`, which a GPU's pair defines again |
| `picture.lisp` | pictures a machine makes itself (a display area read on the CPU), uploaded and shown (`present-picture`, `present-show`) |

| The RSX's pair (`src/isel`) | Role |
|---|---|
| `rsxvk.lisp` | the package `RSXVK`; draws (`present-draw`: arrays, indices, quads, the pipeline state, dynamic state) and flips (`present-flip`) |
| `rsxvkpg.lisp` | the RSX's vertex and fragment programs as shader modules: translated (`src/isel/rsxspvt.lisp`), cached by code and key, their constants uploaded and bound per draw ([docs/shade.md](../../docs/shade.md)) |
| `rsxvktx.lisp` | the texture cache: images, views, samplers, pushed bindings, render to texture ([docs/texfmt.md](../../docs/texfmt.md)) |
| `rsxvkvx.lisp` | every RSX vertex array as vertex input, converted by its format's plan |
| `rsxvksf.lisp` | write-back of display buffers, CPU-drawn display buffers |

The PS3 machine defines `rsx-event` again over `present-clear`,
`present-draw` and `present-flip` (`src/sys/ps3/present.lisp`); the PS1
and the PS2 show the pictures their display circuits make
(`src/sys/ps1/show.lisp`, `src/sys/ps2/show.lisp`).

### Textures for the shader translation

Set 0 of the pipeline layout holds the textures: 20 combined image
samplers, pushed per draw (`VK_KHR_push_descriptor`); binding u is RSX
texture unit u (0..15 fragment, 16..19 vertex). An unset unit is a 1 x 1
(0, 0, 0, 0) dummy of its kind (a plain 2D one for kind none).

| Form | What |
|---|---|
| `(present-texture-kind rsx u)` | the canonical `texture-kind`: none 0, d2 1, d3 2, cube 3, d2-shadow 4, cube-shadow 5 (1D is d2; shadow: Depth=1 images, `OpImageSampleDref*`) |
| `(present-texture-control rsx u)` | bits 0..3 BX2 (x*2-1) of R G B A, 4..7 signed, 8..11 sRGB to linear (what no view format does), 12 unnormalised coordinates (divide by the size), 13 alpha kill |
| `(present-prepare-textures p rsx mask)` | before the rendering: uploads, layouts of the units in MASK, those the programs sample (present-draw calls it) |
| `(present-bind-textures p rsx mask)` | after the pipeline: push the units in MASK (present-draw passes #xFFFFF until the programs give their mask) |
| `(present-texture-view u)`, `(present-texture-sampler u)` | this draw's handles |

## Using it

```lisp
(present-open 1280 720 0)     ; 0 window if there is a display, else offscreen; 1 window; 2 offscreen
...                           ; run the GPU: its events are presented
(present-poll)                ; 1 once the window was asked to close
(host-vkp-pixel x y)          ; offscreen: the shown frame's pixel, R G B A from the top byte
(host-vkp-dump "frame.ppm")   ; offscreen: the shown frame as a PPM
(present-close)
```

`KIT_PRESENT_DUMP=<dir>` makes the device layer write every offscreen
frame as `<dir>/frame-NNNNN.ppm`; `KIT_VK_DEVICE=<n>` picks a physical
device (default: the first discrete GPU).

## What an event becomes

| Event | Vulkan |
|---|---|
| first event of a frame | `host-vkp-frame-begin`: a command buffer (the last frame waited for) |
| clear, draw for other surfaces | end the rendering, a barrier, `vkCmdBeginRendering` to the surfaces' images (the planner's `:pass :restart`) |
| clear | `vkCmdClearAttachments`, clamped to the rendering |
| draw | pipeline (cached), dynamic state, vertex/index data, `vkCmdDraw[Indexed]` |
| flip | end the rendering; `host-vkp-frame-end` shows the display buffer's image |

* **Images.** A surface (colour or depth) is an image per guest address,
  width, height and VkFormat, made on first use (`host-vkp-image`, 32 in a
  cache). Colour images stay in `COLOR_ATTACHMENT_OPTIMAL`, depth images
  in `DEPTH_(STENCIL_)ATTACHMENT_OPTIMAL`. The guest memory behind a
  surface is not read or written yet: a frame the CPU draws shows black.
* **Pipelines.** The RSX state is copied to a scratch state and adjusted:
  the placeholder shaders, one viewport and scissor, Vulkan's topology,
  one sample, arrays 0 and 3 only (each its own binding), the formats of
  the rendering. The key is an FNV-1a hash of every baked field that none
  of the presenter's dynamic states covers (derived at expansion time
  from `gfx-baked-fields` and `vk-field-dynamic-mask`, as `vk-pipeline-apply`
  derives what a pipeline overrides); 64 pipelines in a cache.
* **Dynamic state.** Viewport, scissor, cull mode, front face, depth
  test/write/compare, stencil reference, blend constants: set before every
  draw (TODO: only what changed, with `vk-state-change-plan`).
* **Data.** Vertex arrays 0 and 3 are copied from guest memory into a 16
  MiB host-visible buffer (reset each frame), each component swapped to
  little-endian by its size (`rsx-vertex-component-bytes`); without array 3
  a white constant (stride 0) is bound. Indices become u32, the restart
  index all ones (the planner's `:data` route), quads two triangles each.
  Topologies: quad strips draw as triangle strips, polygons as fans, line
  loops as line strips (without the closing line).

### The programs

Every draw uses the RSX's own programs, translated to SPIR-V
(`program.lisp`, [docs/shade.md](../../docs/shade.md)): `present-draw`
calls `present-programs` first (modules from the cache or translated, the
constant banks into the upload buffer and bound as set 1), then prepares
and binds only the textures they sample (`present-program-texture-mask`).
A draw whose programs cannot be translated is skipped.

### The placeholder shaders

Before the RSX programs were translated, every draw used one pair built with
`spv-op` (SPIR-V 1.0, validated by `spirv-val`); it is still made at open:

* vertex: location 0 (array 0) to `Position` unchanged (the arrays are
  taken to hold clip coordinates), location 3 (array 3, the diffuse
  colour) to output location 0;
* fragment: input location 0 to colour attachment 0.

It drew a game's geometry as untextured, untransformed, vertex-coloured
triangles.

### Skipped

Counted in `pr-skipped`: a draw without a fragment program or whose
programs fail to translate, arrays with no VkFormat (CMP), a zero viewport
or scissor, surfaces with no format, more data than the upload buffer
holds. A colour clear with a partial channel mask clears every channel
(TODO: a masked clear is a draw).

## The device layer (resolute vulkan: `present.c`; resolute sdl3)

`tools/ctil/resolute/vulkan/present.c` holds what is platform, not command:
the Vulkan 1.3 instance and device (dynamic rendering, separate
depth/stencil layouts, and the extensions the emitter's pipeline chains
name: depth clip enable, provoking vertex, colour write enable, line
rasterization), the command pool, one frame in flight with a fence, the
images, the upload buffer, an empty pipeline layout, and showing a frame:

* offscreen: the image is blitted to an RGBA8 image, copied to a
  host-visible buffer and waited for; `host-vkp-pixel` and
  `host-vkp-dump` read it;
* window (built with `-DCTIL_HAVE_SDL3` and `tools/ctil/resolute/sdl3`):
  SDL3 opens the window and gives the instance extensions and the surface;
  the image is blitted to the acquired swapchain image (FIFO present
  mode) and presented; `host-vkp-poll` handles the window's events.

The description never calls SDL; the window is a mode of `host-vkp-open`.

## Tests (`tests/present`)

| Test | What |
|---|---|
| `present_trace` | `frame.lisp` (a clear of colour and depth/stencil, a red triangle, a green quad, a flip) against the reference device and the reference Vulkan (the `defvk` model): every device call and Vulkan command with its structs (golden output) |
| `present_gpu` | the same lowered with the unix and vulkan resolutes, run offscreen on the real device: the counts and six pixels of the shown frame against `gpu.out`; the frame is left in `build/tests/present/present.ppm`. Skipped without a device |
| `present_sdl3` | the device layer with the window and the sdl3 resolute compile |

The frame of `present_gpu`, 64 x 32: the top left half red (the
triangle), the bottom right 16 x 8 green (the quad), the rest the clear
colour `#204080`. Run with `VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation`
it reports nothing.

To run a frame in a window by hand, compile like `gpu.cmake` with
`-DCTIL_HAVE_SDL3 -I<SDL3 include> sdl3/sdl3.c -lSDL3` added and open
with mode 1 (or 0 with `DISPLAY` set).
