<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/isa/r700: AMD R700 (TeraScale)

Package `ISA.R700`. The shader ISA of AMD's R700 family, which the Wii U's GPU (Latte) is derived from: a
control-flow program (CF) whose instructions start clauses of ALU instructions (VLIW5: up to five scalar
operations a group, X Y Z W and Trans), of vertex and texture fetches and of memory reads, and export
the results [R700ISA]. A guest of the machine that will use it (`src/sys/wiiu`); its tests load it in
every build (docs/isa.md).

Its formats and opcodes are not written by hand: `tools/r7gen` (C99, run only with `-DXSPE_REGEN=ON`)
reads chapter 10, "Microcode Formats", of AMD's *R700-Family Instruction Set Architecture*, Revision 1.0a
[R700ISA] (pinned in `cpmfile.json` as `amd-r700-isa`, SHA-512; AMD's own TechDocs link answers with no
file, X.Org keeps the guide), and writes `gen/enc.lisp`, which is committed: the 28 doublewords of the
CF, ALU, vertex-fetch, texture-fetch, memory-read and data-share formats with their fields, and every
value the guide enumerates for a field, with its description.

| File | What |
|---|---|
| `defr700.lisp` | `defr7format`, `defr7enum`, their registry, `r700-field`, `r700-opcodes` (the values of the instruction fields) |
| `gen/enc.lisp` | 28 formats, 201 fields, 460 values: 227 opcodes (CF 26, ALU clause 7, alloc and export 10, ALU OP2 115, OP3 22, vertex fetch 3, texture fetch 29, memory 15) and the other fields' values (generated) |
| `decode.lisp` | `r700-cf-kind`, `r700-cf-op`, `r700-alu-op3-p`, `r700-alu-op`, `r700-fetch-op`, `r700-say-op` |

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build --target r700-regen`; the test
`r700_regen` (REGEN mode) requires an identical file. r7gen checks every format: fields that overlap or
pass bit 31 stop it, and the bits no field has are printed as reserved in `enc.lisp`.

## Checked against Mesa

`r700_mesa` (REGEN mode) looks up every ALU, CF and fetch operation that Mesa's r600 driver gives an R700
opcode [MESAR600] by its value in the generated table. Of its 222, 218 are values the guide has; the
report, held by `tests/golden/r700_mesa.out`, lists where the two name one value differently (Mesa's
VFETCH is the guide's VTX_INST_FETCH, its RET CF_INST_RETURN, its CF_NATIVE pseudo-operation the value of
CF_INST_NOP, ...) and the four CF_INST values Mesa has that the guide prints as reserved: 25, 27, 28 and
29 (END_PROGRAM, TEX_ACK, VTX_ACK, VTX_TC_ACK).

## Errata

Mended in `tools/r7gen/r7gen.c`, each found by reading the table against the rest of the guide.

| # | Where | The table says | Meant |
|---|---|---|---|
| R-1 | ALU_WORD1_OP3, ALU_INST 29 | OP3_INST_CMNDGT_INT | OP3_INST_CNDGT_INT, as chapter 4's table (4.4) names it |

The OP2 ALU_INST field is printed again on two later pages as [17:8], enum(10); its first row's [17:7],
enum(11) is kept (`enc.lisp` says so), as the field's description says its top three bits must be zero.

## Not done yet, and the seams

* Semantics: none yet. Chapter 9 describes each instruction in prose with a line of operation; the
  generated table is the base a reader of those descriptions (as `tools/gcngen/sem.c` is for GCN) or a
  hand-written description will attach to.
* The state (GPRs, the clause temporaries, the predicate and active masks, the stack, the loop index
  aL, the constant caches) and an executor of a CF program and its clauses.
* The command processor that feeds it (PM4 type-3 packets and the R6xx/R7xx register spaces): a model
  of `src/isa/pm4`, to come.
