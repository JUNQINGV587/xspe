# Guest to host translation

lisp-ps3 is an AOT emulator. Guest code is translated once into host code
and cached. Nobody writes the translation rules by hand. Both sides are
described in the same Lisp vocabulary, and ctil derives the selection.

| Guest | Host | Host description |
|---|---|---|
| PPU (PowerPC 64, VMX) | x86-64 | `src/target/x86`, scraped from the Intel SDM, Vol. 2 |
| SPU | SPIR-V (compute) | `src/target/spirv`, from the SPIR-V grammar plus semantics |
| RSX | Vulkan | `src/target/vk`: commands are instructions, their arguments the operands; semantics are effects on the abstract graphics state (`src/core/gfx.lisp`) |

The two pairs are symmetrical. In both, the host ISA is modelled in full:
every host instruction has its encoding and its semantics as a `definsn` body
in the core vocabulary (`docs/lisp.md`). Neither host ISA is ever emulated.
Its description is helper code, there so that ctil can find, for each guest
operation, the cheapest sequence of host operations with the same meaning.

## How the match works (plan)

1. ctil macroexpands each guest instruction's semantics into a canonical
   expression tree over the core forms (`wrap`, `sext`, `ldb`, `vmap`, ...).
2. It does the same for each host instruction, with its operands as
   variables.
3. At build time it tiles the guest trees with host trees (tree pattern
   matching with costs), with algebraic rewrites as needed. The result is an
   emitter per guest instruction: C code that, at run time, writes the host
   instructions for one decoded guest instruction into the code cache.
4. A guest operation that no tiling covers falls back to a call to its
   lowered semantics function. That is always correct, only slower.

For the match to work, guest and host must spell one meaning the same way.
That is why `src/core` is small and why its forms are canonical.

## Status

`src/isel/match.lisp` (package `LPS3.ISEL`) is a first cut. For SPU → SPIR-V
it matches one SPU instruction to one SPIR-V operation on 32-bit lanes, by
unifying semantics; `tests/isel/spu.lisp` prints the table. Today 11 SPU
instructions are found this way (`a`, `ai`, `sf`, `sfi`, `and`, `or`, `xor`,
`andi`, `ori`, `xori`, `iohl`). Nothing is hand-written: an immediate becomes
a splatted constant operand, and operand order (`sf` is `rb - ra`) comes out
of the unification.

Next:

* tiling: covering one guest operation with several host operations
  (`andc` = OpBitwiseAnd + OpNot, compares = OpIEqual + OpSelect), priced by
  the build-time cost model (`docs/cost.md`);
* 8- and 16-bit lanes, which a uvec4 does not have directly;
* the same matcher for PPU → x86-64 and RSX → Vulkan.
