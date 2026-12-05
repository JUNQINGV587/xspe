# src/isa/rdna: AMD RDNA (gfx10), the shader ISA of the PS5's and the Xbox Series' GPUs

Package `ISA.RDNA`. The shader instruction set of AMD's gfx10 GPUs (RDNA 1
and RDNA 2): the GPU of `src/sys/ps5`, and of the Xbox Series X and S
(model `xbsx`; no machine yet). After AMD's *"RDNA 2" Instruction Set
Architecture Reference Guide*, 30 November 2020 [RDNA2ISA], and *"RDNA
1.0" Instruction Set Architecture Reference Guide*, 25 September 2020
[RDNA1ISA] (docs/refs.md; pinned in `cpmfile.json` as `amd-rdna2-isa`,
`amd-rdna1-isa`). So far: **encodings, the RDNA 1 and RDNA 2 opcode
tables and a decoder; no semantics**. It is a guest of
`-DXSPE_MACHINE=ps5`, whose binary loads it but runs no shader yet.

| File | What |
|---|---|
| `package.lisp` | `ISA.RDNA` and its exports |
| `state.lisp` | `defisa rdna` (32-bit little-endian dwords), the state of one wave (`rdna`: the scalar operand space with the SGPRs, VCC, TTMP, M0, NULL and EXEC in it; VGPRs by lane; SCC; wave32/64; MODE, STATUS, TRAPSTS; PC), docs/norm.md's declarations (`defregs`: NULL hard-wired to zero; `defexceptions`; `defcontrol`: branches relative to the next instruction, a 48-bit PC; `defmem`: little-endian), the operand codes (`+src-...+`) |
| `model/gfx1013.lisp`, `model/gfx1030.lisp`, `model/xbsx.lisp` | the models (core `defmodel`), one loaded per build (`XSPE_RDNA_MODEL`): what differs between gfx10 GPUs (below) |
| `defrdna.lisp` | the tables: `defrdnafmt` (an encoding family), `defrdnaenc` (an instruction: its family and opcode), `defrdnavop3` (a family's VOP3 forms), `defrdnatail` (the dwords after a family's own); `rdna-encoding`, `rdna-field`, `define-rdna-classifier` |
| `formats.lisp` | RDNA 2's families from the guide's chapter 13, EXP's one instruction, the VOP3 forms and the tails; the run-time classifier `rdna-format-of` / `rdna-format-dwords` |
| `gen/rdna1.lisp`, `gen/rdna2.lisp` | RDNA 1's opcode table (1106 instructions) and RDNA 2's (1120) (generated: `tools/gcngen --family gfx10`) |
| `add/bvh.lisp` | RDNA 2's two BVH instructions, which gfx1013 adds to RDNA 1's table (`:opcodes-add`) |
| `decode.lisp` | `rdna-decode`, `rdna-insn-dwords`, `rdna-say-op`, made from the tables above |

## The families

| Family | Dwords | Section | Family | Dwords | Section |
|---|---|---|---|---|---|
| SOP2 | 1 | 13.1.1 | VOP3P | 2 | 13.3.6 |
| SOPK | 1 | 13.1.2 | SDWA, SDWAB (after VOP1/2/C) | +1 | 13.3.7-8 |
| SOP1 | 1 | 13.1.3 | DPP16, DPP8 (after VOP1/2/C) | +1 | 13.3.9-10 |
| SOPC | 1 | 13.1.4 | VINTRP | 1 | 13.4.1 |
| SOPP | 1 | 13.1.5 | DS | 2 | 13.5.1 |
| SMEM | 2 | 13.2.1 | MTBUF, MUBUF | 2 | 13.6.1-2 |
| VOP2, VOP1, VOPC | 1 | 13.3.1-3 | MIMG (+NSA dwords) | 2 | 13.7.1 |
| VOP3A, VOP3B | 2 | 13.3.4-5 | FLAT, SCRATCH, GLOBAL | 2 | 13.8 |
| | | | EXP | 2 | 13.9.1 |

VOPD is RDNA 3's (gfx11) and is not here.

```lisp
(defrdnafmt sop2 32 "10 op:7 sdst:7 ssrc1:8 ssrc0:8" :section "13.1.1")
(defrdnavop3 vop2 #x100 :section "12.7.1")              ; v_add_f32's VOP3 form is opcode 103h
(defrdnatail vop2 :literal (src0) :ext src0 :literal-ops (v_fmamk_f32 ...))
(rdna-format-of #xBF810000)          ; -> the index of SOPP (s_endpgm's first dword)
(rdna-decode #xBF810000 0)           ; -> s_endpgm's index in (rdna-encodings)
(rdna-insn-dwords #x8000FF01 0)      ; -> 2: s_add_u32 with a literal
```

## The decoder

`rdna-decode` takes an instruction's first two dwords: the classifier
gives the family, the family's OP (with OP-HI above it, MTBUF's and
MIMG's) gives the instruction. VOP3A and VOP3B are one encoding and one
opcode space; the VOP3 forms of VOPC, VOP2, VOP1 and VINTRP are in it at
the offsets of `defrdnavop3`, and decode to the instruction itself
(`rdna-format-of` says which form it is). `rdna-insn-dwords` adds the
dwords after the family's own, as `defrdnatail` declares them: one
literal when a source field is 255 or the instruction always takes one
(S_SETREG_IMM32_B32, V_FMAMK/FMAAK), one DPP16/DPP8/SDWA dword when VOP1,
VOP2 or VOPC's SRC0 says so, MIMG's NSA dwords.

