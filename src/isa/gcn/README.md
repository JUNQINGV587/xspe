# src/isa/gcn: AMD GCN (gfx7)

Package `ISA.GCN`. The shader ISA of the PS4's GPU (Liverpool: Graphics
Core Next, Sea Islands / gfx7), a guest of the PS4 (`XSPE_GUESTS x86 gcn`).
Its formats and opcodes are not written by hand: `tools/gcngen` (C99, run
only with `-DXSPE_REGEN=ON`) reads chapter 13, "Microcode Formats", of AMD's
*Sea Islands Series Instruction Set Architecture* Reference Guide,
Revision 1.3, December 2013 [AMDCI] (pinned in `cpmfile.json` as
`amd-gcn-ci-isa`, SHA-512) and writes `gen/`, which is committed.

| File | What |
|---|---|
| `defgcn.lisp` | `defgcnformat`, `defgcnop`, their registry, `gcn-field` |
| `gen/enc.lisp` | 18 formats (SOP2 SOPK SOP1 SOPC SOPP SMRD VOP2 VOP1 VOPC VOP3a VOP3b VINTRP DS MUBUF MTBUF MIMG EXP FLAT): fields and ENCODING; 790 opcodes with the guide's description (generated) |
| `gen/unread.lisp` | `*gcn-unread*`: what is not read, with why (generated) |
| `decode.lisp` | `gcn-decode`, `gcn-insn-size`, `gcn-say-op`: formats by their ENCODING, the widest first |

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build
--target gcn-regen`; the test `gcn_regen` (REGEN mode) requires identical
files. gcngen checks every format: fields that overlap, bits no field has
(printed as reserved in `enc.lisp`), an ENCODING without its value.

## Errata

Mended in `tools/gcngen/gcngen.c` (`k_errata`, `k_missing`), each found by
the checks above.

| # | Format | The table says | Meant | Found by |
|---|---|---|---|---|
| G-1 | SMRD | OP [26:21] | [26:22] (5 bits) | overlaps SDST [21:15] |
| G-2 | VOP3a, VOP3b | SRC0 [39:32] | [40:32] (its enum(9)) | overlaps SRC1 |
| G-3 | MUBUF | OP [15:8] | [24:18] | overlaps OFFSET and the flags |
| G-4 | VOP3a, VOP3b | SRC1 [48:40], SRC2 [57:49], OMOD [59:58], NEG [63:60] | [49:41], [58:50], [60:59], [63:61] | overlaps (one bit low) |
| G-5 | DS | no DATA1 row | DATA1 [55:48] | bits 48-55 no field's |
| G-6 | VOP2, MTBUF | no ENCODING row / no 'Must be' | bit 31 = 0; [31:26] = 111010 | no ENCODING |

## Not done yet, and the seams

* Semantics: the descriptions (`"D.u = S0.u + S1.u. SCC = carry out."`)
  are in `enc.lisp`; transliterating them into core-vocabulary bodies
  (lanes of 64, EXEC, VCC, SCC, M0) is the next step, as sdmgen does the
  SDM's Operation sections.
* gfx10 (RDNA, the PS5): `gcngen --family` selects the generation
  (`k_families`); an RDNA guide is another family with its own chapter and
  errata, writing `src/isa/rdna/gen` with the same forms (`defgcnformat`,
  `defgcnop`), so an RDNA ISA reuses `defgcn.lisp`'s registry and decoder.
* The Liverpool command processor (PM4) is its own ISA (to come:
  `src/isa/pm4`), writing the abstract graphics state (docs/gfx.md).
