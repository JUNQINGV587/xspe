# The 3dfx Voodoo (src/isa/voodoo)

The Voodoo Graphics (SST-1) and the Voodoo2, described as an ISA, as
src/isa/vk describes Vulkan: the instructions are the register writes of
[SST1] and [V2SPEC] section 5, and their meaning is stated on the abstract
graphics state (src/core/gfx.lisp, docs/gfx.md) and on a reference Voodoo
that rasterizes into memory.

| File | Role |
|---|---|
| `model/sst1.lisp`, `model/voodoo2.lisp` | the boards (`XSPE_VOODOO_MODEL`, default voodoo2): TMUs, clock, memory, features (`:setup`, `:clamp`, `:tmu-rgb-factor`, `:fog-dither`) |
| `regs.lisp` | `defisa voodoo`; `vd-register-table`, `vd-bit-table`; `vd-reg-address` (a constant of the build's model) |
| `gen/sst1.lisp`, `gen/voodoo2.lisp` | generated from the specifications by tools/vdgen (`-DXSPE_REGEN=ON`, target `vd-regen`) |
| `fields.lisp` | the fields' names, each a row of the generated bit tables (checked by voodoo_regs) |
| `state.lisp` | the machine: registers, iterated parameters, frame and texture memory, counters, `vd-refuse` |
| `format.lisp` | textureMode's formats as core formats, codes #x14000 + n |
| `combine.lisp` | the combine units: one declared expression, `*vd-combine-expr*` |
| `raster.lisp` | the reference Voodoo: coverage, parameters, TMUs, the pixel pipeline, fastfill, LFB and texture writes |
| `sem.lisp` | `defvd`: each register write's meaning; `vd-write`, the decoder |
| `cost.lisp` | the cost model (`:role :gpu`, graphics clocks) |
| `plan.lisp` | `vd-op-plan`: the presenter's operations onto instructions, or refused with a reason |
| `host.lisp` | the card through PCI (`defhost`; resolute tools/ctil/resolute/voodoo) |

src/isel/vd.lisp matches a guest's colour combination onto the colour
combine unit by search and proof (`vd-combine-match`).

## Open gaps

* The cost of a register write (cost.lisp `:state`, 1 clock) is not
  measured and has no source (refs.md [VDGAPS]).

## What the reference does not do

Counted by `vd-refuse` (state.lisp), not silently wrong: the bilinear
filter (sampled nearest), mipmaps (the level is LODmin), the detail
factor, palette and YIQ textures (formats 1, 5, 9, 14), fbzColorPath's
local override (bit 7), alpha-blend dither subtraction, anti-aliasing,
LFB writes through the pixel pipeline, LFB formats other than 0-2 and 15,
the aliased register map (fbiInit3 bit 0). The Voodoo2's triangle setup
registers (sSetupMode ... sDrawTriCMD), its CMDFIFO and its blitter are in
the register table but have no DEFVD yet.

Where [SST1] and [MAME] differ, the specification wins: fog's difference
is signed and the sum clamped once (MAME clamps the product to 0..255).

## Tests (tests/isa/voodoo)

`voodoo_regs` (the tables against the bit rows and optn64's offsets),
`voodoo_regen` (REGEN builds), `voodoo_raster` (hand-computed pixels),
`voodoo_plan`, `voodoo_combine` (about 9 minutes), `lower_voodoo_lower`.
