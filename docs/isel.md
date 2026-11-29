# Guest to host translation

lisp-ps3 is an AOT emulator. Guest code is translated once into host code
and cached. Nobody writes the translation rules by hand. Both sides are
described in the same Lisp vocabulary, and ctil derives the selection.

| Guest | Host | Host description |
|---|---|---|
| PPU (PowerPC 64, VMX) | x86-64 | `src/target/x86`, scraped from the Intel SDM, Vol. 2 |
| SPU | SPIR-V (compute) | `src/target/spirv`, from the SPIR-V grammar plus semantics |
| RSX (`src/rsx`: methods as effects on the same state) | Vulkan | `src/target/vk`: commands are instructions, their arguments the operands; semantics are effects on the abstract graphics state (`src/core/gfx.lisp`) |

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
   Each host form's price comes from the build's cost model
   ([cost.md](cost.md)): `x86-form-cost`, `spv-op-cost`, summed as
   `cost-units`.
4. A guest operation that no tiling covers falls back to a call to its
   lowered semantics function. That is always correct, only slower.

For the match to work, guest and host must spell one meaning the same way.
That is why `src/core` is small and why its forms are canonical.

## Status

`src/isel` (package `LPS3.ISEL`) has two stages.

* `match.lisp` finds a single SPIR-V operation with the same meaning as an
  SPU instruction.
* `tile.lisp` covers an SPU lane map with several SPIR-V operations,
  cheapest first. A tile is one SPIR-V operation instance on uvec4 or bvec4.
  A pattern variable binds any subtree, which is covered in turn, and the
  memoised cover with the lowest cost wins.

Neither contains hand-written translations. Immediates become splatted
constant operands, but only where a lane value modulo 2^32 is exact (a
modular context, an unsigned field, or `(sext 32 (wrap 32 imm))`). Operand
order and signedness come out of the unification. A test is read as an
explicit boolean lane for `OpSelect`. Vocabulary identities that change a
form's shape are `defrewrite` rules, such as `carry-out` as a wrapped sum
compared with an operand.

Every covering is **verified**. `tests/isel/tile.lisp` runs the SPU
instruction and the SPIR-V plan (through the SPIR-V semantics) on
pseudo-random registers and immediates, half of them with equal operands,
in ECL and ctil. Today 24 of the 62 32-bit SPU lane maps are covered and
verified:

| SPU | SPIR-V |
|---|---|
| a, ai, sf, sfi | OpIAdd, OpISub (immediate splatted, operands swapped for sf) |
| and, or, xor, andi, ori, xori, iohl | OpBitwise* |
| andc, orc, nand, nor, eqv | OpNot + OpBitwise* |
| ceq, ceqi, cgt, cgti, clgt, clgti | OpIEqual / OpSGreaterThan / OpUGreaterThan + OpSelect |
| bg | OpUGreaterThanEqual + OpSelect |
| cg | OpIAdd + OpULessThan + OpSelect (carry-out rewrite) |

Next:

* (done) covers are priced by the build-time GPU cost model (`docs/cost.md`,
  gt1030 by default), in cost units;
* more rewrites (multiplies of 16-bit halves, rotates, shifts whose counts
  reach the width, clz through FindUMsb), and 8- and 16-bit lanes;
* emitters generated from the plans (C that writes SPIR-V at run time);
* the same for PPU → x86-64 and RSX → Vulkan.
