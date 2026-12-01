# src/isa/rdna: AMD RDNA, the PS5 GPU's shader ISA (a stub)

Package `ISA.RDNA`. The shader instruction set of AMD's gfx10 GPUs (RDNA 1
and RDNA 2), the GPU of `src/sys/ps5`, after AMD's *"RDNA 2" Instruction
Set Architecture Reference Guide*, 30 November 2020 [RDNA2ISA]
(docs/refs.md; pinned in `cpmfile.json` as `amd-rdna2-isa`). So far a stub:
**encodings only, no semantics**. It is a guest of `-DXSPE_MACHINE=ps5`,
whose binary loads it but runs no shader yet.

| File | What |
|---|---|
| `package.lisp` | `ISA.RDNA` and its exports |
| `state.lisp` | `defisa rdna` (32-bit little-endian dwords), the state of one wave (`rdna`: the scalar operand space with the SGPRs, VCC, TTMP, M0, NULL and EXEC in it; VGPRs by lane; SCC; wave32/64; MODE, STATUS, TRAPSTS; PC), docs/norm.md's declarations (`defregs`: NULL hard-wired to zero; `defexceptions`; `defcontrol`: branches relative to the next instruction, a 48-bit PC; `defmem`: little-endian), the operand codes (`+src-...+`) |
| `model/gfx1013.lisp`, `model/gfx1030.lisp` | the models (core `defmodel`), one loaded per build (`XSPE_RDNA_MODEL`): what differs between gfx10 GPUs (below) |
| `defrdna.lisp` | the two tables: `defrdnafmt` (an encoding family) and `defrdnaenc` (an instruction: its family and opcode); `rdna-encoding`, `rdna-field`, `define-rdna-classifier` |
| `formats.lisp` | RDNA 2's families from the guide's chapter 13, and the run-time classifier `rdna-format-of` / `rdna-format-dwords` |
| `gen/opcodes.lisp` | (not yet) the opcode table, generated |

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

A source operand of 255 adds a literal dword. VOPD is RDNA 3's (gfx11) and
is not here.

```lisp
(defrdnafmt sop2 32 "10 op:7 sdst:7 ssrc1:8 ssrc0:8" :section "13.1.1")
(defrdnafmt smem 64 "soffset:7 .... offset:21 | 111101 op:8 . glc:1 . dlc:1 . sdata:7 sbase:6" ...)
(rdna-format-of #xBF810000)          ; -> the index of SOPP (s_endpgm's first dword)
(rdna-field smem offset word)        ; SMEM's OFFSET of an instruction's two dwords
```

## Generating the opcode table

The families are hand-written from the guide's field tables (about 25
lines, each citing its section). The opcodes, about 1700 instructions,
are not to be typed: `gen/opcodes.lisp` is meant to hold one line per
instruction,

```lisp
(defrdnaenc s_add_u32 sop2 0)
(defrdnaenc tbuffer_store_format_x mtbuf 4)   ; the opcode whole: OP and OP-HI are filled from it
```

written by a generator from AMD's specification, as `gen/` files are
everywhere in the kit (docs/isa.md, "Generating from a specification").
The PS4's `tools/gcngen` reads AMD's Sea Islands guide for GCN
(`src/isa/gcn`); a gfx10 variant of it reading [RDNA2ISA]'s opcode tables
(Tables 64-105) would fill this one. AMD also publishes RDNA 1 and RDNA 2
as machine-readable XML (the "AMD GPU MR ISA" release on GPUOpen, MIT
licensed, which [ANYPS5] reads), a simpler input. Whichever is chosen,
the generator writes `defrdnaenc` lines; `files.cmake` loads the file
when it exists, and `(rdna-encoding name)` gives each instruction's
string, ready for a `definsn` once there are semantics.

## Models

`-DXSPE_RDNA_MODEL=<model>` (a cache string, as `XSPE_PPC_MODEL`; docs/isa.md,
"Model variants") picks `model/<model>.lisp`. The encoding families are
shared; a model holds what differs: its `:features` (for `feature-case`
and an instruction's `(:feature ...)`) and `:opcodes`, the opcode table
the generator writes for it.

| Model | What | `:opcodes` | Features |
|---|---|---|---|
| `gfx1013` (default) | the PS5's GPU as [ANYPS5] decodes it: RDNA 1 (gfx10.1) opcodes plus RDNA 2's BVH instructions | `:rdna1` | `:bvh :mac-legacy :madmk` |
| `gfx1030` | RDNA 2 (gfx10.3), [RDNA2ISA] | `:rdna2` | `:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy` |

The features follow the guide's "Feature Changes in RDNA2 Devices" and
"Instruction Changes": what RDNA 2 adds, and the RDNA 1 multiply-adds it
removes (`V_MAC_F32`, `V_MADMK_F32`, `V_MADAK_F32`, the legacy ones).
Which of RDNA 2's other additions gfx1013 has is not established; it
lists none of them until a source says so.

## Not done

The opcode table; semantics (the wave's lanes under EXEC, in the core's
lane vocabulary); a step function that consumes the literal, DPP/SDWA
and NSA dwords; an assembler; tests (`tests/isa/rdna`: the classifier on
the guide's encodings, the opcode table against LLVM's `llvm-mc
--triple=amdgcn -mcpu=gfx1030`); a pair to SPIR-V.
