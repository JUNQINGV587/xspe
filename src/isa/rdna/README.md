# src/isa/rdna: AMD RDNA (gfx10), the shader ISA of the PS5's and the Xbox Series' GPUs

Package `ISA.RDNA`. The shader instruction set of AMD's gfx10 GPUs (RDNA 1
and RDNA 2): the GPU of `src/sys/ps5`, and of the Xbox Series X and S
(model `xbsx`; no machine yet). After AMD's *"RDNA 2" Instruction Set
Architecture Reference Guide*, 30 November 2020 [RDNA2ISA], and *"RDNA
1.0" Instruction Set Architecture Reference Guide*, 25 September 2020
[RDNA1ISA], and its *Machine-Readable GPU ISA Specification* [AMDMRISA]
(docs/refs.md; pinned in `cpmfile.json` as `amd-rdna2-isa`,
`amd-rdna1-isa`, `amd-mr-isa`). So far: **encodings, the RDNA 1 and RDNA 2 opcode
tables, a decoder, and RDNA 1's and RDNA 2's ALU semantics read from the guides'
pseudo-code**. It is a guest of `-DXSPE_MACHINE=ps5`, whose binary loads
it but runs no shader yet, and the ROCm host's ISA (`src/isel/rdna.lisp`:
its VALU opcodes are the tiles a guest's shader is covered with).

