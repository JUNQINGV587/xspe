# Design

lisp-ps3 emulates the PlayStation 3. The emulator is not written in C. It is
written as a **machine behaviour description** in Common Lisp: the Cell PPU
and SPUs, the MFC, the RSX, LV2, the HLE firmware libraries and their hooks,
the instruction match logic, and all observable behaviour. **ctil**, a
transpiler written in C99 that runs only at build time, lowers that
description statically to efficient C99. The emulator binary contains no Lisp
runtime.

```
src/**/*.lisp --ctil (C99, build time)--> build/gen/*.c --cc--> lisp-ps3
                      |                       ^
                      +-- resolutes ----------+   tools/ctil/resolute/{unix,vulkan,sdl3}
```

## Decisions

| Topic | Decision |
|---|---|
| Dialect | A strict subset of ANSI Common Lisp. Every file also loads in a real CL (ECL), the reference implementation for tests. |
| Compile time | ctil has its own evaluator. Macros, `eval-when` and helper functions run at transpile time with full Lisp. |
| Run time | Static Lisp only: fixed-width integers, floats, structs, typed arrays. No conses, no GC, no tagged values. |
| Emission | C99. |
| AOT | One generic emulator. At first launch its recompiler translates guest code into an on-disk cache of host code. |
| Host helpers | x86-64 and SPIR-V are modelled extensively in Lisp, with encodings and semantics in the same vocabulary as the guest ISAs. ctil uses them to find the most efficient guest-to-host translation by itself, without hand-written selectors. See [isel.md](isel.md). PPU code goes to x86-64; SPU code goes to SPIR-V. |
| x86-64 source | Scraped from the Intel SDM (Vol. 2) and transliterated to Lisp at build time. The generated Lisp is committed. |
| Costs | One cost model per host ISA, chosen at build time (`LPS3_COST_CPU`, `LPS3_COST_GPU`), generated from ucas and committed. See [cost.md](cost.md). |
| GPU | RSX through Vulkan. SPU programs also become SPIR-V compute work. |
| Firmware | Entirely HLE. No PUP is needed. |
| Platform | The Lisp calls only abstract host interfaces (`defhost`). A resolute (a C99 directory in `tools/ctil/resolute/`) implements them. Supported: `unix` (FreeBSD and Linux, amd64), `vulkan`, `sdl3`. |
| Dependencies | Pinned in `cpmfile.json`, fetched through `cmake/cpmutil` only when generators run (`-DLPS3_REGEN=ON`). |
| Licence | GPL-3.0-or-later. RPCS3 (GPL-2.0-only) is a behaviour and facts reference only. No code is translated from it. |

## Layout

```
src/core     the shared vocabulary: types, bits, floats, vectors, memory, ISAs, host
src/isa/ppc      the PPU (PowerPC 64 + VMX) description
src/isa/spu      the SPU and MFC description
src/isa/rsx      the RSX (GPU): methods on the abstract graphics state, the FIFO
src/isa/spirv  host target SPIR-V: encodings and semantics (gen/ from the grammar)
src/isa/x86    host target x86-64: encodings and semantics (gen/ from the SDM)
src/isa/vk     host target Vulkan as an ISA: commands, structs, the abstract
                  graphics state the RSX is matched against (gen/ from vk.xml)
src/present  the presenter: RSX frames as Vulkan commands, shown in a window or offscreen
src/sys/ps3/lv2      the HLE firmware: LV2 syscalls and the sce libraries, by NID
tools/ctil   the transpiler (C99): src/, lisp/prelude.lisp, resolute/
tools/*gen   the generators of committed Lisp (sdmgen, spvgen, vkgen, costgen)
tests        ctest: reader, evaluator and description checked against ECL
cmake        cpmutil and the dependency glue
```

Guest areas (what the PS3 is) live in `src/<area>`. Host targets (what the
emulator translates to) live in `src/isa/<isa>`.

```
docs         this documentation
```

File names are kept to 8 characters where possible.
