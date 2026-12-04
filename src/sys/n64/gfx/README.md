# src/sys/n64/gfx: the graphics microcode in HLE

This area does the RSP's graphics tasks in Lisp, not on the RSP. It is an
HLE area (`XSPE_MACHINE_HLE_AREAS`). It is in an HLE build with the
`n64-gfx` switch (`-DXSPE_N64_GFX_HLE`, on in HLE, off in LLE). An LLE
build always runs the RSP.

The code is the F3DEX2 microcode family as [F3DEX2] `f3dex2.s` gives it,
instruction by instruction (docs/refs.md). The scalar registers are a
register file. The vector unit is lane by lane (`vu.lisp`). DMEM, the SP
DMA, DPC_START and DPC_END are the machine's. Thus the RDP gets the same
command words as from the RSP, through `dp-process`.

| File | What |
|---|---|
| `vu.lisp` | the vector unit: the registers, the accumulators, VCO VCC VCE, the operations, the loads and stores |
| `f3dex2.lisp` | the start, the RDP buffers, the display list commands, the matrices, the end (overlay 0) |
| `vtx.lisp` | G_VTX: the vertices, the lights (directional and point), texgen, fog |
| `tri.lisp` | the triangles to the RDP, and clipping (overlay 3) |
| `task.lisp` | the microcodes known, the boot watched, the display list loop, the task's time, the hooks |
| `check.lisp` | the check build: each task on the RSP, then in HLE, compared |

## The task

1. The CPU clears SP_STATUS.HALT on an M_GFXTASK at IMEM 0
   (`sp.lisp` calls `rsp-hle-start`).
2. rspboot runs on the RSP, in its own time. The HLE looks at each step
   (`rsp-hle-booted`). rspboot's own code goes through IMEM 0x080 from
   0x07C. A jump to 0x080 (IMEM 0x1080) is the microcode's start.
3. At the start, the HLE gets the FNV-1a hash of IMEM 0x1080 to 0x1FC8
   (0xF48 bytes, as 32-bit big-endian words). A known hash: the HLE takes
   the task and the RSP stops. An unknown hash: the RSP continues, and
   the kit says the hash and the text's address one time.
4. At the event `ev-sp-task` (phase 1) the task runs: the start, the
   display list loop, the end. Its DMAs and its RDP lists occur at this
   time.
5. The bits that the task sets in SP_STATUS (SIG1, SIG2, HALT, BROKE) and
   the interrupts that it raises (SP, DP) wait for phase 2. Phase 2 is
   the task's time on the RSP later (`gfx-task-time`).

G_LOAD_UCODE of a known text continues in HLE. G_LOAD_UCODE of an unknown
text gives the remaining task to the RSP at the new microcode's start. A
command byte that is not a command of the microcode gives the remaining
task to the RSP at the address of the jump table (the microcode does the
same jump). The kit says each such byte one time.

## Microcodes

The hash is of the text in IMEM after rspboot. (The rspboot of Ocarina of
Time is not the usual rspboot. It can change IMEM.) The options are the
`CFG_` and `BUG_` flags of [F3DEX2] `ucodes_database.mk`.

| Game | Microcode | Text hash | Options |
|---|---|---|---|
| Paper Mario | F3DEX2_2.08PL | `79DCFC6B` | POINT_LIGHTING |
| Smash Bros. | F3DEX2_2.04H | `308ADECF` | OLD_TRI_WRITE, G_SPECIAL_1_IS_RECALC_MVP, CLIPPING_SUBDIVIDE_DESCENDING, DONT_SKIP_FIRST_INSTR_NEW_UCODE, BUG_CLIPPING_FAIL_WHEN_SUM_ZERO, BUG_NO_CLAMP_SCREEN_Z_POSITIVE, BUG_TEXGEN_LINEAR_CLOBBER_S_T, BUG_FAIL_IF_CARRY_SET_AT_INIT |
| Ocarina of Time | F3DZEX_NoN_2.06H | `8E5F6840` | G_BRANCH_W, NoN, OLD_TRI_WRITE, BUG_WRONG_INIT_VZERO, BUG_FAIL_IF_CARRY_SET_AT_INIT |

Mario Party starts no RSP task in 3000 fields, in HLE and in LLE builds.
Thus it has no microcode here.

## Exactness

**The check build** (`-DXSPE_N64_GFX_CHECK=ON`). For each task that the
HLE takes, the RSP runs the task first. Its RDP lists go to a capture
buffer, not to the RDP. Then the state goes back to the start, and the
HLE does the task. The check compares:

- the RDP command words;
- DMEM 0 to 0xFC0;
- the 32 vector registers, VCO, VCC, VCE;
- SP_STATUS and MI's SP interrupt;
- DPC_START, DPC_END, DPC_STATUS (not the busy bits);
- the SP DMA writes to RDRAM (the count, and a hash of each address and
  word).

3000 fields of each game, the check build:

| Game | Tasks the same | Different | RDP words compared |
|---|---|---|---|
| Paper Mario | 2944 | 0 | 2946134 |
| Smash Bros. | 2531 | 0 | 20002878 |
| Ocarina of Time | 1139 | 0 | 12881601 |

The game run `gamerun_n64_gfx` does this check on `XSPE_TEST_N64_ROM` for
600 fields (docs/run.md).

**The frames.** 3000 fields of the HLE build, against the frame hashes of
an HLE build with `-DXSPE_N64_GFX_HLE=OFF` (the RSP runs all tasks):

| Game | Fields the same | Pictures (runs of one hash) |
|---|---|---|
| Smash Bros. | 3000 of 3000 | 2315, the same order |
| Paper Mario | 2965 of 3000 | 847 and 847; 35 fields in fades (fields 700 to 933) show other steps of the fade |
| Ocarina of Time | 1367 of 3000 | the same to field 1367; after it, other pictures (the play goes another way) |

These frame differences come from the time (below). Each task is the same
as on the RSP (the check).

## Named differences

- **The time.** The RSP's time of a task is a model:
  `158 + 25 cmds + 142 vertices + 4 triangles + 755 clipped vertices`
  RSP instructions, 1.5 PClocks each. The coefficients are a fit
  (non-negative least squares, relative error) to the RSP's instruction
  counts in the check build: 1537 tasks of 600 fields of the three games.
  Over 3000 fields the model gives 97.7 % (Paper Mario), 93.2 % (Smash
  Bros.) and 104.8 % (Ocarina of Time) of the RSP's instructions. The
  task's DMAs and RDP lists occur at the start of this time, not during
  it. The RSP waits for no RDP here (the RDP is done when DPC_END is
  written).
- **A yield after the start.** The task does not see a SIG0 that the CPU
  sets after the task's start. The task ends, and the OS sees no yield.
- **The RSP's PC after the task.** The PC stays where the HLE took the
  task. The OS writes SP_PC before each task.
- **IMEM addresses in registers.** `$ra`, `$11` and savedRA keep no IMEM
  address. A command byte selects its routine by its number.

## Audio

Audio tasks run on the RSP. Their share of the host's instructions with
the graphics HLE (rec-i486 build, 600 fields, `pmcstat`): the RSP's
functions are 1.4 % (Paper Mario), 5.3 % (Smash Bros.) and 10.0 %
(Ocarina of Time). The RDP's functions are 62 % to 77 %. The audio is not
a large share. Thus there is no audio HLE.

## Speed

FreeBSD/32 builds (`-DXSPE_HOST=i386 -DXSPE_I386_MODEL=i486`, Release),
`kit --no-gpu --deterministic --no-audio --frames 600`, real time of the
whole run. The server had other work (load 3.5).

| Game | interpreted, RSP | interpreted, HLE | rec-i486, RSP | rec-i486, HLE | [OPTN64] |
|---|---|---|---|---|---|
| Paper Mario | 24.6 | 23.2 | 6.1 | 6.1 | 2.6 |
| Mario Party | 19.5 | 18.3 | 1.4 | 1.4 | 2.3 |
| Ocarina of Time | 48.6 | 42.6 | 28.5 | 25.7 | 4.35 |
| Smash Bros. | 74.7 | 60.3 | 55.0 | 45.6 | 6.3 |

(ms/field.) The host's instructions, rec-i486, 600 fields (`pmcstat -P
inst_retired.any`):

| Game | all, RSP → HLE | RDP | RSP | the HLE | `n64-run` |
|---|---|---|---|---|---|
| Paper Mario | -1 % | 75.4 → 75.1 % | 1.4 → 1.4 % | 0.0 % | 9.8 → 9.6 % |
| Ocarina of Time | -12 % | 54.6 → 61.9 % | 18.4 → 10.0 % | 1.6 % | 15.1 → 13.2 % |
| Smash Bros. | -18 % | 63.3 → 76.5 % | 16.7 → 5.3 % | 2.3 % | 13.0 → 7.8 % |

The RDP (`rdp::shade-pixel`, `walk-edges`) is now most of the time.

## The RDP and the Voodoo2 path

The HLE sends the RDP the same words as the RSP does, through the same
registers (DPC_START, DPC_END, `dp-process`). The rdp-voodoo path reads
the RDP's stream, so it needs nothing from this area. For it, the
interface is:

- the RDP command words in RDRAM, from DPC_START or DPC_CURRENT to
  DPC_END, given at each DPC_END write;
- the SP and DP interrupts at the task's end (phase 2).

## Tests

- `n64_gfx` (an HLE build): small display lists, with the RDP words worked
  by hand: RDP commands sent on, a segment, G_DL and G_ENDDL, G_SETTIMG's
  address, G_SETOTHERMODE_H, the FIFO's wrap to output_buff, the task's
  end (SIG2, BREAK, the SP interrupt); a yield (DMEM to RDRAM); G_CULLDL
  with and without CFG_NoN; ltBufOfs; the boot watched.
- `gamerun_n64_gfx` (a check build, a ROM given): above.