| File | What |
|---|---|
| `package.lisp` | `ISA.RDNA` and its exports |
| `state.lisp` | `defisa rdna` (32-bit little-endian dwords), the state of one wave (`rdna`: the scalar operand space with the SGPRs, VCC, TTMP, M0, NULL and EXEC in it; VGPRs by lane; SCC; wave32/64; MODE, STATUS, TRAPSTS; PC), docs/norm.md's declarations (`defregs`: NULL hard-wired to zero; `defexceptions`; `defcontrol`: branches relative to the next instruction, a 48-bit PC; `defmem`: little-endian), the operand codes (`+src-...+`) |
| `model/gfx1013.lisp`, `model/gfx1030.lisp`, `model/xbsx.lisp` | the models (core `defmodel`), one loaded per build (`XSPE_RDNA_MODEL`): what differs between gfx10 GPUs (below) |
| `tile.lisp` | `rt-tile-offset`: where an element of a surface of the render-target tile mode (#x1B, every PS5 scan-out buffer's) lies: 64 KiB blocks in rows, the XOR swizzle inside a block for 1 to 16 bytes an element [KYTYPS5] |
| `defrdna.lisp` | the tables: `defrdnafmt` (an encoding family), `defrdnaenc` (an instruction: its family and opcode), `defrdnavop3` (a family's VOP3 forms), `defrdnatail` (the dwords after a family's own); `rdna-encoding`, `rdna-field`, `define-rdna-classifier` |
| `gen/fmt-rdna1.lisp`, `gen/fmt-rdna2.lisp` | each table's 25 encoding families and the VOP3 offsets of VOPC, VOP2, VOP1 and VINTRP (generated: `tools/gcngen --family gfx10 --xml`) |
| `formats.lisp` | what the hand adds to the families: EXP's one instruction and the tails; the run-time classifier `rdna-format-of` / `rdna-format-dwords` |
| `gen/rdna1.lisp`, `gen/rdna2.lisp` | RDNA 1's opcode table (1148 instructions) and RDNA 2's (1152) (generated: `tools/gcngen --family gfx10 --xml`) |
| `add/bvh.lisp` | RDNA 2's two BVH instructions, which gfx1013 adds to RDNA 1's table (`:opcodes-add`) |
| `add/atc.lisp` | S_ATC_PROBE and S_ATC_PROBE_BUFFER, which the specification leaves out of RDNA 2 and gfx1030 and xbsx add |
| `decode.lisp` | `rdna-decode`, `rdna-insn-dwords`, `rdna-say-op`, made from the tables above |
| `encode.lisp` | `rdna-encode`, `rdna-encode-vop3`: an instruction of the opcode table and its fields -> its dwords, from the same tables read the other way; `rdna-vgpr-operand`, `rdna-inline-operand` |
| `cost.lisp`, `cost/amd/rdna2/navi22.lisp` | `defrdnacost`, `*rdna-cost*`, `rdna-op-cost-units`: a chip's prices by opcode, for the ROCm host's tiles; the RX 6700 XT's model `navi22-rdna` (generated: `tools/costgen --rdna`, each opcode at the price of its ucas class, the class read off its semantics; docs/cost.md) |
| `rop.lisp` | the ROCm host's two combinations (`*rocm-combinations*`: Vulkan + SPIR-V + RDNA, RDNA alone) and `rocm-rop-plan`: who runs the pixel output in each, and why |
| `elf.lisp` | `rdna-co-write` (in the subset ctil lowers: a kit writes it at run time) and `rdna-code-object` (the same, evaluated, behind checks that name what they refuse): a kernel's dwords as the shared object ROCm's HSA runtime loads (the ELF header for the agent's processor, the kernel descriptor, the metadata note, both symbol tables), with no assembler or linker |
| `host.lisp` | where RDNA is the GPU host's: the HSA runtime's calls a kit dispatches with (`host-hsa-open`, `-load`, `-alloc`, `-dispatch` ...; the hsa resolute, `tools/ctil/resolute/hsa`) |
| `sem.lisp` | `defrdnasem` (one lane's semantics in the core vocabulary), the lane forms (`rdna-s`, `rdna-d`, `rdna-vcc` ...), the hand-written remainder, `rdna-int-valu` (the integer VALU view the ROCm host's tiles take) |
| `gen/sem-rdna1.lisp`, `gen/unread-rdna1.lisp`, `gen/sem-rdna2.lisp`, `gen/unread-rdna2.lisp` | RDNA 1's ALU opcodes' semantics read from chapter 12's pseudo-code of its guide (183, 412 not read with why) and RDNA 2's (180, 413) (generated: `tools/gcngen --family gfx10 --sem`); the scalar unit's 64-bit opcodes as 64-bit values |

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

Each family is one `defrdnafmt` in `gen/fmt-<table>.lisp`, written from
the specification's `<Encoding>`: its fields by bit offset and width
under the guide's names in lower case (`-` for `_`; `clmp`, `opsel`,
`unrm` and `target` as chapter 13 abbreviates them), a bit no field
holds `.`, and the bits its identifier fixes as 0 and 1: the ENCODING
field, and SEG, which tells FLAT (0), SCRATCH (1) and GLOBAL (2) apart.
Where an opcode is split, OP is its low bits and OP-HI its high bits
(MTBUF: bit 53 above bits 18-16; MIMG: bit 0 above bits 24-18). VOP3A
and VOP3B are one encoding and one opcode space, VOP3B the layout of
the instructions that write an SGPR too (V_ADD_CO_U32, V_DIV_SCALE).
DPP16, DPP8, SDWA and SDWAB are the second dword of a VOP1, VOP2 or VOPC
whose SRC0 is 250, 233 or 234, 249 (`:ext`, numbered over that dword).
The two tables' families are the same 25.

```lisp
(defrdnafmt sop2 32 "10 op:7 sdst:7 ssrc1:8 ssrc0:8" :section "13.1.1")
(defrdnavop3 vop2 #x100)                                ; v_add_f32's VOP3 form is opcode 103h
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

## Generating the families and the opcode table

Neither is typed. `tools/gcngen --family gfx10 --xml ISA.XML --model
rdna1|rdna2` (`tools/gcngen/xml10.c`, C99, run only with
`-DXSPE_REGEN=ON`) reads `amdgpu_isa_rdna1.xml` or `amdgpu_isa_rdna2.xml`
of [AMDMRISA] and writes `gen/fmt-<model>.lisp` (the families, and for
each one-dword vector family the offset of its VOP3 forms: the
difference between an instruction's opcode in its own encoding and in
`ENC_VOP3`, which must be one number for the whole family) and
`gen/<model>.lisp`, one `defrdnaenc` for each instruction in its own
family. It stops with the value named on an encoding a family needs and
the XML lacks, a field it has no name for, an instruction listed twice,
or a VOP3 offset that differs inside a family. A model's `:opcodes`
names its table, and `:opcodes-add` what it adds from `add/`;
`files.cmake` loads them.

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build
--target rdna-regen`; the test `rdna_regen` (REGEN mode) requires
identical files.

## The specification against the guides

Compared by script, family by family and opcode by opcode (the
specification's release 2026-02-20 against [RDNA1ISA] and [RDNA2ISA]):

* The 25 families are the guide's chapter 13 field for field, but for
  MIMG's `da` (bit 14), which Table 99 leaves out, and for the three
  errata below (R-1 to R-3), where the specification has what LLVM has.
* Every instruction of the guides' opcode tables has the same family and
  opcode in the specification, except S_ATC_PROBE and
  S_ATC_PROBE_BUFFER (SMEM 38 and 39): [RDNA2ISA]'s Table 69 has them,
  RDNA 1's XML has them, RDNA 2's XML does not, and LLVM's gfx1030
  disassembles both. They stay, in `add/atc.lisp`.
* The specification lists instructions the guides' tables do not: 34 in
  RDNA 2 (IMAGE_LOAD/STORE's `_PCK`, `_BY2`, `_BY4` forms with their MIP
  ones, IMAGE_GATHER4H/8H_PCK, the 16 IMAGE_SAMPLE_CD and
  IMAGE_SAMPLE_C_CD forms), and in RDNA 1 those and 8 more:
  IMAGE_MSAA_LOAD, S_GL1_INV, S_WAITCNT_DEPCTR, S_WAIT_IDLE,
  S_GET_WAVEID_IN_WORKGROUP and the three S_SCRATCH_LOAD_DWORD.
  [RDNA2ISA]'s "Instruction Changes" gives IMAGE_MSAA_LOAD, S_GL1_INV
  and S_WAITCNT_DEPCTR as new in RDNA 2; the specification has them in
  RDNA 1 as well, and gfx1013's table follows it. LLVM 23.1.6
  disassembles all of these for gfx1030 and for gfx1013 but the 18 `_PCK`,
  `_BY2` and `_BY4` image forms (`rdna_llvm_gfx1030`, `rdna_llvm_gfx1013`).
* What still differs between the two tables as the guide says: RDNA 1
  has V_MAC_F32, V_MAD_F32, V_MADMK_F32, V_MADAK_F32 and the legacy
  multiply-adds; RDNA 2 has the dot products, the BVH instructions, the
  clamped-subtract atomics and Add-TID.

## The semantics

`tools/gcngen --family gfx10 --text ISA.TXT --model rdna2 --sem` (`gfx10.c`'s reader,
`sem.c`'s expressions, as GCN's) reads chapter 12, "Instructions", of
[RDNA2ISA] (30 November 2020): the ALU sections 12.1-12.4 (SOP2, SOPK,
SOP1, SOPC), 12.7-12.9 (VOP2, VOP1, VOPC) and 12.12 (VOP3A and VOP3B).
An opcode's pseudo-code is its lines that start with a statement (`D.`,
`D[`, `SCC`, `VCC`, `if` ...) and the lines indented under them; the
types carry their widths (`.u32 .i32 .b32 .f32`, `.u24 .i24` the low 24
bits), a compare writes `D[threadId]`, `{S0,S1}` is the 64-bit value. A
body is one result and the SCC or VCC sentences after it; an opcode with
anything else (a loop, an `if` on floats, a 16-bit or 64-bit operand, a
function of the guide's) is listed in `gen/unread-rdna2.lisp` with why.

```lisp
(defrdnasem v_add_nc_u32 32 (rdna-d (wrap 32 (+ (rdna-s 0) (rdna-s 1)))))
(defrdnasem v_cmp_lt_i32 32 (rdna-d (b2i (< (sext 32 (rdna-s 0)) (sext 32 (rdna-s 1))))))
```

The test `rdna_sem_gpu` (`tests/isa/rdna/semgpu.lisp`) runs every 32-bit
integer VALU opcode the semantics hold (58) on the device through ROCm
(`tests/isel/rocmgpu.cmake`, `-DXSPE_ROCM_DIR`) and compares each result
with the body, bit for bit, on 1024 invocations of edge, small and random
operands. It found R-4 and the end of G-14 below.

## The ROCm host's modes

ROCm runs compute; a GPU's ROP hardware (blend, depth and stencil, the
render target's writes) is not reachable through it, as it is not through
CUDA. The ROCm host therefore comes in the two combinations CUDA's does
(the maintainer's choice, #569):

| `XSPE_GPU` | `XSPE_GPU_ISAS` | Shaders | ROPs | Present |
|---|---|---|---|---|
| `vk-rocm` | `spirv vk rdna` | SPIR-V + RDNA | hardware (Vulkan) | Vulkan |
| `rocm` | `rdna` | RDNA | emulated, in compute | ROCm |

Configure prints which one the build is and why (`XSPE_GPU=vk-rocm: the
pixel output on Vulkan's hardware ROPs, as the build has Vulkan; ...`),
the same sentence `rocm-rop-plan` gives for the build's GPU ISAs; the
switches `gpu-rocm` and `gpu-rocm-rop` say it to the Lisp. As the ROCm
host's ISA the model is `gfx1030` by default (the host GPU's, not the
PS5's), and the kit loads the host layer and the generated translator
(`src/isel/rdna.lisp`, `gpuxl.lisp`, `rdnaxl.lisp`). A machine whose guest
is RDNA (the PS5) is refused with either mode: a build holds one RDNA
model.

A kit of either mode is compiled with the hsa resolute
(`tools/ctil/resolute/hsa`, against the headers of `-DXSPE_ROCM_DIR`, which
configure asks for): ROCm's HSA runtime opened with `dlopen` when the kit
first calls `host-hsa-open` (`KIT_HSA_RUNTIME` names another than
`libhsa-runtime64.so.1`), code objects loaded, buffers in system memory or
the GPU's, a kernel dispatched and waited for, its time on the GPU
(`host.lisp`). `rdna_kit_gpu` lowers the whole path (the translator, the
code object writer, the dispatch) with that resolute and runs it on the
device. What the modes do not do yet: no machine instantiates the
translator or dispatches a guest's shader, and the emulated ROPs have no
kernels. Their semantics exist once, in
`src/isa/cuda/rop.lisp` (`cuda-rop-depth-test` ...: core's canonical
enumerants, nothing of CUDA's); where both hosts take them from is open
(core, which every build loads; or a file the two ISAs share).

## The code object

`(rdna-code-object dwords :processor "gfx1031" :vgprs 6 :sgprs 13)`
(`elf.lisp`), or in a kit `(rdna-co-write co dwords n mach args vgprs sgprs
max-workgroup)` (the same writer, lowered: the bytes in a fixed buffer, the
processor's `EF_AMDGPU_MACH` from `rdna-elf-mach-of`, a value it cannot write
refused with a reason), gives the bytes of the file `hsa_code_object_reader_create_from_memory`
takes: an `ET_DYN` for `amdgcn-amd-amdhsa` as LLVM's AMDGPU documentation
describes it [LLVMAMDGPU] ("Code Object V3 and above": the ELF header's
OS ABI, ABI version and `EF_AMDGPU_MACH`; the `NT_AMDGPU_METADATA` note,
a MessagePack map; the 64-byte kernel descriptor, `NAME.kd`). The device
(ROCr 7.2.4, an RX 6700 XT) settled what the documentation leaves open:
the loader looks a kernel up in the static symbol table, so `.symtab`
and `.strtab` are written beside `.dynsym` (a file with the dynamic
table alone loads and then has no symbol of that name). The kernel shape
is the harness's one: wave32, global-buffer pointers as arguments behind
`s[0:1]`, the workgroup's X in `s2`. RDNA 1 processors are refused until
a device loads one (LLVM sets the XNACK flag with their machine).

## Errata

| # | Where | The guide says | Meant | Found by |
|---|---|---|---|---|
| R-1 | 12.8.1, 12.9.1 (both guides) | "The VOP3 opcode is: VOP2 opcode + 0x180" (VOP1), "+ 0x000" (VOPC) | the VOP1 (VOPC) opcode | the sense; LLVM's v_mov_b32_e64 is 181h; [AMDMRISA]: each VOP1 instruction's ENC_VOP3 opcode is its own + 180h |
| R-2 | 12.11.1 (both guides) | VINTRP's VOP3 opcode is "VOP2 opcode + 0x270" | + 200h: v_interp_p1_f32_e64 is 200h, v_interp_mov_f32_e64 202h | llvm-mc [LLVMMC-AMDGPU]; 270h-272h are no instruction's in Table 83; [AMDMRISA] gives 200h-202h |
| R-3 | Table 94 (DS; RDNA 1's Table 91) | GDS [16], OP [24:17] | GDS [17], OP [25:18], as GCN's DS | `rdna_llvm`: every DS opcode disassembled as another; `ds_add_u32 v1, v2 gds` is D8020000h; [AMDMRISA]'s ENC_DS has GDS at 17 and OP at 18 |
| R-4 | 12.12, V_ALIGNBYTE_B32 | `D.u = ({S0,S1} >> (8*S2.u[4:0])) & 0xffffffff` | `8*S2.u[1:0]`: the byte position is S2's low two bits | `rdna_sem_gpu` (S2 6 shifts by 16 bits on the device); `tools/gcngen/sem.c`'s `k_sem_errata_rdna` |
| G-14 | 12.12, V_BFE_I32 | the field not sign-extended (as GCN's guide) | sign-extended; a field past bit 31 (offset + width > 32) is bits 31..offset, sign-extended from bit 31 | LLVM's BFE_I32; the device (`rdna_sem_gpu`: S0 80000001h, offset 24, width 22 gives FFFFFF80h); hand-written in `sem.lisp` |

## Tests

| Test | What |
|---|---|
| `rdna_decode`, `rdna_decode_gfx1013` | for the gfx1030 and the gfx1013 model: every instruction of the table, encoded from its string, decodes to itself with its length; every VOP3 form decodes to its instruction; 20 instructions from llvm-mc (literals, DPP16, DPP8, SDWA, a VOP3 literal, NSA, BVH, EXP; the same bytes for both gfx) give llvm-mc's name and length |
| `lower_rdna` | the decoder lowered to C (ctil `--emit`): a stream of llvm-mc's instructions walked by `rdna-insn-dwords` |
| `rdna_regen` | REGEN mode: the six generated files of `gen/` against a fresh gcngen run (the families and opcodes of both tables from the XML, RDNA 2's semantics from the guide) |
| `rdna_llvm_gfx1030`, `rdna_llvm_gfx1013` | REGEN mode and an `llvm-mc`: every instruction of the model, as words, through `llvm-mc --disassemble -mcpu=<gfx>`, which must give its name: 1137 of 1155 and 1133 of 1151 do with LLVM 23.1.6, the other 18 are the packed and subsampled image forms (`image_load_pck2`, `image_store_by4` ...), which the specification lists and LLVM has no instruction for (the test names them and fails on any other). It checks OP and the families' fixed bits, not their other fields |
| `rdna_rop` | the two combinations' roles and plan, in any order and case of the ISAs; a set that is neither refused with its ISAs and the ones there are |
| `rdna_cost` | the cost model: it is `*rdna-cost*` and leaves `*cost-gpu*` alone; each of the 58 integer VALU opcodes with its class and units, a float opcode with none |
| `rdna_encode`, `rdna_encode_refuse` | the encoder's instructions (every integer VALU opcode's VOP3 form, one-dword forms, constants, a literal, the kernels' loads, stores and waits), and a value its field cannot hold refused with both named |
| `rdna_encode_llvm` | the encoder's bytes through llvm-mc's disassembler for gfx1030: each must read back as its text (all 75 do, with LLVM 22 and 23; a field the instruction does not read is not compared, the two versions fill it differently) |
| `rdna_elf`, `rdna_elf_refuse` | the code object writer: a file's header, segments, sections, symbols, descriptor and note read back out of its bytes, the VGPR granules of 1 to 256 VGPRs (as LLVM's assembler writes them); a processor with no machine flag refused with its name |
| `rdna_elf_llvm` | with an `llvm-readelf` beside the compiler (else SKIP): its reading of the same file, which must name gfx1030, both symbols in both tables and the metadata's values, and warn of nothing |
| `lower_rdna_elf` | the writer lowered to C (`elflow.lisp`): five kernels' files (two names, five processors, 1 to 15 arguments, 2 to 16384 dwords), each its size and hash, and seven values it refuses with their reason; evaluated, the same file prints the same |
| `rdna_hsa` | with `-DXSPE_ROCM_DIR` (else SKIP, naming the option): a kernel of the encoder's dwords in a code object of ours (`hsasmoke.lisp`), run through ROCm's HSA runtime against its formula (`tests/isel/hsarun.c`, on the hsa resolute) |
| `rdna_sem_gpu` | with `-DXSPE_ROCM_DIR`: the 32-bit integer VALU semantics against the device (above) |

The tests load the `gfx1030` and `gfx1013` models whatever `XSPE_RDNA_MODEL` is.

## Models

`-DXSPE_RDNA_MODEL=<model>` (a cache string, as `XSPE_PPC_MODEL`; docs/isa.md,
"Model variants") picks `model/<model>.lisp`: `gfx1013` by default where
RDNA is a guest, `gfx1030` where it is the ROCm host's ISA alone. The encoding families are
shared; a model holds what differs: its `:features` (for `feature-case`
and an instruction's `(:feature ...)`) and `:opcodes`, the opcode table
it loads.

| Model | What | `:opcodes` | Features |
|---|---|---|---|
| `gfx1013` (default) | the PS5's GPU as [ANYPS5] decodes it: RDNA 1 (gfx10.1) opcodes plus RDNA 2's BVH instructions (as LLVM's gfx1013) | `:rdna1`, add `:bvh` | `:bvh :mac-legacy :madmk` |
| `gfx1030` | RDNA 2 (gfx10.3), [RDNA2ISA] | `:rdna2` | `:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy` |
| `xbsx` | the Xbox Series X and S: RDNA 2 [XBSXHC] *(unverified)*, taken as gfx1030 (the maintainer chose) | `:rdna2` | as gfx1030 |

The features follow the guide's "Feature Changes in RDNA2 Devices" and
"Instruction Changes": what RDNA 2 adds, and the RDNA 1 multiply-adds it
removes (`V_MAC_F32`, `V_MADMK_F32`, `V_MADAK_F32`, the legacy ones).
Which of RDNA 2's other additions gfx1013 has is not established; it
lists none of them until a source says so.

## Not done

* The rest of the semantics (`gen/unread-rdna2.lisp`): the float bodies
  with IEEE_MODE branches, the loops (V_BCNT, V_FFBH), the 16-bit and
  64-bit operands, the carries into VCC, the scalar opcodes on 64-bit
  masks, RDNA 1's (gfx1013's) table.
* A step function that consumes the literal, DPP/SDWA and NSA dwords.
* A machine for the Xbox Series.