## Generating the opcode table

The families are hand-written from the guide's field tables (the two
guides' are the same). The opcodes are not typed: `tools/gcngen --family
gfx10 --model rdna1|rdna2` (`tools/gcngen/gfx10.c`, C99, run only with
`-DXSPE_REGEN=ON`) reads `pdftotext -layout` of the guide: chapter 13's
opcode tables (two columns of "NUMBER NAME"; GLOBAL and SCRATCH have
their own) and chapter 12.11's three VINTRP opcodes (chapter 13 has no
table for them). It writes `gen/rdna1.lisp` or `gen/rdna2.lisp`, one
`defrdnaenc` for each instruction. A model's `:opcodes` names its table,
and `:opcodes-add` what it adds from `add/`; `files.cmake` loads them.
The two tables differ as RDNA 2's guide says ("Instruction Changes"):
RDNA 1 has V_MAC_F32, V_MAD_F32, V_MADMK_F32, V_MADAK_F32 and the legacy
multiply-adds; RDNA 2 has the dot products, the BVH instructions, the
clamped-subtract atomics, Add-TID, IMAGE_MSAA_LOAD, S_GL1_INV and
S_WAITCNT_DEPCTR.

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build
--target rdna-regen`; the test `rdna_regen` (REGEN mode) requires an
identical file.

## Errata

| # | Where | The guide says | Meant | Found by |
|---|---|---|---|---|
| R-1 | 12.8.1, 12.9.1 (both guides) | "The VOP3 opcode is: VOP2 opcode + 0x180" (VOP1), "+ 0x000" (VOPC) | the VOP1 (VOPC) opcode | the sense; LLVM's v_mov_b32_e64 is 181h |
| R-2 | 12.11.1 (both guides) | VINTRP's VOP3 opcode is "VOP2 opcode + 0x270" | + 200h: v_interp_p1_f32_e64 is 200h, v_interp_mov_f32_e64 202h | llvm-mc [LLVMMC-AMDGPU]; 270h-272h are no instruction's in Table 83 |
| R-3 | Table 94 (DS; RDNA 1's Table 91) | GDS [16], OP [24:17] | GDS [17], OP [25:18], as GCN's DS | `rdna_llvm`: every DS opcode disassembled as another; `ds_add_u32 v1, v2 gds` is D8020000h |

## Tests

| Test | What |
|---|---|
| `rdna_decode`, `rdna_decode_gfx1013` | for the gfx1030 and the gfx1013 model: every instruction of the table, encoded from its string, decodes to itself with its length; every VOP3 form decodes to its instruction; 20 instructions from llvm-mc (literals, DPP16, DPP8, SDWA, a VOP3 literal, NSA, BVH, EXP; the same bytes for both gfx) give llvm-mc's name and length |
| `lower_rdna` | the decoder lowered to C (ctil `--emit`): a stream of llvm-mc's instructions walked by `rdna-insn-dwords` |
| `rdna_regen` | REGEN mode: `gen/rdna1.lisp` and `gen/rdna2.lisp` against a fresh gcngen run |
| `rdna_llvm_gfx1030`, `rdna_llvm_gfx1013` | REGEN mode and an `llvm-mc`: every instruction of the model, as words, through `llvm-mc --disassemble -mcpu=<gfx>`, which must give its name (all 1121 and 1109 do). It checks OP and the families' fixed bits, not the other fields of the hand-written families (DS's were wrong: R-3) |

The tests load the `gfx1030` and `gfx1013` models whatever `XSPE_RDNA_MODEL` is.

## Models

`-DXSPE_RDNA_MODEL=<model>` (a cache string, as `XSPE_PPC_MODEL`; docs/isa.md,
"Model variants") picks `model/<model>.lisp`. The encoding families are
shared; a model holds what differs: its `:features` (for `feature-case`
and an instruction's `(:feature ...)`) and `:opcodes`, the opcode table
it loads.

| Model | What | `:opcodes` | Features |
|---|---|---|---|
| `gfx1013` (default) | the PS5's GPU as [ANYPS5] decodes it: RDNA 1 (gfx10.1) opcodes plus RDNA 2's BVH instructions (as LLVM's gfx1013) | `:rdna1`, add `:bvh` | `:bvh :mac-legacy :madmk` |
| `gfx1030` | RDNA 2 (gfx10.3), [RDNA2ISA] | `:rdna2` | `:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy` |
| `xbsx` | the Xbox Series X and S: RDNA 2 [XBSXHC] *(unverified)*, taken as gfx1030 (the maintainer chose, 2026-12-05) | `:rdna2` | as gfx1030 |

The features follow the guide's "Feature Changes in RDNA2 Devices" and
"Instruction Changes": what RDNA 2 adds, and the RDNA 1 multiply-adds it
removes (`V_MAC_F32`, `V_MADMK_F32`, `V_MADAK_F32`, the legacy ones).
Which of RDNA 2's other additions gfx1013 has is not established; it
lists none of them until a source says so.

## Not done

* Semantics: the wave's lanes under EXEC, in the core's lane vocabulary,
  read from chapter 12's pseudo-code as `tools/gcngen/sem.c` reads GCN's.
  This is the work that is left for the GPU hosts: from the semantics,
  ctil and the matcher derive the SPIR-V (and a later Metal) code. A pair
  declares only what is its own; it is not a hand-written translator.
* A step function that consumes the literal, DPP/SDWA and NSA dwords; an
  assembler.
* A machine for the Xbox Series.
