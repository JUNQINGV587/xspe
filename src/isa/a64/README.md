<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# A64: AArch64 at EL0

The Switch 2's CPU runs A64 code at EL0. The description is made as
[docs/a64-from-sail.md](../../../docs/a64-from-sail.md) says: the encodings
come from the decode clauses of ScarletNX's `a64.sail` ([SCARLETNX] in
docs/refs.md: sail-arm's Armv9.4-A model, [SAILARM], BSD-3-Clause-Clear,
with ScarletNX's `nx.sail` fixups for EL0), and
the semantics are written by hand in the normalized vocabulary
(docs/norm.md) from the stubs.

| File | Contents |
|---|---|
| `state.lisp` | `defisa a64`; `defregs` (`gpr`, 32 registers of 64 bits, 31 the SP; `nzcv`, a flags register; `vreg`, V0-V31 of 128 bits; `fpcr` with AHP, DN, FZ, RMode; `fpsr` with QC and the cumulative flags), `defexceptions`, `defcontrol`, `defmem` (little-endian); register 31 as ZR or SP (`xreg`, `xreg-sp`, `set-x`, `set-x-sp`); the flags of a sum and of a logical result |
| `defa.lisp` | `defa64enc` (a generated encoding), `defa64`, `defa64w` (the 32-bit and 64-bit encodings of one body) |
| `gen/enc.lisp` | 816 encodings, one for each root decode clause of ScarletNX's `a64.roots` and of `tools/sailscaf/a64.roots` (B and BL, UDF, and every ARMv8.0 FP, Advanced SIMD, crypto and CRC32 clause), two where `sf` is free (`-32`, `-64`), from `tools/sailscaf --a64`. A second decode function of one name gets a suffix: the scalar (sisd) form keeps the plain name (`add-advsimd`), the vector form is `-single-simd`, `-int-simd` ... |
| `gen/stubs.lisp` | not loaded: each encoding's decode and execute functions as comments, the Sail primitives they reach with their norm forms, and a `(todo)` body |
| `int.lisp` | ADD, ADDS, SUB, SUBS (immediate, shifted register, extended register), ADC, ADCS, SBC, SBCS, AND, ANDS, ORR, EOR (immediate), AND, ANDS, ORR, EOR, EON, BIC, BICS, ORN (shifted register), LSLV, LSRV, ASRV, RORV, CLS, CLZ, RBIT, REV, REV16, REV32, UDF |
| `move.lisp` | MOVZ, MOVN, MOVK; SBFM, BFM, UBFM (LSL, LSR, ASR, SBFX, UBFX, BFI, BFXIL, SXTB, UXTH ... are these); EXTR (ROR immediate) |
| `cond.lisp` | CSEL, CSINC, CSINV, CSNEG (CSET, CSETM, CINC, CNEG ... are these); CCMP, CCMN (register, immediate); ConditionHolds |
| `mul.lisp` | MADD, MSUB (MUL, MNEG), SMADDL, UMADDL, SMSUBL, UMSUBL, SMULH, UMULH (the core's `mulh`), SDIV, UDIV (a divisor of 0 gives 0, INT_MIN / -1 gives INT_MIN) |
| `branch.lisp` | B, BL, BR, BLR, RET, B.cond, CBZ, CBNZ, TBZ, TBNZ (`branch-to`, `pc-rel`, `link-address`), ADR, ADRP |
| `ldst.lisp` | the integer loads and stores in every addressing form (LDR, STR, LDRB, LDRH, LDRSB, LDRSH, LDRSW: post-indexed, pre-indexed, unsigned offset, unscaled LDUR/STUR, unprivileged LDTR/STTR, register offset; literal), the pairs (LDP, STP, LDPSW, LDNP, STNP), the prefetches (PRFM, PRFUM: nothing), the exclusives (LDXR, LDAXR, STXR, STLXR of each size, LDXP, LDAXP, STXP, STLXP, CLREX) on a value-based monitor, the ordered accesses (LDAR, STLR, LDLAR, STLLR, LDAPR, LDAPUR, STLUR, LDAPURS*), SVC, BRK and HLT. A field the decode clause fixes in part is fixed by `defa64x`, one instruction for each value |
| `sys.lisp` | MRS and MSR of the EL0 system registers (NZCV, FPCR, FPSR, TPIDR_EL0, TPIDRRO_EL0 read only, CTR_EL0, DCZID_EL0, CNTFRQ_EL0, CNTVCT_EL0 and CNTPCT_EL0 from `host-a64-counter`), SYS (DC ZVA; IC IVAU, DC CVAC, CVAU, CVAP, CIVAC do nothing), HINT (NOP, YIELD...), DMB, DSB, ISB; any other register or SYS is undefined at EL0 |
| `fp.lisp` | the FP rules around the core's IEEE primitives, from [SAILARM]'s `v8_base.sail`: FPCR's modes (RMode, FZ with IDC and UFC, DN, AHP), NaN processing and order, tininess before rounding, FPSR's flags (only where the build has `:hle`'s flag tracking); FPMulAdd, FPMulX, FPCompare, FPRoundInt, FPMax/Min(Num), FPRecpX, FPToFixed, FixedToFP, FPConvert (single, double, half; round to odd), the reciprocal and square root estimates and steps, URECPE and URSQRTE |
| `fpu.lisp` | the scalar FP: FMOV (register, immediate, general), FABS, FNEG, FSQRT, FADD, FSUB, FMUL, FNMUL, FDIV, FMAX, FMIN, FMAXNM, FMINNM, FMADD, FMSUB, FNMADD, FNMSUB, FCMP, FCMPE, FCCMP, FCCMPE, FCSEL, FCVT, FRINTN/A/P/M/Z/X/I, FCVT{N,A,P,M,Z}{S,U}, SCVTF, UCVTF (integer and fixed point) |
| `vldst.lisp` | the loads and stores of V registers: LDR, STR (B, H, S, D, Q in every addressing form), LDP, STP, LDNP, STNP, LDR (literal), LD1-LD4 and ST1-ST4 (multiple and single structures, post-indexed), LD1R-LD4R |
| `simd.lisp` | the Advanced SIMD vocabulary: `vsized`, `ssized`, `fsized` (one body per element size), `vmap` (a vector map over its 64-bit halves), `smap` (the scalar forms), `velems`, `part`, `set-narrow`, `satq` (with FPSR.QC), and the modified immediates' body (AdvSIMDExpandImm), which the shifts by immediate run for immh 0000 |
| `vint.lisp` | three same (ADD, SUB, the halving adds, SQADD ... the compares, MAX, MIN, ABD, ABA, MLA, MLS, MUL, PMUL, SQDMULH, SQRDMULH, the logic, BSL, BIT, BIF), pairwise (ADDP, SMAXP ...), across lanes (ADDV, SADDLV, SMAXV ...), two-register misc (ABS, NEG, SQABS, SQNEG, SUQADD, USQADD, CLS, CLZ, CNT, NOT, RBIT, REV16/32/64, SADDLP, SADALP ..., URECPE, URSQRTE, the compares against zero) |
| `vlong.lisp` | three different (SADDL ... SSUBW, ADDHN, RADDHN, SUBHN, RSUBHN, SABAL, SABDL, SMLAL, SMLSL, SMULL and the unsigned, SQDMULL, SQDMLAL, SQDMLSL, PMULL of 8 and 64 bits), by element (MUL, MLA, MLS, SMULL ..., SQDMULL ..., SQDMULH, SQRDMULH) |
| `vshift.lisp` | the shifts by immediate (SSHR ... URSRA, SHL, SLI, SRI, SQSHL, UQSHL, SQSHLU, SHRN ... SQRSHRUN, SSHLL, USHLL, SHLL, XTN, SQXTN, UQXTN, SQXTUN) and by register (SSHL ... UQRSHL) |
| `vperm.lisp` | DUP, INS, SMOV, UMOV, ZIP1/2, UZP1/2, TRN1/2, EXT, TBL, TBX, MOVI, MVNI, ORR, BIC (immediate), FMOV (vector, immediate) |
| `vfp.lisp` | the vector and scalar Advanced SIMD FP: three same (FADD ... FMLA, FMLS, FMULX, FABD, FRECPS, FRSQRTS, the compares), the compares against zero, FABS, FNEG, FSQRT, FRINT*, FRECPE, FRSQRTE, FRECPX, the conversions (FCVT* to integers, SCVTF, UCVTF, the fixed-point forms, FCVTL, FCVTN, FCVTXN), pairwise, across lanes (FMAXV ...), by element (FMUL, FMULX, FMLA, FMLS) |
| `crypto.lisp` | CRC32B/H/W/X, CRC32CB/H/W/X; AESE, AESD, AESMC, AESIMC; SHA1C, SHA1P, SHA1M, SHA1H, SHA1SU0, SHA1SU1, SHA256H, SHA256H2, SHA256SU0, SHA256SU1 (the rules and tables of src/isa/a32/crypto.lisp, kept apart so that a32 does not change) |
| `exec.lisp` | the executor, the decoder, the step and the run loop |

Tests (`tests/isa/a64`): `a64_sys` runs the system instructions,
`a64_ldst` runs the loads, stores and
exclusives the same way, on memory it fills first. `a64_sem` runs words that `llvm-mc` encoded (an
encoder independent of the Sail) on values worked out from the Arm ARM's
rules, with the edge cases of each group (shifts by 0 and by the width
minus 1, INT_MIN / -1 and division by 0, NZCV after each conditional
compare, branch offsets at their limits), and the undefined encodings;
`a64_vsem` does the same for the SIMD, FP, crypto, CRC32 and the other
integer instructions (saturation and QC, shifts past the element,
FRECPE, FCVTXN's round to odd, FMAXNM's NaN, the CRC check values,
FIPS-197's first AES round);
`a64_prog` and `lower_a64` run a program with a loop, a call and a
return, evaluated and lowered to C, with the same output, and
`a64_vprog` and `lower_a64v` a program of every SIMD and FP group. `a64_qemu`
(`qemu/`) is the independent check: one routine of every group run in
qemu-aarch64 -cpu cortex-a57 and in the interpreter, x0-x28 compared.
`a64_qemu_simd` (`qemu/simd.s`: the scalar FP under five FPCR settings,
NaNs of both kinds in both orders, infinities, zeros, subnormals, the
extremes, ties; 9474 records) and `a64_qemu_vec` (`qemu/vec.s`, made by a
generator outside the tree: every Advanced SIMD group at every
arrangement, the loads and stores of structures, the vector FP under the
five FPCR settings, the crypto, CRC32 and the other integer
instructions; 16107 records) compare a record of V0 or x0, FPSR and NZCV
after each instruction. They are skipped where qemu-aarch64 is missing.

## Not implemented

The encodings of features the Cortex-A57 does not have ([A57TRM]) have
no semantics, so they are undefined: FlagM (CFINV, RMIF, SETF8/16),
pointer authentication beyond the hints (AUT*, PAC*, XPAC, BLRA*, BRA*,
RETA*, LDRA*), LSE (CAS*, CASP*, LDADD ... LDUMIN*, SWP*), BC.cond, BTI,
CHKFEAT, CLRBHB, GCSB, ESB, DGH, CSDB, FRINT32X/Z, FRINT64X/Z, FJCVTZS
and BFCVT. The roots leave out FEAT_FP16's half-precision arithmetic,
BF16, the dot products, FCMLA, FCADD, FMLAL, SQRDMLAH, SHA512, SHA3, SM3
and SM4 (tools/sailscaf/a64.roots names them).

## Candidates: helpers and primitives with no core form

The ISA's own helpers in `int.lisp`: `shift-reg` (ShiftReg), `extend-reg`
(ExtendReg), `bit-mask`, `logic-imm` and `logic-imm-undefined` (DecodeBitMasks),
`movewide`, `bitfield`, `extr-body`, and
these, which another ISA can use:

| Helper | Meaning |
|---|---|
| `replicate` | a field of WIDTH bits repeated through W bits (the Sail's Replicate) |
| `xreg`, `set-x` | register 31 as a zero register in some operand places only: `reg0` tests register 0 |
| `extend-reg`'s sign extension | `sext` of a width known only at run time |
| `bit-mask`'s rotation | `rotr` of a width known only at run time (DecodeBitMasks' element) |
| EXTR's two words | ctil does not lower a shift of a 128-bit value by a run-time amount, so EXTR joins the two words' parts instead of shifting Rn:Rm (a ctil gap, not a missing form) |

The Sail primitives that the stubs reach and that the core cannot
express yet:

| Sail primitives | What is missing |
|---|---|
| `GuestLoadExclusive`, `GuestStoreExclusive`, `GuestExclusiveValue`, `GuestExclusiveStatus`, `ClearExclusiveLocal` | an atomic compare-and-swap for the monitor (ldst.lisp keeps it as state and compares with plain accesses, enough for one guest thread at a time) |
| `GuestAtomicAdd`, `And`, `Or`, `Xor`, `Swap`, `SMin`, `SMax`, `UMin`, `UMax`, `GuestCompareSwap` | atomic read-modify-write and compare and swap (FEAT_LSE) |
| `DataMemoryBarrier`, `DataSynchronizationBarrier`, `InstructionSynchronizationBarrier`, `SpeculativeStoreBypassBarrierToVA`, `ToPA`, `ConsumptionOfSpeculativeDataBarrier` | memory order: a fence with its kind, acquire and release |
| `Hint_Yield`, `Hint_WFE`, `Hint_WFI`, `SendEvent`, `SendEventLocal`, `Hint_DGH`, `Hint_CLRBHB` | hints, which a machine gives a meaning (a yield to the scheduler) |
| `FPToFixedJS` | FJCVTZS's JavaScript conversion (a rule around `fcvt-to-int`) |
| `FPRoundIntN` | FRINT32 and FRINT64 (FEAT_FRINTTS): `fround-int` with a range rule |

The others map to core forms (the stubs say which): `mem`, `set-mem`,
`raise`, `branch-to`, `model-has`, `lane-le`, `cls`, `clz`, the FP
primitives of docs/float.md. The rest are features that EL0 on the
Switch 2 does not reach, which nx.sail removes: SPE, BRBE, GCS, TME,
SError, `ProcessorID`.
