# The recompiler

## Index

* [From plan to emitter](#from-plan-to-emitter)
* [Host registers](#host-registers)
* [Blocks and trampolines](#blocks-and-trampolines)
* [The code cache](#the-code-cache)
  * [Code in a guest's own memory](#code-in-a-guests-own-memory)
  * [The SPU](#the-spu)
  * [Where a program runs](#where-a-program-runs)
* [Several threads](#several-threads)
* [Links between blocks](#links-between-blocks)
  * [A guest through block.lisp's hooks](#a-guest-through-blocklisps-hooks)
* [Running](#running)
* [Coverage](#coverage)
* [Tests](#tests)
* [Speed](#speed)
* [AArch32 (the PS Vita)](#aarch32-the-ps-vita)
* [The VR4300 on IA-32 (the N64)](#the-vr4300-on-ia-32-the-n64)
* [The VR4300 on x86-64 (the N64)](#the-vr4300-on-x86-64-the-n64)
* [The R3000A on x86-64 (the PS1)](#the-r3000a-on-x86-64-the-ps1)
* [The Allegrex on x86-64 (the PSP)](#the-allegrex-on-x86-64-the-psp)
* [The RSP on x86-64 (the N64)](#the-rsp-on-x86-64-the-n64)
* [The Gekko (the GameCube)](#the-gekko-the-gamecube)
* [The R5900 on x86-64 (the PS2)](#the-r5900-on-x86-64-the-ps2)
* [The PPU on IA-32 (the PS3 on MS-DOS)](#the-ppu-on-ia-32-the-ps3-on-ms-dos)
* [A64 (the Switch and the Switch 2)](#a64-the-switch-and-the-switch-2)
* [Next](#next)

`src/rec` (package `REC`) turns guest code into x86-64 machine code at run
time; its first guest is the PowerPC (the PS3's PPU). Nobody wrote a translation rule for it: the emitters are made at build
time from the isel plans ([isel.md](isel.md)), and an instruction without a
plan calls the interpreter. So coverage only changes speed, never results.

| File | What |
|---|---|
| `regmap.lisp` | the register map mechanism: `define-regmap` installs a guest's table, checks it at build time (the roles guests share must agree), makes the run-time tables; `guest-context`, what the emitter reads of a guest from its declarations |
| `ppcx86m.lisp` | the PowerPC guest's table (the first half of the pair's glue: before `emit.lisp`) |
| `hosts.lisp` | the code cache as host interfaces (`host-code-reset`, `host-code-commit`) |
| `emit.lisp` | placing guest registers in host registers; trampolines; interpreter calls |
| `vec.lisp` | 128-bit operands: XMM temporaries, the block's constant pool |
| `space.lisp` | a guest's declared memory space: its accesses, its write hook after a store |
| `gen.lisp` | `gen-emitter`: a run-time emitter from an isel plan |
| `block.lisp` | the block table, keyed by address and mode; the translator of a guest that gives block.lisp's hooks |
| `lcode.lisp` | `define-local-code`: the block table of a guest whose code lives in a writable memory of its own (the SPU's local store), blocks found by their words |
| `guest.lisp` | `define-rec-guest`: a guest's interface (its emitters, block ends and hooks, interpreter entries, translator and lookup) made from its declarations, one form a guest |
| `a32x86m.lisp`, `a32x86.lisp` | the AArch32 guest's map and glue (below, "AArch32"): it gives block.lisp's hooks and is translated by `rec-translate-key` |
| `a64x86m.lisp`, `a64x86.lisp` | the A64 guest's map and glue (below, "A64"): a `define-rec-guest` as the PowerPC's, its memory the wide space |
| `place.lisp` | `define-place-prices`, `define-placement`: each instruction's price on the CPU host and on the GPU, and a program priced whole to choose where it runs |
| `ppcx86.lisp` | the PowerPC guest's glue (it makes `REC` use `ISA.PPC`): its `define-rec-guest`, its fetch, the `rec_step` entry, `host-code-run`, `rec-run`, `rec-run-one`, the scheduler's step |

Everything but `<guest>x86m.lisp` and `<guest>x86.lisp` (a pair's glue,
loaded by `src/rec/files.cmake` for a build with that guest and host) is
guest-neutral, and several guests share a build (the PS3's PPU and SPU).
A guest declares two things:

* its register map, `(define-regmap :ppu (...) :state ppu)` in its
  `<guest>x86m.lisp`, before the emitter. The roles the trampolines use
  (`:membase`, `:context`, `:scratch`, `:vec-scratch`) are the same for every
  guest of a build, and a map that differs there is refused with both; the
  aliases are each guest's own;
* itself, `(define-rec-guest :ppu :isa ppu :prefix rec ...)` in its glue
  (`guest.lisp`): its emitters from its plans (in a kit, those
  `src/isel/recplans.lisp` kept before the machine's own areas:
  [isel.md](isel.md#the-search-cache)), its block ends and hooks, an
  interpreter entry per instruction (C name `<prefix>_step_<index>`), its
  translator and lookup, all named from the prefix (the PPU's is `rec`:
  `rec-native`, `rec-translate`, `rec_step_<index>`). The state slots its
  emitters read and write are its own (`rec-state-off` and `rec-state-width`
  resolved against its state, isel's `guest-slots`).
  `(define-rec-emitters guest :isa :prefix :decode :plans)` makes the
  emitter context and the emitters alone, for a test that writes its
  blocks itself (`tests/rec/spuglue.lisp`).

What the emitter needs of a guest comes from its declarations
(`guest-context`): its GPR file (DEFREGS `:role :gpr`: where, how wide, and
how many of them host registers may hold, none for a file wider than 64
bits), its file named FPR if it has one, its pc and npc (DEFCONTROL: the
slots of its `:pc` and `:npc` places, as wide as the smallest unsigned of
`:addr-width` bits), the size of its instructions and its aliases. A
translator sets them as the emitter's context (`<prefix>-begin`) before its
first byte; the arrays of that context are sized for the largest guest of
the build. Its run loops and its `host-code-run` (whose state type is its
own; the C takes a `void *`) stay in its glue.

Another CPU host needs its own versions of the x86-specific parts
(`regmap.lisp`, `emit.lisp`, `gen.lisp`); [isa.md](isa.md), "As a host",
lists the interface they implement.

Translating guest code block by block into a code cache, with a fallback
to the interpreter, is the classic dynamic binary translator design
[QEMU05]; what differs here is that the emitters are derived from the isel
plans ([isel.md](isel.md), [refs.md](refs.md)).

## From plan to emitter

`(ppu-x86-tilings)` gives, for each PPU instruction it can cover, the
cheapest plan of x86-64 forms (priced by the build's cost model, verified
against the PPU semantics on random inputs) and its *guards*: the tests on
the instruction's fields under which the plan holds. The plans assume
`rc = oe = 0` and nonzero, distinct register fields; `guest-guards` changes each
assumption in turn and keeps the ones that change what the instruction
writes, giving `(= rc 0)`, `(/= ra 0)` and so on.

`define-rec-guest` turns each plan into a static-subset function with
`gen-emitter` (`gen.lisp`), lowered by ctil to C:

```lisp
(rec-native/add insn emit)   ; -> t, or nil when a guard fails
```

With `emit` it writes the plan's forms for the decoded instruction through
`x86-emit` / `x86-emit-mem` (the encoder generated from the SDM); without, it
counts the guest registers the instruction would use. A plan is a tree; the
generated code walks it in post order:

| Plan node | Code |
|---|---|
| guest register leaf | `(rec-gpr-in ra)`: its alias, or a scratch register loaded from the state |
| 64-bit constant leaf | `(rec-const-in v)`: `MOV r64, imm64` into a scratch register |
| immediate leaf | the value, as the form's immediate |
| form | `(rec-dest want rwin o1 o2)` picks the result register, then the form is emitted with each operand in its encoding role (reg, r/m, vvvv, imm) |
| memory form | the r/m is `[r9 + addr]`, the address register a child |
| flags pair `(:cc producer consumer)` | the producer (CMP, TEST, BT) on the first two children, then SETcc and MOVZX r32, r/m8, or CMOVcc into a copy of `dest` (`rec-dest-cmov`: the copy is a move, which keeps the flags) |
| carry pair `(:cf producer consumer)`, `(:cfout ...)`, `(:ofout ...)` | the producer (BT, CMP) on the first two children sets CF, then the consumer's destination is copied in (a move keeps the flags) and the consumer (ADC, SBB) runs; `:cfout` and `:ofout` are its carry out or overflow, SETB or SETO then MOVZX r32, r/m8 |
| one form's flag `(:cfout1 form)`, `(:ofout1 form)` | the form (ADD, SUB, CMP ...) on the children, its destination a scratch copy, then SETB or SETO and MOVZX r32, r/m8: the carry or the overflow as a value |
| implicit result `(:out form result)` | a one-operand MUL or IMUL r/m64: `rec-mul-high` puts one operand in RAX (either way round), pushes and pops the temporaries the instruction holds in RAX and RDX, and moves RDX (the high half) or RAX out; the plan counts the two registers it passes over |

A form's operands are computed in order and each holds its scratch register
until the form has read it; then it is free again (`rec-temp-free`), and
`rec-temp` takes the first free one. So an instruction takes at most the
most registers its plans hold at once (`plan-temps`, `writes-temps`: every
write's result is held until the commits), not one per node: a compare
into a CR field (four CMP + SETcc, the field put in CR) takes 5 of the 8,
where counting one per node made it 27, and it was never emitted.

A variant that does not fit with each form's operands in the tile's order
is emitted with them in Sethi and Ullman's order (`writes-order`,
`*operand-order*`): the operand that needs the most registers, less the
one it holds after, first, so a deep operand is not computed while the
leaves before it hold theirs. The PPU's lfs takes 7 of the 8 so, 9 in the
tile's order. The writes before the stores are tried in the reverse order
too (`write-orders`): every plan runs before the commits, so their order
changes only what is held at once (lfsux: 8 with the update of ra first,
9 after the float). The count, `walk-shared` and `plan-ops` follow the
same orders; a variant that fits in the tile's and the writes' order is
emitted in them.

A node kind or a leaf the emitter has no code for (a register no slot
names) stops the build: it is never emitted as the form it names.

**A subplan computed once.** Where a variant's plans repeat a subplan
([isel.md](isel.md)) on one path through their static choices
(`path-uses`: a subplan in each branch of a choice occurs once, as the
emitter writes one branch), its first occurrence leaves its register pinned
(`rec-pin`, `rec-vpin`): no form takes a pinned register as its result (a
two-address form reads it through a copy) and its temporary is not freed. A
later occurrence emits nothing and reads that register. The last reader
unpins it and may take it, unless a form that has not run yet holds it from
an earlier operand, or the last reader is decided when the instruction is
translated (one under a static choice), or the value is a write's result,
which the commits read: it then stays pinned to the instruction's end.
`shared-temps` counts the registers held that way; a variant that does not
fit them is emitted as trees, as before, if those fit (`variant-share`,
`variant-fits-p`) and read no guest memory twice (`trees-reread-p`: as trees
a repeated subplan is computed again, and another thread may store between
two reads of one load), and one that fits only shared (the SPU's shufb: 23
forms and 7 constants instead of a tree too wide for the XMM temporaries)
is native through it. Not shared: a variant with a result in an implicit
register (`rec-mul-high` takes its operands' registers) or with a write
left out under a static test.

**An instruction that does not fit.** isel may cover an instruction with
plans the map's scratch registers or an instruction's share of the pool
cannot hold; it then has no emitter and the interpreter runs it. Where the
emitters are generated that is said, once an instruction, with the numbers
(`rec-say-unfit`): `rec spu fms: covered by isel, no variant fits the
map's 8 scratch XMM (needs 15): interpreted`. The SPU's float plans need up
to 15 XMM temporaries; a map gives all 16 as `:vec-scratch` while no guest
register is kept in one (`:vec-alias` empty, or the sixteen above them:
below).

**128-bit operands** (`vec.lisp`). An operand of isel's kind `:v128` is in
an XMM register, the result of a form of that kind too; each class has its
own temporaries (`plan-temps` counts them apart, the XMM ones are the map's
`:vec-scratch`).

| Plan node | Code |
|---|---|
| 128-bit guest register leaf | `(rec-vec-in g)`: an XMM temporary, MOVDQU from the state |
| 128-bit state slot leaf | `(rec-vstate-in off)` |
| register of a 128-bit file (the PPU's VRs, isel's `(:rf vr n)`) | `(rec-vstate-in (rec-file-off vr n))`: the file's slot offset plus 16 n, from its DEFREGS |
| static 128-bit leaf (an immediate splatted over the lanes) | `(rec-vconst-in hi lo)`: MOVDQU xmm, [rip + d] from the block's constant pool |
| form with an XMM result | `(rec-vdest want rwin o1 o2)`, then the form: PADDD, PAND, EXTRACTPS into a general register |
| 128-bit target | `(rec-vec-out g r)`, `(rec-vstate-out off r)`, `(rec-vstate-out (rec-file-off vr n) r)`: MOVDQU to the state |

A 128-bit guest register is read from the state and written back by each
instruction, unless its block keeps it in a vector alias (the map's
`:vec-alias`): on a host with AVX-512F and VL the SPU's are xmm16 to
xmm31 (`spux86m.lisp`), given to the registers a block names twice or
more (`rec-choose-vhot`), loaded at its entry and stored at its end. Only
an EVEX form names those sixteen (a VEX or legacy encoding keeps the low
four bits of the number, and writes xmm0 to xmm15): a form without one
(VPCMPEQD with an XMM result) has its operands there copied below xmm16
(`rec-vlow`) and makes its result below, which the commit moves into the
alias (`rec-vlow-want`, `rec-vec-out`; `rec_spudiff`'s compare read again
in its block). The pool is data of the block: `rec-emit-end` writes
it after the last instruction (`rec-pool-flush`: 16 bytes a value at a
16-byte boundary, a value used twice there once) and sets each load's
displacement. A form that reads 128 bits of its r/m, with no immediate
after the displacement, reads a pool value where it lies (`pool-operands`,
`rec-x86-pool`: PANDN xmm, [rip + d]; the pool is 16-aligned and so is a
block's start, which the forms without VEX need); any other occurrence is
loaded into a temporary where it is read. A pool value is never held in a
register for a later reader, so it adds nothing to what a variant holds at
once. An instruction's plans may read 32 values 96 times (`+rec-pool-insn+`,
`+rec-pool-insn-loads+`, `variant-fits-p`; the SPU's fs reads 17 values 62
times); the pool holds 512 values, kept once each, and 6144 reads. A full pool is the translator's fault, which
ends a block before an instruction that might not fit: `rec-pool-read`
then says the counts and stops the run (`rec_poolfull`, `rec_poolreads`),
it never reads a slot that was not filled.

**A declared space** (`space.lisp`). A guest whose `defmem` has a space in
its state says `(define-rec-space spu)` in its glue. A plan's `(:smem
form)` node is then the form with the r/m `[context + the space + addr]`
(`rec-x86-space`): isel proved the access stays inside the space
([isel.md](isel.md)). After an instruction that stored there, once its
writes are in the state, the code calls the space's write hook
(`<state>-mem-wrote`, [norm.md](norm.md)) with the state, the address and
the size, as the interpreter's store does (`rec-space-store-check`, the
fallback's call sequence). A true result says code was written over: the
block is left with that instruction counted and pc = npc = the next one. A
variant stores into the space once at most.

The form's operand list (from the SDM) says which role each plan child has.
Two-address forms (`ADD dest, src` reads `dest`) get their first input copied
into the result register first; `rec-dest` never makes that copy clobber
another input. The root's register becomes the guest destination
(`rec-gpr-out`); a store has none.

`rec-native` dispatches on `ppu-decode`'s index, so it decodes exactly as the
interpreter does.

## Host registers

The PPU's map is the table in `ppcx86m.lisp` (`define-regmap`), so changing a
role is a one-line change; build-time checks keep the roles apart and keep `rsp` out.

| Register | Role |
|---|---|
| `r9` | guest memory: the unix resolute maps the 4 GiB effective address space flat, so its base is a one-level page table; a guest access at `a` is `[r9 + (wrap 32 a)]` |
| `r10` | the runtime context: the PPU state struct (`src/isa/ppc/state.lisp`) |
| `r11`–`r15` | the block's hot guest GPRs |
| `xmm0`–`xmm7` | vector scratch, shared by every guest of a build (128-bit plans take up to eight) |
| `xmm8`–`xmm15` | hot guest vector registers (VMX/FPR; no emitter uses them yet) |
| `rax rcx rdx rsi rdi r8 rbx rbp` | scratch, taken in this order, dead at the end of each guest instruction; `rax` and `rdi` are also the call sequence's |

**Assumption, to confirm:** the request named `%r10` both as the runtime
pointer and as the first of the hot aliases (`%r10, %r11, ..., %r15`). Here
`r10` is only the runtime pointer, and the aliases are `r11`–`r15`.

**Hot registers** are chosen per block: the translator's first pass counts
how often the block's native instructions use each guest GPR, and the most
used ones (two uses at least) get the aliases. A register used once gains
nothing from an alias (its load at block entry costs what the direct load
does), and a block is short, so counting is cheap and fits the block better
than a static choice (`r1`, `r2`, `r3` ...) would. Other guest registers live
in the state struct, addressed off `r10`.

## Blocks and trampolines

A block is the straight run of guest instructions from its address to the
first that may change the flow of control (one that writes `npc`), at most
64, and fewer when its code would not fit: the translator ends it before an
instruction when the code so far, one more instruction at its bound
(`+rec-insn-max-bytes+`, 2048: rec_enc and rec_spuenc print the largest
emitter, 165 and 1124 bytes), the block's end and its constant pool would pass
`*rec-code-limit*` (the 16384-byte buffer), or the pool would be full
(`rec-room-p`). An HLE thunk or `sc` only ever starts a block, so a run loop that
dispatches those itself (the scheduler's) sees each one first. A block is a
function `uint32_t block(ppu *cpu, uint8_t *mem)` returning the number of
guest instructions it ran:

```
exit:   [add rsp, 8]; pop ...; ret         <- early exits jump back here
entry:  push the SysV callee-saved registers the block uses; [sub rsp, 8]
        mov r10, rdi; mov r9, rsi
        mov alias, [r10 + gpr]             each hot guest GPR
        ... the guest instructions ...
        mov [r10 + gpr], alias             each alias written
        pc = npc = the next guest address; eax = instructions run
        [add rsp, 8]; pop ...; ret
```

The stack stays 16-byte aligned for calls. An instruction without native code
becomes an **interpreter call**: the aliases written so far are stored, `pc`
is set, `r9` and `r10` are pushed (SysV: they, `r11` and all of `xmm` are
caller-saved), and the instruction's own interpreter entry is called with
the state and the instruction word (`rec_step_<index>`, one per PPU
instruction, made by `define-rec-guest` from the guest's step body;
`rec-step-address` picks it at
translation time). It does what `ppu-step` does with the decoding done
already, and returns true when the block must be left (an exception, or the
instruction went elsewhere than the next one): the block then returns with
that instruction counted. Otherwise the aliases are reloaded, since the
interpreter may have written any guest register. A direct call per
instruction is one the host predicts: going through `ppu-step`'s decoding
switch (an indirect jump) made BLES02219 1.5 times slower (118 against 178 M
instructions/s).

Struct offsets and the addresses of the step entries are host facts only the lowered C
knows: `(slot-offset ppu gpr)` and `(entry-address rec-step/add)`
(`src/core/native.lisp`) lower to `offsetof()` and to the entry's address; a
Lisp running the description, which runs no machine code, gets 0.

## The code cache

`hosts.lisp` declares it; the unix resolute implements it: 256 MiB of
memory with no file behind it (memfd), mapped twice, read-execute where code
runs and read-write where blocks are written, so no page is writable and
executable at once and writing a block never takes a page from a thread that
runs code on it (FreeBSD and Linux amd64); a page takes memory once code is
written to it. Blocks are keyed by guest address
in a hash table of 2^20 slots (open addressing: linear probing from a
multiplicative hash of the word address), which keeps every block of the
region, so a block is translated once until the region is full or the table
half full; then every block is dropped (`rec-reset`), counted in the run's
summary (`code cache full`). Guest code is assumed not to change once run
(there is no invalidation yet).

Why a hash table: a table indexed by address bits gives one slot to every
address at a stride (65536 slots of bits 2..17: 256 KiB), and a game's code
spans tens of MiB, so two blocks that run in turn evict each other and are
translated again each time; the copies then fill the region, which drops
every block. A game translates a few hundred thousand block addresses.

### Code in a guest's own memory

A guest that runs code from a small memory of its own, which DMA, the
system and the guest's stores rewrite while it runs (the SPU: the SPURS
kernel loads one job after another at the same local store address), gets
another table, made by `(define-local-code isa :instances N :fetch fn
:mem-type type)` (`lcode.lisp`; the memory's size and word from the ISA's
`defcontrol`):

* a block is keyed by its *instance* (which copy of the memory: one SPU of
  the HLE's pool, named by the run loop, so nothing is added to the guest's
  state struct, which save states hold by size) and its address, and kept
  with its words. It is found where the memory holds the same words,
  compared word by word: no hash, so two jobs never share code by a
  collision. Its words decide where it ends, so equal words are the same
  block: a job loaded again, or in another SPU, is not translated again;
* each instance has an **epoch** and a fast table (address to block, with
  the epoch the block was checked in): a hit in the current epoch costs no
  compare. Epoch values only grow;
* each instance has a mask of its **code pages** (the memory in 64 pages:
  4 KiB of the local store) holding a block checked in its current epoch.
  A write that touches one starts a new epoch with an empty mask, and each
  block is compared again when next entered (found again unless the write
  changed it); a write elsewhere costs nothing.

Writes are told with their range. Outside a run, the system's writers
(the HLE's job loader) call `(lcode-wrote instance addr nbytes)`. The
guest's own writes come through its ISA's write hook (the SPU's
`spu-mem-wrote`, the hook `defmem` gives its space, called by every LS
store and DMA into the LS) as
`(lcode-written addr nbytes)`, which counts for the instance the run loop
armed (`*lcode-current*`) and sets `*lcode-leave*` on a hit: the block that
wrote leaves after the write, so the rest of a block changed under it does
not run. With `*lcode-check*` 1 every entry compares the block's words, and
a block whose memory changed with no write told is said with its instance
and address and counted (`*lcode-stale*`): a writer the table was not told
of, found by the lockstep harness. The code is in the region the PPU's
blocks use: `rec-reset` (a full region, a loaded state) moves
`*rec-generation*`, and the table drops its blocks with it.

`rec_lcode` runs the table on SPU local stores: a job translated once and
found in another SPU, rewritten in place (found again), another job over it
(translated) and the first back (found), the SPU's own store into its code
(the block leaves), a write not told (stale in the fast table, said in
check mode), and `rec-reset`.

### The SPU

The SPU's glue (`spux86m.lisp`, `spux86.lisp`) declares it
`(define-rec-guest :spu ... :table :local)`: its blocks are in the local
code table (`define-local-code isa.spu::spu`, one instance per local
store, refused at build time when the HLE's SPU pool is larger), its
own writes reach the table through the local store's write hook
(`spu-mem-wrote`), its block ends come from its semantics (a write of npc,
or a call into the machine: a channel, a stop, a halt). An instruction
isel covers on the x86-64 table (`isel:spu-x86-tilings`) is emitted from
its plan, its 128-bit registers in XMM temporaries (`vec.lisp`) and its
local store through the declared space (`(define-rec-space isa.spu::spu)`,
`space.lisp`: a native store calls `spu-mem-wrote`, and a hit on a code
page leaves the block); every other one is a direct call of its
interpreter entry (`spu_rec_step_<index>`). The runs count how many of
their instructions ran natively (`*lcode-ran-native*`). An instruction
that calls into the machine has native code through a declared call effect
(`defcall`, `src/core/call.lisp`: the slots the call reads and writes, its
memory, whether it stalls or halts, all declared, and isel plans the call
with its arguments and its result): rdch, wrch and rchcnt
(`spu-chan-read`, `spu-chan-write`, `spu-chan-count`), and bisled, whose
read of the pending events is `spu-event-pending` (it looks for the
decrementer's underflow, so it reads the time base and may record the
event): its link is written, and npc is the target or the next instruction
by a CMOV on the call's result. `(spu-rec-run cpu inst limit)` is `spu-run`'s
contract with blocks. With `*spu-rec-lockstep*` 1 every block is checked
against the interpreter run from the same state, every slot of the state
compared (`define-state-mirror`, src/core/host.lisp), a difference said
with its SPU and block and counted. A block that ends by a call into the
machine is checked up to the call: the interpreter's state before it
against the state the call's entry began from, and the entry and word
the call was given against the word there. The call runs once (what the
MFC does reaches main memory, which a second run would see changed: a
putllc over the line the first one wrote fails). When the PS3's HLE is in
the build its pool runs a slot's SPU
through `spu-rec-run` (`spu-exec-slice`) and tells the table of its writes
(`spu-ls-changed`).

`rec_spudiff` runs SPU programs interpreted and recompiled from the same
state and compares every slot after each, in lockstep: a loop with a call,
halts and an invalid word, DMA with a channel stall and its resume, a store
into its own block (the block leaves, the new word runs), a block that
rewrites itself, an atomic update (getllar, putllc), a block across the
local store's end, two jobs in turn at one address in two SPUs, a
budget ending inside a block, and interrupts (on the inbound mailbox, on a
list's stall-and-notify, on the decrementer), which `spu-rec-run` takes
between two blocks; then the emitter's guest context after the
SPU's blocks and after a PPU block.

### Where a program runs

The SPU has two hosts: x86-64 (src/isel's `:x86` table) and SPIR-V
(`spuspv.lisp`'s coverings). The maintainer's choice: match a whole
program on both, price both with the cost models, take the cheaper
(`place.lisp`).

* `(define-place-prices isa :x86 plans :spv coverings)` makes two tables
  by instruction index, at build time. On the CPU host an instruction costs
  its plan's first variant (the base assumptions), or, without a plan, an
  interpreter call: the sequence `rec-emit-fallback` writes, decoded and
  priced form by form along the path that stays in the block (push and
  pop priced as a store and a load, call as a branch), plus the dearest
  operation of its semantics (`cost-sem-entry`). On the GPU it costs its covering, or has no price.
* `(define-placement isa :decode fn)` prices a program at run time. A
  program is what an instance runs from where its code was loaded
  (`place-open`) to where it ends (`place-close`); its blocks are added as
  they are entered (`place-block`), each once. Per instance, at the job
  chain's parallelism N: the CPU host's price is the sum of its x86 prices;
  the GPU's is (D + K x the sum of its SPIR-V prices x ceil(N / W)) / N,
  plus the window, with W the GPU model's warp, K the CPU units a GPU unit
  costs on this build's machines (`+place-k-ppm+`, in millionths), D a
  dispatch (`+place-dispatch-units+`) and the window the part of the local
  store the program touched (its code's pages and the pages written while
  it ran, `lcode.lisp`'s `*lcode-touched*`) taken to the GPU and back
  (`+place-window-units+` for 256 KiB). K, D and the window's cost are
  measured once per GPU by `tools/placecal` (`placecal.c`, `fadd.comp`,
  `empty.comp`; built and run by hand, headless); `place.lisp` holds an RX
  6700 XT's against a 5.168 GHz core: K 0.02568, D 64.0 us, the window
  1266 us. An instruction with no GPU price keeps the program on the CPU
  and is named; the stop or return that ended the program is the shader's
  end, at no cost.
* The choice and both prices are said once per program
  (`place: program at 04C00, 281 instructions in 1 blocks: x86 ..., gpu ...
  per instance at 4096 (K ... ppm, dispatch ..., a window of ... bytes ...;
  measured on an RX 6700 XT): ...`).
  The CPU host's code runs either way:
  there is no GPU runner for SPU programs yet, and when the GPU was cheaper
  the line says so.

`rec_place` prints both tables for the SPU and prices programs: a byte
loop (not on the GPU, its first load named), lane maps at 1 and at 4096
instances and a long one (x86 every time: a window of one 4 KiB page costs
each instance more than the program), said once over two runs, one with
16 KiB of input written while it runs (a window of 24 KiB: two code pages
and four of data), one with a
stop inside, and one whose x86 price is set high (the GPU's side of the
choice, said).

ECL and `ctil --eval` cannot run machine code, so the reference
implementation of `host-code-run` interprets the guest instructions the block
was made from, with the block's exit rules. That is what the code must do,
and it is the reference the C, whose blocks are real x86-64, is checked
against (golden output, and ECL under `XSPE_ECL_ORACLE`).

## Several threads

The host mode of the thread machinery (`src/sched`) runs guest threads on
host threads, so blocks are looked up, translated and run by several at once:

* A lookup reads the table with no lock. A miss takes the translation lock
  (`rec-lock`; the waits are counted in `*rec-lock-waits*`, in the run's
  summary when there are any), looks again, since another thread may have
  just made the block, and translates: the emitter's state and the region are
  the lock's.
* A block goes in with its tag stored last (`host-rec-tag-set`, a release)
  and is found by its tag read first (`host-rec-tag`, an acquire), so a thread
  that finds a tag finds the block's entry, length and mask whole.
* The run counters (`rec-entered`, `rec-ran`, `rec-ran-native`) are each host
  thread's own (`host-rec-count-add`) and summed when read, exact once the
  threads stopped.
* `rec-reset` reuses the region: it runs only while no other thread runs a
  block or looks one up.

`rec_threads` runs one program of 200 blocks on four host threads at once
(`tests/rec/threads.lisp`, its threads in `threads.c`): each ends as the
interpreter does, every block is translated once, and the counters add up.

## Links between blocks

A guest whose `define-rec-guest` says `:chain t` (the PPU) links its blocks:
a block's normal end goes straight on to the next block, without returning
to the run loop, when it is known. The code region is never writable and
executable at once, so no jump is patched: each block has a **cell**, data in
the unix resolute (`host-code-link`: the next block's entry, its guest
address, its length), and its normal end reads it:

```
        pc = npc = the next guest address (or npc after a native branch)
        total += n; left -= n                        the chain record
        rax = cell.entry; if 0, return
        if left < cell.len, return                   the budget stays exact
        if pc != cell.pc, return                     a branch may go elsewhere
        rdi = r10; rsi = r9; [add rsp, 8]; pop ...
        jmp rax                                      its entry, as a call would
return: record the cell; eax = 0; jmp exit
exit:   eax += total; [add rsp, 8]; pop ...; ret
```

so a run returns every instruction it ran. `host-code-run-chain` sets the
record (no instructions, `left` the budget); the run loop, `rec-run-one`,
fills the cell of the exit a run returned from with the block the next run
starts with, when it starts at the pc that run left and no drop came between
(`*rec-gen*`), and never with a block that starts with an HLE thunk or `sc`.
A drop takes every link with it: cells are given out again from 0, each
emptied as it is given. With a `stop` the run loop gives only the first
block's length, so nothing past it runs.

What the scheduler checks between two blocks (`sched-slice`) holds inside a
chain: its budget, cut at the next timer event, is `left`; a thread switch,
a stop or an HLE stop come only from thunks and `sc`, which the loop
dispatches itself, or from an exception, which leaves its block early (an
early exit never links); a watch (`--watch`) turns the recompiler off. The
time base (`mftb`) reads the host's clock, in `--deterministic` runs too: a
hole in determinism from before, which links do not change. A fault inside a
chain leaves pc on the instruction that faulted, and the scheduler's step
takes the fault report's word from there. PPU code written over after it ran
is still not seen (no invalidation, as above): links change nothing there.

### A guest through block.lisp's hooks

A guest whose glue gives block.lisp's hooks (the MIPS CPUs: the PS1's, the
PS2's, the PSP's, the N64's VR4300) links its blocks when its machine's file
redefines `rec-links-p` to true: `rec-translate-key` gives each block a
cell, the run loop runs it with `host-code-run-chain` within what is left of
its budget and fills the cell its run returned from with the next block
(`rec-link-after`, `rec-count-chain`; never a block of no instructions,
whose exit would go on into itself). Such a machine drops single blocks
where its code was written (`rec-drop`), so every cell that names a dropped
block is emptied before the next run (`rec-unlink-dropped`, from the
machine's code check; `*rec-cell-to*` keeps each cell's block, a dropped
block's tombstone tells which), or an exit would go on into the old code.

A link holds only what the run loop would check: a block's normal end
must leave the state the loop asks of a block's start, and an instruction
that may not (an interpreted one that raises, writes code, makes an
interrupt pending, starts a hazard) leaves its block early, which no cell
follows. What a normal end may still leave otherwise the exit tests: a
guest's own test (`rec-emit-link-guard`, the PS1's load in flight). The
budget is the guest's: instructions, or its time (`rec-chain-cost`, a
block's share, which its normal end takes from `left` and a link to it
needs; the PS1's cycles). A machine that counts time from where a run
started gives its interpreter entries their place in the run
(`rec-step-pos-p`: a third argument, the instructions the run ran before
the instruction, the blocks it went through and the block's own).

## Running

* `(rec-run cpu stop max)` is a drop-in for `(ppu-run cpu stop max)` with the
  same contract. It enters a block only when `stop` is not inside it and the
  block fits in what is left of `max`, and steps the interpreter otherwise.
* `(rec-run-one cpu stop max)` runs one block, and the blocks its exits link
  to while they fit in `max` and there is no `stop`, or, when the block would
  pass `stop` or `max`, steps the interpreter through the block's
  instructions up to them (the block at each next address reaches at least as
  far as this one, so none of them would fit, and none is translated).
* The HLE scheduler's `sched-slice` runs ordinary instructions through
  `sched-step` (`src/sys/ps3/lv2/sched.lisp`: one `ppu-step`). When `src/sys/ps3/lv2` is in the
  build, `src/rec` redefines it to run a block within the slice's budget;
  `*rec-enabled*` 0 keeps the interpreter.

## Coverage

216 of the 376 PPU instructions have native variants (the test `isel_ppu`
prints the count and each plan; docs/isel.md has the list by group). `(rec-native insn emit)` tries the instruction's variants in order;
the first whose guards hold emits. A variant's writes are computed first
(stores last), then committed in program order: GPRs to their aliases or the
state, slots with `rec-state-out`. A write whose plan is, under a static
test, the target's own value is not emitted (mtspr). A native write of
`npc` (a branch, which ends its block) makes the block's end set pc = npc.
A seeded variant (docs/isel.md, "Seeds") starts with its seed's test, `TEST
dword [context + off], mask` and a `JNE`, then its native code and a `JMP`
past the interpreter's call that the jump lands on (`rec-seed-check`,
`rec-seed-join`). The native way stores its dirty aliases before the `JMP`;
the interpreter's call stores them before it and loads the hot ones after,
so the code after both sees the guest registers alike. `rec_diff` has a
program that runs fcfid natively, then with FPSCR[RN] = 1 (mtfsfi) through
the interpreter, then natively again, and runs its odd programs with
FPSCR[RN] = 1.

Each block keeps a mask of its native instructions, so the run counts the
instructions blocks ran and how many ran natively (the kit's summary:
`run: instructions in blocks N, native M`); a seeded instruction counts as
native whichever way its test takes.

## Tests

| Test | What |
|---|---|
| `rec_enc` | each emitter's bytes decoded with `x86-decode` and compared with its plan (the plan's forms in order, only moves between), with and without hot registers, aliased operands, the guards, the trampolines (golden output) |
| `rec_diff` | 50 programs (two written, 48 random: covered instructions with random fields, `rc`/`oe` set at times, other integer instructions, loads and stores around `r31`, forward branches, `sc`) run by `ppu-run` and by `rec-run` from the same state, compared in full (GPRs, FPRs, VRs, CR, XER, LR, CTR, pc, npc, the exception, the data), also with budgets and stops inside blocks; then with links (no stop): each program run twice, the second time through the cells the first filled, the stride loop at every budget from 1 to 80, code rewritten and dropped after its blocks were linked, and a fault in a chain's second block; the C (real x86-64) against golden output (and ECL under the oracle) |
| `rec_spuvec` | the recompiler's core with a test's own SPU glue (`define-rec-emitters`): each of the 47 SPU instructions isel covers, emitted from its plan as a block and run on 3 random states against the interpreter's step (128 registers, pc, FPSCR, the local store), 6 mutants that must differ, and a store through the space with its hook call (heard once with the address and 16 bytes; a true result leaves the block before the next instruction) |
| `rec_unfit` | an instruction isel covers whose plans a one-XMM map cannot hold: the line that says it stays interpreted, with what it needs and what the map gives |
| `rec_spuvecf` | the SPU's single-precision instructions (fm, fa, fs, fma, fms, fnms) in an hle build, recompiled against interpreted: random states, every pair of 16 edge lanes, squares, the result over an operand |
| `rec_poolfull` | the constant pool filled past its end: the run stops and says the counts |
| `rec_poolreads` | one pool value read more often than a block may: the same |
| `rec_spuenc` | the same emitters' bytes decoded and compared with their plans' forms, a mutant the comparison rejects, the pool's bytes and displacement, the store's hook sequence |
| `gamerun_rec_disc` (a game run, a build target) | BLES02219 booted in the compiled program and run with the scheduler, interpreted and recompiled: both stop at the first HLE function without a body after 1214665 instructions, and reach the same state after 200 M instructions past the stubs (11 threads) |
| `rec_bench` | times the interpreter and the recompiler (prints) |
| `rec_lcode` | the table of code in a guest's own memory on SPU local stores (golden output): jobs over each other, writes told and not told, `rec-reset` |
| `rec_recplans` | the plans `src/isel/recplans.lisp` keeps before the recompiler: each pair's variable holds them, and the recompiler's call gives that same list, with no second search (golden output) |
| `rec_a64_x86` | A64 recompiled against its interpreter (below, "A64") |

## Speed

Compiled C (`-O2`, `-march=native`), FreeBSD amd64, an i5-9400 (the `skl`
cost model), the interpreter being the lowered `ppu-step`:

| Run | Before (45 instructions) | Now (93) |
|---|---|---|
| BLES02219, 300 flips, `--no-gpu --deterministic` | 7.0 s, 42.8 fps real | 5.5 s, 55 fps real |
| instructions run in blocks natively (BLES02219) | 40.9% | 62.7% |
| `rec_bench` alu (47 M covered instructions) | x4.28 | x4.15 |
| `rec_bench` sum (1.3 M, loads, a compare and a branch) | x1.68 | x1.51 |

## AArch32 (the PS Vita)

Status: not complete. The Vita's, the 3DS's, the GBA's and the DS's default
builds have this recompiler (`XSPE_MACHINE_REC` in their `machine.cmake`); `--interp`, or a
build with `-DXSPE_MACHINE_INTERP=ON`, interprets. Its known gap (a
recompiled game run whose state is not yet compared with the
interpreter's) is in `src/sys/vita/README.md`, "Open items".

The second guest: A32, T32 and T16 on one state (`src/isa/a32`), the pair
`src/isel/a32x86.lisp` (the front, as the PowerPC's) and
`src/rec/a32x86m.lisp`, `a32x86.lisp` (the map and the glue). The generic
parts gained what a second guest needs, each a constant of the build:

| Need | Where |
|---|---|
| a 32-bit GPR and pc in the state (loaded zero-extended) | `define-regmap`'s `(:gpr-bits 32)`, `(:pc-bits 32)`; `rec-load-gpr`, `rec-store-pc` |
| instructions of 2 or 4 bytes; blocks of one instruction set and IT state | `block.lisp`'s hooks: `rec-insn-bytes`, `rec-block-begin` (the block's key: the address, the T bit at 32, ITSTATE at 33), `rec-insn-done`, `rec-block-end-sync`, `rec-count-one`, `rec-emit-one` |
| Thumb blocks at halfwords | the block table's hash of the key from bit `(:slot-shift 1)` |
| a static value besides the fields (ITSTATE) | `*rec-statics*`, bound in each emitter |
| a field of a state word (the CPSR's N Z C V, T, IT) | the target `(:field slot pos width)`, committed by `rec-state-field-out` |
| a branch only under a static choice (`MOV PC, Rm` but not `MOV R1, Rm`) | the npc's unchanged branch is the place itself, so `plan-same` leaves the write out and the block goes on |

**Flags as registers.** Each of N, Z, C and V is a place of its own in the
plans (docs/norm.md, topic 2): an instruction's flags are four writes, each
covered on its own (N: SUB then BT and SETB; Z: SETE; C: CMP and SETBE; V
from the operands' signs [HD13]) and put in the CPSR word. A flag a later
instruction of the block writes before anything reads the CPSR is dead (the
flags' liveness in a block, `a32x86.lisp`; the flags are N, Z, C, V, Q and
GE, isel's `a32-live-mask`): going from the block's last instruction to its
first (`rec-block-counted`, a hook of `block.lisp`), each one's dead flags
are those no instruction after it reads (its plans, its condition, an
interpreter call: every flag) before one writes them, and the block's end
reads them all; a flag an instruction writes with its own value (Thumb's
MOVS and ANDS keep C) is neither written nor read there (`a32-effects`
leaves that write out). The instruction is counted and emitted with them: their
commits, each a read-modify-write of the CPSR word, are left out, and a
variant isel made under the contract that they are dead may be the one
that holds (`(dead-fields cpsr MASK)` among its guards, [isel.md](isel.md)):
one without any of its flags, which computes none of them where they are
all dead (a Thumb ADDS is then its ADD), or one without a flag no tiling
covers, so an instruction interpreted elsewhere (Thumb's NEGS, whose V has
no plan) is native where that flag is dead. The first pass reads the block
as far as it goes with every flag dead, counting nothing; an instruction it
read as native that is interpreted under its own dead flags, and ends its
block when interpreted (on the GBA's board, one that does more than load),
ends the block there. Thumb-1's data processing always sets the flags, so on
the GBA most of a block's flags go. `run: instructions emitted without their
dead flags N` (verbose) counts the variants under a contract emitted.

**Conditions and the IT block.** A plan is made for the condition AL (A32's
cond field 14; a Thumb instruction's ITSTATE with its condition AL). Before a
conditional instruction's plan the block tests its condition, itself a plan
(`a32-cond-plans`: `condition-holds` covered with BT, SETcc, CMP, AND), and
jumps over the plan when it fails. The translator follows ITSTATE through
the block (`it-advance`, IT's own write); the CPSR's IT bits are written
only before an interpreted instruction and at the block's end.

**The run loop.** `src/sys/vita/cpu.lisp` runs the instructions at the pc
through `cpu-steps`, which `a32x86.lisp` redefines: a block when it fits in
what is left of the run's budget, else one interpreted step. The HLE's
thunks are addresses the loop dispatches before it runs a block, so their
calls and the scheduler's thread switches (which copy the state struct)
see an exact state, and a run gives the same instruction count as the
interpreter.

**The GBA's board.** The GBA (`src/sys/gbads`, the a32-bus switch) counts
the cycles of every access of its CPU, its fetches too, and runs its events
and takes its interrupts between instructions. Its loop asks `cpu-block`
(`a32x86.lisp`) to run the block at the pc. A block holds only code the
bus says it may (`code-block-p`: the cartridge's ROM but the GPIO port's
registers, the first mirror of EWRAM and IWRAM), read through the bus's
`peek`. No load or store has a plan there (each goes through the bus), so
they are interpreted; a block holds native instructions and interpreted
loads (an instruction whose body calls the bus only to read, and writes
only general registers and the next pc), and ends after any other
interpreted instruction, whose store, CPSR write or exception may change
what the loop looks at. Native instructions take no step, so their fetches
are counted by the next interpreted instruction's step, before its own, in
their order, and by the loop after the block for those after the last one:
every access sees the clock it sees when each instruction is interpreted.
Each run of native instructions starts only where the loop would let its
last one start, before the next event and the run's limit
(`cpu-block-fits`, at the block's start); after an interpreted load, whose
read of a register runs the events due, also with no frame whole, stop,
halt or interrupt to take (`rec-board-after`), else the block is left
there. A store to a 4-byte line of the work RAMs a block was read from,
by the CPU, a DMA or the BIOS, drops the blocks that may hold it before the
next one runs (`code-dirty-next`), as the N64's 256-byte lines do; a line
is a word, so data beside code (a sound driver's work area after its
routine, written each frame) drops no block. A run's frames,
instructions, cycles and state are the same recompiled and interpreted
(`gba_rec_same`). With the bus, a load's or a store's plan needs a call of
the bus whose effects are declared; until then its block is as long as the
code between stores and branches.

The blocks link (block.lisp's `rec-links-p`): a block's normal exit calls
the board (`rec-board-link`) before it goes on through its cell, which
counts the fetches of the block that ended, as the loop would after it,
then lets the run go on only when the loop would do nothing before the
next block (no event or the other CPU's turn due, no interrupt to take, no
halt, stop or frame whole, no store to code), the cell names a block of
the CPU's key (its address and set) and that block's first run of native
instructions starts before the next thing the loop does (`cpu-block-fits`).
A run that returns counts its last block when it left early. A block
dropped for a store to its code empties the cells that name it
(`rec-unlink-dropped`).

The DS's board is the same loop with its own map and clock: its ARM9 runs
two instructions a cycle (the board's `fetch-cycles` and `fetch-take` count
instructions there, not fetches), a block holds code from the first mirror
of main memory and of the ITCM where the DTCM does not lie, and a change of
CP15's TCMs drops every block, as it changes what an address fetches. The
plans are searched for the build's first AArch32 model, the ARM9's
(arm946e); the ARM7's program, when the card runs one, stays interpreted.

## The VR4300 on IA-32 (the N64)

Status: not complete. The N64's build for an IA-32 host has this
recompiler by default (on x86-64: the next section):

```
cmake -B build-n64r -DXSPE_MACHINE=n64 -DXSPE_HOST=i386 -DXSPE_I386_MODEL=i486 \
      -DCMAKE_BUILD_TYPE=Release
```

The third guest, and the first 32-bit host. There is no second back end:
`src/rec` emits for the x86 family. The register map's `(:host :i386)`
selects the 32-bit forms (`rec-form`: r/m64 gives r/m32, imm64 gives
imm32), cdecl calls and 7 registers.

| Part | Where |
|---|---|
| the pair: a register as two 32-bit halves, `(:reg g)` the low half and `(:reg (+ 32 g))` the high half | `src/isel/mipsi386.lisp`, "The VR4300: 64-bit registers in two halves" (`vr4300-split`) |
| the fact "high = sign of low", proved per plan; then the high half is `SAR 31` of the new low half, a `(:gpr-then n)` write after the other commits | `vr4300-sext-p`, `gen.lisp` |
| EBP the state; ESI EDI two hot registers; EAX ECX EDX EBX four temporaries (a 64-bit compare holds four values; SETcc writes only these four); no membase | `src/rec/mipsi386m.lisp` |
| the block table: 2^16 slots (1.3 MiB) on IA-32, for a 16 MiB i486; 2^20 on x86-64 | the register map's `:slot-bits`, `src/rec/block.lisp` |
| blocks at aligned KSEG0/KSEG1 RDRAM addresses; COP0 moves, TLB, CACHE and register jumps are outside a block; an instruction that leaves the straight path (an exception, a jump, an interrupt, code written) leaves the block | `src/rec/mips.lisp` (`mips-outside-p`), `src/rec/n64.lisp` (`rec-step`) |
| branches and their delay slots in a block: the condition from the branch's symexec (16 of 16 proved), the next pc selected without a jump (NEG, AND, ADD); a likely branch not taken leaves before its slot | `mips-branch-info` (isel), `rec-emit-branch` |
| loads from RDRAM in a block: the address and a guard (the base sign-extended) as plans; then the test that the address is KSEG0/KSEG1 RDRAM and aligned, a load from guest memory and BSWAP; any other access through the interpreter (7 of 7 loads proved) | `mips-load-info` (isel), `rec-emit-load`, n64.lisp's `rec-mem-read`, `host-mem-base` |
| a device access (not RDRAM) leaves the block before the instruction; the loop steps it | `rec-io-p`, `*rec-unrun*` |
| the run loop: blocks one after another while they fit in the budget (next event, Count = Compare, the limits), else one step | n64.lisp's `cpu-steps`, `rec-run-blocks`; `src/sys/n64/loop.lisp` |
| code written in RDRAM (CPU, PI, SP DMA) drops the blocks that can hold it, per 256-byte line | `src/sys/n64/rdram.lisp`, `rec-code-check` |

**The self-loop.** `J .` or `B .` with a NOP in its delay slot does
nothing until an interrupt. A conditional branch to itself (a register
poll) is stepped once with its slot; when it is taken, the rest of the
budget runs at once in the same way. The run loop runs an even number of its
instructions at once: the budget, so Count, the events and the
instruction count are those of stepping. This is a named recognition of
an instruction pair (as [OPTN64] docs/cpu.md, "Function units": an idle
exit). It is not a peephole: the result is the same state as stepping.

**Deviations from the interpreter.** The RSP runs after a block, not
between its instructions. An MMIO load in a block sees the devices as
they were at the start of the block. Both are also true of [OPTN64].

**Coverage.** The isel covers and proves 19 of 28 integer instructions
(`isel_vr4300i386`): ADDU ADDIU SUB SUBU AND OR XOR NOR ANDI ORI XORI
LUI SLL SRL SLT SLTU SLTIU DSLL32 DSRA32. The emitters take 18 (not SUB:
its overflow trap is the interpreter's). Not covered: SRA SLTI DADDU
DADDIU DSUBU DSLL DSRL DSRA DSRL32 (they need ADC/SBB and SHRD/SHLD
tiles on IA-32). Also proved: the 16 branch conditions and 7 loads (LB
LBU LH LHU LW LD LWU). Stores (SB SH SW SD) are in blocks, but call the
interpreter.

**Tests.** `rec_vr4300_i486`: 40 random programs of 48 instructions
with forward branches, each run whole and then with small budgets, as
i486 code (`-m32 -march=i486`), and a jump to an unaligned address: 81
of 81 end in the interpreter's state. Paper Mario, Mario Party, Ocarina
of Time and Smash Bros., 300 frames, `--deterministic`: the same frame
hashes as the interpreter build. n64-systemtest (and its -extended and
-hacktarux builds), 1500 frames: the same output and frame hashes as
the interpreter build.

**Speed.** FreeBSD/32 builds on the server's CPU, both measured the same
way: 600 frames, no window, real time of the whole run (boot included).
xspe: `kit --no-gpu --deterministic --no-audio --frames 600`; a frame is
a VI field (`*frames*`, `src/sys/n64/vi.lisp`). [OPTN64] (master
75bdb30): its debug shim (`--headless --frames 600`, no pacing) with its
release HLE core, built in `~/.cache/optn64-b`; a frame is one image the
core sends at each VI field (`vi_present`, `core/hle/rcp.s`); frame
skipping is off (`SKIP` 0). The server had other work (load 5): the
times vary by about 4 %.

| Game | xspe rec, ms/frame | [OPTN64], ms/frame | guest instructions in blocks / native / stepped (M) | self-loop (M) |
|---|---|---|---|---|
| Paper Mario | 6.2 | 3.2 | 46.8 / 26.1 / 2.7 | 1077 |
| Mario Party | 1.35 | 2.2 | 51.0 / 28.6 / 4.9 | 1071 |
| Ocarina of Time | 31 | 4.1 | 139.8 / 87.6 / 7.2 | 980 |
| Smash Bros. | 58 | 6.1 | 128.6 / 81.0 / 8.0 | 804 |

Before the branches, loads and batched blocks were in (the same
measure): Paper Mario 13.7, Mario Party 3.7, Ocarina of Time 45.6, Smash
Bros. 60.7 ms/frame. xspe is faster than [OPTN64] in Mario Party only.
The reasons, from `pmcstat -P instructions` (Ocarina of Time):

1. The RDP. xspe's HLE build runs the RSP's microcode (LLE) and
   rasterizes each pixel (`rdp::shade-pixel`, `walk-edges`): about 55 %
   of the host instructions. [OPTN64] runs the display lists in HLE
   (`core/hle/gfx.s`). This is not the CPU's recompiler.
2. The interpreter calls in blocks: stores, 64-bit arithmetic, shifts by
   a register, the multiplier, COP1. With the stepped instructions they
   are about 14 % of the host instructions.

**Comparison with [OPTN64].** The techniques of [OPTN64] docs/cpu.md,
and how xspe describes them:

| Technique | [OPTN64] | xspe |
|---|---|---|
| guest r29/r30 in ESP/EBP | fixed by hand | the regmap's aliases; the choice is free (ESI EDI now) |
| lazy high words: a tag word, `cmove` at each 64-bit use | hand-written invariant; inexact for a 32-bit use of a 64-bit value | the fact "high = sign of low" proved per plan by SAT; exact always |
| per-instruction templates (copy-and-patch) | `tools/mips.spec`, 27 variants per template | plans searched from the semantics and the i486 cost model; one emitter per instruction |
| `alt` templates (`rs = rt`, `rt = 0`) | by hand | static fields in the plan search (`static-p`, `const-range`) |
| fused `lui` + `addiu` / `ori` | `try_fuse` | not yet; a block-level plan of two instructions is describable (the pair's semantics composed) |
| fused prologue / epilogue as PUSH / POP | `try_fuse` | not describable now: PUSH moves ESP, which is a guest register only in [OPTN64]'s map |
| absolute loads at constant KSEG0 addresses | identity map at host 80000000h | not describable: xspe does not own the host's address space (a fixed host address is a host fact, not a machine fact); a load from RDRAM adds guest memory's host address (`host-mem-base`) as the displacement, after a range test |
| function units, block chaining, `jr $ra` lookup inline | yes | branches inside blocks; the run loop runs blocks one after another (no direct jumps between blocks yet) |
| idle `beq $0,$0,.` | ends the slice | the self-loop recognition, named |
| code tracking per 256-byte line | yes (`line_code`) | yes (`*code-lines*`) |
| overflow traps, address errors | not modelled | modelled: those instructions stay in the interpreter |
| x87 FPU | 53-bit control word | ctil's x87 lowering (one rounding); no FPU plans yet |

## The VR4300 on x86-64 (the N64)

Status: not complete. The N64's build for x86-64 has this recompiler by
default (`XSPE_MACHINE_REC mips`); `--interp`, or a build with
`-DXSPE_MACHINE_INTERP=ON`, interprets.

Both hosts share the glue: `src/rec/mips.lisp`, every MIPS model's (the
emitters made from the host's plans for the build's CPU model, blocks with
a branch and its delay slot, loads), and `src/rec/n64.lisp`, the N64's
(where code and RDRAM are, the step entry, the run loop, the code lines and
the self-loop: the section above). On both hosts the blocks link (above, "A
guest through block.lisp's hooks") within the run loop's budget, as
`rec-run-blocks` would run them one after another: a normal end leaves no
instruction to step, no delay slot, no exception or interrupt to take; the
loop runs a self-loop at once and never fills a cell with one. A host's own part is its register map
and the `rec-host-case`s there: a register's offset, a branch's link (one
register or two halves), and n64.lisp's load from RDRAM (its address test
and doubleword read). The two isel pairs share their searches, proofs and
listings (`src/isel/guest-mips.lisp`, `define-mips-rec-host`, by host and
model); each pair gives only how its host holds a guest register: whole
(`mipsx86.lisp`) or as halves (`mipsi386.lisp`).

| Part | Where |
|---|---|
| the pair: a guest register is a host register, 64 bits; the cover finds a 32-bit operation's form and its `MOVSXD`, a condition's `SETcc` | `src/isel/mipsx86.lisp` |
| r9 guest memory (RDRAM at its physical address), r10 the state, r11-r15 the hot registers, the scratch and the XMM registers as the PowerPC's | `src/rec/mipsx86m.lisp` |
| loads from RDRAM: the address is a plan (64 bits); the block tests that it is a sign-extended 32-bit KSEG0 or KSEG1 address in RDRAM, aligned, reads `[membase + offset]` and `BSWAP`s; any other access through the interpreter | `rec-emit-load` |

**Coverage** (`isel_vr4300x86`, every plan proved by SAT): 35 of 39
instructions with one GPR result: ADD ADDI ADDU ADDIU SUB SUBU AND OR XOR
NOR ANDI ORI XORI LUI SRL SRLV SLT SLTU SLTI SLTIU DADD DADDU DADDI DADDIU
DSUB DSUBU DSLL DSRL DSRA DSLL32 DSRL32 DSRA32 DSLLV DSRLV DSRAV. The
emitters take the 29 without an overflow trap (no plan tests one yet). Not
covered: SLL SRA SLLV SRAV. Also proved: the 16 branch conditions and the
7 loads (LB LBU LH LHU LW LD LWU: the address and the value, 14 plans).
Stores, COP0, COP1 and the multiplier call the interpreter. On both hosts an
instruction whose one result goes to r0 and that cannot trap takes no code
when symexec with that field 0 finds it writes nothing (the description's r0
keeps 0): NOP (SLL r0, r0, 0) is native, as are the covered instructions'
forms to r0 (isel's `mips-r0-noop`); in the 3D platform game's 1800
frames 73% of the delay slots are native, 20% before.

**Tests.** `rec_vr4300_x86`: the programs of `rec_vr4300_i486`, drawn from
this pair's covered instructions, as x86-64 code: 81 of 81 end in the
interpreter's state.

**A run.** A 3D platform game, 1800 frames, `--deterministic --no-gpu
--no-audio`, no input (its title and demo), one run of each on a shared
machine: 36.49 frames a second against 16.97 with `--interp` (2.15x);
497.1 G host instructions against 794.4 G, 213.1 G cycles against 402.3 G
(`perf stat`). The recompiled code takes 2 % of the samples; the
interpreter calls in blocks 17 %, the RDP and the RSP's vector unit as
before. The frame hashes are `--interp`'s at 300 and 600 frames, and
differ from 900 on: the RSP runs after a batch of blocks ("Deviations from
the interpreter" above), so its interrupt and what it writes reach the CPU
later. The same blocks with every instruction but the branches called in
the interpreter give the recompiled run's hashes and RSP instruction count
at every point: the native code computes what the interpreter does.

## The R3000A on x86-64 (the PS1)

Status: not complete. The PS1's build for x86-64 has this recompiler by
default (`XSPE_MACHINE_REC mips`, the CPU `r3000a`); `--interp`, or a build
with `-DXSPE_MACHINE_INTERP=ON`, interprets. On IA-32 the PS1 interprets:
the MIPS map there holds the VR4300's registers only
(`cmake/recpairs.cmake`, `XSPE_REC_PAIR_MODELS_mipsi386`).

The glue is the VR4300's, `src/rec/mips.lisp`, for the build's CPU model
(its `:cpu`, `XSPE_MACHINE_CPU`), and the PS1's own part,
`src/rec/ps1.lisp`. A recompiled run is the interpreter's run instruction
for instruction, its time included.

| Part | Where |
|---|---|
| the pair: a guest register (32 bits) in a host register's low half, read as `(wrap 32 (:reg f))` (an alias may hold anything above, the state's slot keeps it zero-extended and the map loads and stores its low word: `:gpr-bits 32`); a result zero-extended | `src/isel/mipsx86.lisp` (`r3000a-x86-view`), `src/rec/mipsx86m.lisp` |
| branches as the VR4300's: the condition into nnpc, the target from the branch's own pc; a delay slot the interpreter runs gets bd 1 and Cause.BT (`bt`) the condition | `mips-branch-info`, `rec-emit-branch`, `rec-emit-one` |
| the load delay: a load's value goes into flight (`ldv` and `ldr`, as the R3000A's load writes them); after the next instruction, native, the block lands it unless that instruction wrote the register (`rec-writes-gpr`, the step's own reading of what an instruction writes); an interpreted next one lands it itself. MFC0 and MFC2 put values in flight too | `rec-land`, `rec-inflight-rt`, `*rec-ld*` |
| loads from RAM: the address a plan, then the test that it is RAM (below C0000000h, the physical address below 800000h: any mirror), aligned (its address error proved to be that test: `mips-rec-load-align-proof`); a load from guest memory at the address AND 1FFFFFh, the host's byte order; the scratchpad and the rest through the interpreter | `mips-load-info`, `rec-emit-load`, ps1.lisp's `rec-mem-read` |
| a device's access (a port, the ROM, an expansion region, KSEG2) leaves the block before the instruction; the loop steps it | `rec-io-p`, `*rec-unrun*` |
| time: each instruction costs what the interpreter's step charges (its fetch through the instruction cache, a RAM load's 6, the multiplier's and GTE's waits); a block's native instructions are charged after they ran, in order, before each instruction the interpreter runs in the block and at its end, so the time is exact wherever it is read | `rec-account`, `rec-step`, sys.ps1's `ps1-cpu-charge` |
| events: a block runs when the most its instructions but the last may cost (7 a fetch, 6 a load, 45 a wait) ends before the next event, so every event falls between two blocks as between the same two steps | `rec-worst`, `rec-run-block` |
| a block starts with no interrupt pending, no DMA burst running, the cache not isolated, no load in flight and no delay slot; an interpreted instruction that makes an interrupt pending (MTC0, RFE) leaves it | `rec-may-run-p`, `rec-step` |
| code written in RAM (the CPU, DMA, the HLE BIOS: every `ram-write`) drops the blocks that can hold it, per 256-byte line; a block's store into one leaves it | `src/sys/ps1/sched.lisp` (`code-write`), `rec-code-check` |
| blocks link (above, "A guest through block.lisp's hooks") within the cycles before the next event, less one, each block counted at the most all its instructions may cost (`rec-chain-cost`); the exit tests what a normal end may leave otherwise than a block's start asks: a load in flight (the last instruction a load) and SR.IsC (an interpreted MTC0); the run's cycles are charged block after block, found by their cells, and an interpreted instruction gets its place in the run | `rec-emit-link-guard`, `rec-account`, `rec-run-block` |

**Coverage** (`isel_r3000ax86`, every plan proved by SAT): 23 of 24
instructions with one GPR result: ADD ADDI ADDU ADDIU SUB SUBU AND OR XOR
NOR ANDI ORI XORI LUI SLL SRL SRA SLLV SRLV SLT SLTU SLTI SLTIU; not
covered: SRAV. The emitters take the 20 without an overflow trap, and the
21 that cannot trap (SRAV too) take no code in their forms to r0
(`mips-r0-noop`, as the VR4300's: NOP is native). Also proved: the 8 branch conditions (J and JAL
need none) and 5 loads (LB LBU LH LHU LW: the address, the value in
flight and the address error). Natively, 35 of the 58 instructions of the
CPU; stores, LWL and LWR, JR and JALR (outside a block), SYSCALL and
BREAK, the multiplier, COP0 and the GTE call the interpreter.

**Tests.** `rec_r3000a_ps1` (a PS1 build): random programs of 48
instructions (the covered ones, loads from RAM and the scratchpad, I_STAT,
stores, LWL and LWR, the multiplier, overflows and address errors into an
exception handler, forward branches), each run for 6000 instructions on
the machine with its events, cached and uncached, and a loop that rewrites
its own code, and one whose loop rewrites a block that a block of the next
line goes on into: the recompiled machine ends in the interpreted machine's
state, time and cache tags.

## The Allegrex on x86-64 (the PSP)

Status: not complete. The PSP's build for x86-64 has this recompiler by
default (`XSPE_MACHINE_REC mips`, the CPU `allegrex`); `--interp`, or a
build with `-DXSPE_MACHINE_INTERP=ON`, interprets. On IA-32 the PSP
interprets (the MIPS map there holds the VR4300's registers only).

The glue is the R3000A's, `src/rec/mips.lisp`, and the PSP's own part is
`src/rec/psp.lisp`. The PSP's time is its instructions (`src/sys/psp`'s
`cpu.lisp`), so a block runs only where it fits in what is left of the
run's slice, and a recompiled run is the interpreted one instruction for
instruction.

| Part | Where |
|---|---|
| the pair: the R3000A's terms (a guest register in a host register's low half, a result zero-extended) without a load delay: a load's value goes to its register | `src/isel/mipsx86.lisp` (`define-mips-rec-host :x86 :allegrex`), `src/rec/mipsx86m.lisp` |
| branches as the R3000A's; a delay slot the interpreter runs gets bd and jmp the condition and slotk the taken branch's kind (1 a jump, 2 a conditional branch), as the branch's step leaves them (`alx-slot-post`); a native slot after a taken branch leaves slota its target. A branch whose slot holds a branch or a jump ends the block before it (the Allegrex's rules for it are the interpreter's) | `rec-emit-one`, `rec-block-end-pc`, `rec-mips-model-if` |
| loads from RAM: the address a plan, aligned, its physical address (AND 1FFFFFFFh: any segment, any mirror) in RAM (08000000h to 0A000000h), a load from guest memory there; VRAM, the scratchpad and a bus error through the interpreter in the block | `mips-load-info`, psp.lisp's `rec-mem-read` |
| a block starts from RAM through the segments 00000000h and 80000000h, outside a delay slot (bd, slotk) and with no FPU compare's hazard counting (fcch: the step counts it, a native instruction does not); an interpreted compare leaves the block | `rec-phys`, `rec-may-run-p`, `rec-step` |
| the run's slice (up to the next vblank): a block runs only when its length fits in what is left, so the vblank and the HLE's calls come between the same two instructions | `sys.psp::cpu-steps` (cpu.lisp, redefined by psp.lisp) |
| code written in RAM (a store of the CPU, an HLE call's: `hle-write`) drops the blocks that can hold it, per 256-byte line; a block's store into one leaves it | `src/sys/psp/bus.lisp` (`code-write`), `rec-code-check` |
| blocks link (above, "A guest through block.lisp's hooks") within what is left of the slice: a normal end leaves no delay slot, no hazard and no store into code (an instruction that would leaves) | `sys.psp::cpu-steps` |

**Coverage** (`isel_allegrexx86`, every plan proved by SAT): 36 of 39
instructions with one GPR result: ADD ADDI ADDU ADDIU SUB SUBU AND OR XOR
NOR ANDI ORI XORI LUI SLL SRL SRA SLLV SRLV SLT SLTU SLTI SLTIU MOVN MOVZ
CLO CLZ MAX MIN SEB SEH WSBH WSBW ROR EXT INS; not covered: SRAV, BITREV,
RORV (IA-32's search has SRAV and RORV, with CL: `isel_alxi386`). The
emitters take the 33 without an overflow trap, and those that cannot trap
take no code in their forms to r0 (`mips-r0-noop`). Also proved: the 16
branch conditions (likely ones and those that link; J and JAL need none)
and 5 loads (LB LBU LH LHU LW: the address, the value and the address
error). Natively, 56 of the CPU's 99 instructions; stores, LWL and LWR,
JR and JALR (outside a block), SYSCALL and BREAK, the multiplier, the FPU,
the VFPU and COP0 call the interpreter.

**Tests.** `rec_allegrex_psp` (a PSP build): random programs of 48
instructions (the covered ones, loads from RAM, VRAM and the scratchpad,
aligned and not, stores, LWL and LWR, the multiplier with MADD, CLZ, SEB,
SEH, MTC1 and C.EQ.S, overflows, forward branches and jumps, likely ones
too), each run for 6000 instructions or to its first exception by the
machine's `cpu-steps`, a loop that rewrites its own code, and one whose loop
rewrites a block that a block of the next line goes on into: the
recompiled machine ends in the interpreted machine's state (slotk, slota
and fcch included). The pspautotests programs (`psp_auto_*`) run
recompiled.

## The RSP on x86-64 (the N64)

Status: not complete. The N64's build for x86-64 recompiles its second
MIPS, the RSP's scalar unit (the model `rsp`), beside the VR4300 (`--interp`
interprets both); IA-32 has no register map of it, and runs it in the
interpreter.

The RSP is the machine's second MIPS guest on x86-64: its map is
`src/rec/n64x86m.lisp`'s `:rsp`, its glue `src/rec/n64x86.lisp` (a
machine's own guest on one host: `src/rec/files.cmake`). Its emitters and
its branches with their delay slots come from the macros the CPU's glue
is made of (`src/rec/mips.lisp`: `define-mips-emitters`,
`define-mips-block-glue`, each guest's functions named from its prefix);
its plans from the shared MIPS searches (`src/isel/guest-mips.lisp`) on
its own pair, `(define-mips-rec-host :x86 :rsp ...)`.

| Part | Where |
|---|---|
| the pair: a 32-bit register in a host register's low half, as the R3000A's: every plan reads its registers as their low 32 bits and writes its result zero-extended, proved on the host register's 64 bits | `src/isel/mipsx86.lisp` |
| loads and stores of DMEM: symexec gives them as byte accesses at 0400_0000h + ((A + k) AND FFFh); the window offset A and the value (or the stored register) are plans. A block tests that the bytes do not wrap at DMEM's end, then makes one access at guest memory + 0400_0000h + A and swaps its bytes; one that wraps goes to the interpreter | "Windows" in `guest-mips.lisp`, `rsp-rec-emit-window` |
| its code is IMEM, which DMA and the CPU rewrite: blocks are kept by their words (`lcode.lisp`, one instance of 4 KiB), and every write into IMEM is told to the table (a DMA, the CPU's stores, the reset, the boot) | `rsp-imem-written` (`src/sys/n64/sp.lisp`), `rsp-rec-translate` |
| a 12-bit pc: targets, links and npc cut to FFCh, as the step's `rsp-step-post` cuts them; a block may wrap past IMEM's end | `*rec-pc-mask*` (`emit.lisp`), `define-mips-block-glue`'s `:mask` |
| COP0 (the SP's and DP's registers), BREAK and the vector unit run in a block through the interpreter, each instruction its own entry, its word decoded when the block was translated; the entry leaves the block on a stop request (BREAK, a halt), on a jump or a branch begun, or on a write that reached a block's code | `rsp-rec-step/NAME`, `mips-insn-step` (`src/isa/mips/exec.lisp`) |
| the run: blocks one after another while one starts at the pc (remembered where none does), outside a delay slot, and fits in what is left of the RSP's budget (one RCP cycle an instruction), so blocks run the same instructions in the same cycles as steps; else one step. Not while the graphics HLE watches the boot | `rsp-rec-steps`, `rsp-block-steps` (`sp.lisp`, `rsp-run-cycles`) |

**Coverage** (`isel_rspx86`, every plan proved by SAT): the 24
instructions with one GPR result: ADD ADDI ADDU ADDIU SUB SUBU AND OR XOR
NOR ANDI ORI XORI LUI SLL SRL SRA SLLV SRLV SRAV SLT SLTU SLTI SLTIU (SRAV
through SARX, a BMI2 host's); the 8 conditions of BEQ BNE BLEZ BGTZ BLTZ BGEZ BLTZAL BGEZAL (J and
JAL always taken); the 9 DMEM accesses LB LBU LH LHU LW LWU SB SH SW (their
offset and value, 18 plans). JR and JALR, whose target is a register,
are stepped with their delay slots. The vector unit (COP2, LWC2, SWC2)
and COP0 call the interpreter.

**On the RSP's thread.** In a run on host threads the RSP's blocks are
translated and run on its own thread (`src/sys/n64/rspthr.lisp`) while
the CPU's thread does the VR4300's, in one code region: a translation of
either takes the translation lock, and every block is dropped only while
the RSP's thread is out of its window (the N64's `rec-stop-world` is
`rsp-sync`). A block that does not fit on the RSP's thread drops nothing
there: it asks the CPU's thread (`*rec-room-wanted*`), which drops them at
its next step, and the RSP steps until then. Its fetch reads IMEM where
it is, never through the CPU's bus, whose `rsp-sync` would wait for the
RSP's own window.

**Tests.** `rec_rsp_x86`: 32 random programs of 48 instructions in IMEM
(the covered instructions, the DMEM accesses at offsets that often wrap,
forward branches, and interpreter calls: SRAV, MFC0, MTC0 and the vector
unit's VADD, VMUDH, MTC2, MFC2, LQV, SQV), half of them wrapping past
IMEM's end, each run whole and then with small budgets, twice over, each
program written over the last (its blocks then found by their words), as
x86-64 code: 128 of 128 end in the interpreter's state (the registers, pc,
npc, nnpc, the vector unit's registers, COP0 and DMEM); 749 blocks, 1361
found again by their words, 8813 instructions native and 868 interpreter
calls, 408 of 680 delay slots native. `lower_n64_rsprec`: an RSP program
(a loop, a store, a DMA, an RDP list, BREAK) beside a VR4300 loop from
RDRAM, both recompiled, the code region cut to 2 KiB so that the two drop
each other's blocks: the RSP interpreted in step, its blocks in step and
its blocks on its thread a hundred times end in the same state, the
blocks run there and every block is dropped on the way.

**A run.** The 3D platform game of the VR4300's section, 1800 frames,
`--deterministic --no-gpu --no-audio`: the frame hashes at every 300
frames and the CPU's and the RSP's instruction counts are the interpreted
RSP's; 867.7 M of the RSP's 951.3 M instructions run in 94.7 M blocks,
348.8 M of them natively; the rest of a block is the vector unit's,
through the interpreter. Without `--deterministic` (the RSP on its own
thread, its blocks there) the run ends as well, 361.2 M of the RSP's
instructions native. Its speed, measured before the RSP's thread and in
the order interpreted RSP, recompiled, recompiled, interpreted, on a
shared machine: 79.07 frames a second against 71.55 (+10.5%), 118.9 G
host cycles against 131.4 G (-9.5%), 473.7 G host instructions against
479.6 G (-1.2%).

## The Gekko (the GameCube)

The GameCube's default build has the PowerPC's recompiler, the pair
`ppcx86` with its plans searched for the build's model, `gekko` (a 32-bit
PowerPC 750: no load or store has a plan, every access going through the
machine's bus behind the BATs, and no floating-point instruction, which
writes the paired singles too). Its loop (`src/sys/gc/loop.lisp`) counts
time a fixed number of cycles an instruction (`--cpi`) and runs its events
and takes its interrupts between instructions, so it runs a block
(`cpu-block`, `src/rec/ppc.lisp`, on x86-64 and IA-32 alike) only when no
event comes due before its last
instruction; the cycles of the instructions before an interpreted one are
passed before it runs (it may read the time base, or a device whose state
follows the clock), the rest after the block. An interpreted load lets the
block go on only while no event comes due and no interrupt is to be taken;
any other interpreted instruction leaves the block after it, and the blocks
do not link. A block holds code only where the fetch is translated as the
IPL leaves the BATs (MEM1 at 80000000h and C0000000h: an effective
address whose physical one is its low 30 bits), so a block keyed by its
effective address holds the same code under any BATs that map it so; it
ends at a 128 KiB boundary (`:stop-p`, `guest.lisp`). A store to a line of
MEM1 a block was read from drops the blocks at both its effective addresses
before the next one runs, and so does a GX copy over it (`gx-copied`), the
one a GPU host keeps in its images too. A run is the same recompiled and
interpreted (`gc_rec_same`).

## The R5900 on x86-64 (the PS2)

Status: not complete. The PS2's build for x86-64 has this recompiler by
default (`XSPE_MACHINE_REC mips`, the CPU `r5900`, the EE's core);
`--interp`, or a build with `-DXSPE_MACHINE_INTERP=ON`, interprets. On
IA-32 the PS2 interprets (the MIPS map there holds the VR4300's registers
only). The IOP's R3000A, the vector units and the GS stay interpreted.

The glue is the other MIPS models', `src/rec/mips.lisp`, and the PS2's own
part is `src/rec/ps2.lisp`. The EE's time is its instructions (a slice of
them at a fixed cost each, `src/sys/ps2/run.lisp`), so a block runs only
where it fits in what is left of the slice, and a recompiled run is the
interpreted one instruction for instruction.

| Part | Where |
|---|---|
| the pair: the VR4300's terms, a GPR's low 64 bits a host register; the high 64 (`gprhi`) are never read or written natively: the multimedia instructions that use them, LQ and SQ call the interpreter (PLZCW, of the low 64 bits only, is native) | `src/isel/mipsx86.lisp` (`define-mips-rec-host :x86 :r5900`), `src/rec/mipsx86m.lisp` |
| branches as the VR4300's; a delay slot the interpreter runs gets bd the condition (the step leaves bd jmp: `rec-mips-bd-jmp-if`) | `rec-emit-one` |
| loads from RAM: the address a plan, aligned, through the segments 00000000h and 20000000h (bits 31, 30 and 28 clear: any of RAM's mirrors there), a load from guest memory at the address AND 1FFFFFFh; the scratchpad, the registers and the other segments through the interpreter in the block | `mips-load-info`, ps2.lisp's `rec-mem-read` |
| a block starts from RAM through 00000000h or kseg0, outside a delay slot, with no VU0 program waiting (VCALLMS: the next read of the bus runs it); an interpreted instruction that starts one leaves the block | `rec-phys`, `rec-may-run-p`, `rec-step` |
| the clock in a slice: the step counts each instruction in `mips-retired`, which the machine's clock reads in the middle of a slice (a timer's register, COP0's Count); before each instruction the interpreter runs in a block, and at its end, the count is the run's start's plus the instructions the run ran before it, which the block hands the step (`rec-step-pos-p`) | `rec-step`, `sys.ps2::cpu-steps` |
| the slice: a block runs only when its length fits in what is left, so the events, interrupts and the IOP come between the same two instructions | `sys.ps2::cpu-steps` (run.lisp, redefined by ps2.lisp) |
| blocks link (above, "A guest through block.lisp's hooks") within what is left of the slice: a normal end leaves no delay slot, no VU0 program waiting and no store into code (an instruction that would leaves) | `sys.ps2::cpu-steps` |
| code written in RAM drops the blocks that can hold it, per 256-byte line: every writer of guest memory in `sys.ps2` (its `mem-write`, `guest-move`, `guest-zero`, `iso-read-raw`, which shadow core's and lib's: the EE's stores, DMA, the IPU, the SIF, the IOP's modules, the kernel's calls, the disc); a block's store into one leaves it | `src/sys/ps2/mem.lisp` (`code-write`), `rec-code-check` |

**Coverage** (`isel_r5900x86`, every plan proved by SAT): 38 of 42
instructions with one GPR result: ADD ADDI ADDU ADDIU SUB SUBU AND OR XOR
NOR ANDI ORI XORI LUI SRL SRLV SLT SLTU SLTI SLTIU DADD DADDU DADDI DADDIU
DSUB DSUBU DSLL DSRL DSRA DSLL32 DSRL32 DSRA32 DSLLV DSRLV DSRAV MOVN MOVZ
PLZCW; not covered: SLL, SRA, SLLV, SRAV (as the VR4300's). The
emitters take the 32 without an overflow trap, and those that cannot trap
take no code in their forms to r0 (`mips-r0-noop`). Also proved: the 16
branch conditions (likely ones and those that link; J and JAL need none;
BC1FL and BC1TL not covered) and 7 loads (LB LBU LH LHU LW LWU LD: the
address, the value and the address error). Natively, 57 of the CPU's 125
instructions; stores, LWL LWR LDL LDR, LQ and SQ, JR and JALR (outside a
block), SYSCALL and BREAK, the multipliers, the other multimedia instructions,
the FPU, COP0 and VU0's macro mode call the interpreter.

**Tests.** `rec_r5900_ps2` (a PS2 build): random programs of 48
instructions (the covered ones, loads from RAM, its uncached mirror, the
scratchpad and RAM through 30000000h, aligned and not, stores, LWL LWR LDL
LDR, LQ and SQ, the two multipliers, PADDW PCPYLD PCPYUD, MTSA and MFSA,
MFC0 of Count (the clock read in the middle of a slice), overflows,
forward branches and jumps, likely ones too), each run for 6000
instructions or to its first exception by the machine's `cpu-steps`, a
loop that rewrites its own code, an address error in the delay slot of a
branch not taken, then taken, and a loop that rewrites a block that a block
of the next line goes on into: the recompiled machine ends in the
interpreted machine's state (the high halves, the second pipeline's HI
and LO, SA, bd and the instructions retired included).

## The PPU on IA-32 (the PS3 on MS-DOS)

Status: not complete. The PS3's DOS build with `-DXSPE_MACHINE_INTERP=OFF`
(docs/run.md, "The PS3 on MS-DOS") recompiles the PPU onto IA-32 (and the
SPUs: "The SPU" above). The integer core is native; the rest runs in the
interpreter, called from the block.

| Part | Where |
|---|---|
| the pair: a register as two 32-bit halves, as the VR4300's (`(:reg g)`, `(:reg (+ 32 g))`, `(:gpr-then n)`); CR, XER, LR, CTR as 32-bit words; each variant proved with the halves put back together | `src/isel/ppci386.lisp` (`ppu-i386-split`, `prove-ppu-i386`) |
| a one-bit field a write tests (CMP's L) given 0 and 1, a variant each | `ppu-i386-choices` |
| the plans, searched once per build | `cmake/kit.cmake`, `gen/ppci386pl.lisp` |
| npc, LR and CTR taken as 32-bit (the PS3's effective addresses are 32 bits): a plan writes their low word | `ppci386.lisp`, `*ppu-i386-addr-slots*` |
| a static choice inside a write (BO's bits, MFSPR's SPR) split into guarded variants | `ppu-i386-choices` |
| EBP the state; EAX ECX EDX EBX ESI EDI temporaries, ESI EDI also hot halves in a block whose instructions need four temporaries or fewer (the SPU's map shares them); 2^16 table slots | `src/rec/ppci386m.lisp`, `emit.lisp` (`rec-choose-hot`) |
| SETcc into a register without a byte form (ESI, EDI) through EAX; a shift by CL (`:fixed`); MUL's and IMUL's EDX | `emit.lisp` (`rec-setcc`, `rec-fixed-form`, `rec-mul-high`) |
| guest memory: `[address + host-mem-base]`, one displacement (DOS: the window's 40000000h; 0 for the regions, guest = host) | `emit.lisp`, `rec-x86-mem` |
| blocks link (`:chain t`): a normal exit jumps through its cell to the next block; on IA-32 the chain record stays the block's third argument and a link pops the frame and jumps (the caller's arguments are the next block's) | `src/rec/ppci386.lisp`, `emit.lisp` (`rec-emit-link`, `rec-chain-arg`), `tools/ctil/resolute/dos/dos.c` (`host_code_run_chain`) |

Covered (96 instructions, 220 variants proved): add, addi, addis, subf,
neg, the logical forms and their immediates, andi., andis., extsb,
extsh, extsw, rlwinm, rlwnm, rlwimi, cmp, cmpi, cmpl, cmpli, crand, cror,
crxor, mcrf, the loads and stores of bytes, halfwords, words and
doublewords (with update, indexed, byte-reversed), b, bc (CTR's
decrement), bclr, bcctr and their link forms, the record forms (Rc = 1),
the carries of 32-bit sums (addc, adde, addic, subfc, subfe, subfic,
addze, addme, subfze, subfme) and srawi, mullw, mulhw, mulhwu, slw, srw,
mfspr and mtspr of LR and CTR. Not yet: addic. (7 temporaries), sraw,
the 64-bit products, quotients and shifts (mulld, mulhd, divw, sld, srd,
srad, sradi), mfspr and mtspr of XER (its high word), mfcr and mtcrf,
the FPU and VMX (cmpi with L = 1 too). In 86Box (`dos86.py --machine p2
--fs`), recompiled, `cpu/basic`, `ppu_integer_arithmetic`,
`ppu_integer_compare`, `ppu_integer_logical`, `ppu_integer_rotate` and
`ppu_integer_shift` give their `.expected` byte for byte;
`ppu_integer_arithmetic` runs 69644069 of 83428040 instructions in blocks
natively, and its blocks entered from the run loop go from 14467523 to
1777288 with the links (16.3 s to 8.2 s). The SPU's blocks do not link on
IA-32 yet: a local table's cells (their epochs and page stamps,
`rec-emit-link`'s `*rec-cell-per-inst*` way) have no IA-32 code.

## A64 (the Switch and the Switch 2)

Status: not complete. The Switch's and the Switch 2's builds in hle and mle
have this recompiler by default (`XSPE_MACHINE_REC a64` in their
`machine.cmake`); `--interp`, or a build with `-DXSPE_MACHINE_INTERP=ON`,
interprets. The Switch's lle runs the a57 model (EL0 to EL3, the MMU,
interrupts between two instructions), which it does not translate: that
mode names no recompiler, and a build of that model with the pair is
refused.

The fifth guest: A64 at EL0 (`src/isa/a64`, the models el0 and a78c), the
pair `src/isel/a64x86.lisp` (the generic front, as the SPU's) and
`src/rec/a64x86m.lisp`, `a64x86.lisp` (the map and the glue). The glue is
the PowerPC's (`define-rec-guest`: one instruction set of words, blocks
keyed by their address, linked, translated by one host thread at a time and
run by Horizon's threads on host threads), with:

| Part | Where |
|---|---|
| memory: the wide space (`defmem :space 39`). A block takes its base as membase (`host-code-run-wide`, `host-code-run-chain-wide`: the unix resolute's reservation, refused on a host of soft aliases), and a plan's `(:smem form)` is the form on `[membase + address]`, the address masked by the plan as the interpreter masks it | `define-rec-wide-space` (space.lisp) |
| a native store calls no write hook: the wide space's is DEFMEM's, which does nothing | `rec-space-store-check` |
| a state slot narrower than its storage (NZCV's 4 bits, a byte of the state) read with MOVZX, written at its storage's width with its bits above the slot cleared in place, as the interpreter keeps them | `rec-state-in`, `rec-state-out` (emit.lisp) |
| the run: Horizon's `os-run` (src/sys/horizon/kernel/thread.lisp: a thread's code up to an exception, a jump to 0 or the slice's budget) runs blocks, after it drops them all when code went (`os-code-gone`: ldr:ro's unload); a build without the kernel (the services switch off) is refused, as nothing would run them | `define-os-run`, `rec-run`, `rec-drop-stale` |
| an SVC (Horizon's, or the nn hooks' trap) is an interpreter call that raises `:syscall`: its block leaves with it counted and the pc on it, as `a64-run` leaves it, and the kernel answers it between two runs | `a64-step-body` |
| a block ends at an instruction that may write the next pc or always raises (SVC, BRK, HLT, UDF); one that raises for some of its fields (an undefined shift) ends none, and leaves its block when it does | `a64-ends-block-p` |
| a run goes on through links unless a linked block could hold the stop: none can hold 0, where no block is entered | `rec-chain-room` |

Guest code is assumed not to change once run, as the PowerPC's: on the
console a program's code pages are not writable. ldr:ro's modules come and
go at run time (src/sys/horizon/service/ldr.lisp): a loaded NRO needs
nothing, as its blocks are translated at their first run, by address; an
unload calls the kernel's `os-code-gone`, which the recompiler defines to
mark its blocks stale, and the next `os-run` drops every block (the other
host threads stopped, as `rec-room` drops them) before it runs one. A drop
of every block, not of the range: the exits' cells link blocks by address,
so a cell into the range would run the old code. A JIT's code memory
(CreateCodeMemory) does not call it yet.

**Coverage** (`isel_a64x86`, every plan proved by SAT): the instructions of
the groups of `*a64-x86-groups*` (src/isel/a64x86.lisp). The search of
every A64 instruction does not end: `adds-addsub-ext-32`'s fills ctil's
cons container (`CTIL_MAX_CONS`, 2^25), so the recompiler takes plans for
the groups whose search ends and proves.

| Group | Instructions |
|---|---|
| sample (isel_a64x86's before the recompiler) | LDR (64, unsigned offset and post-indexed), LDRB, LDRSW, STR (64 and 32), STRB, ADD (immediate, 64), ORR (shifted register, 64), MOVZ and MOVK (64), ANDS (shifted register, 64), CBZ (64), TBZ, B, B.cond, CSEL (64): 17 instructions, 37 variants |
| integer | ADD, ADDS, SUB, SUBS (immediate; shifted register; extended register, but ADDS-32 and SUBS), AND, ANDS-32, ORR-32, EOR, BIC, BICS, ORN, EON (shifted register), MOVZ-32, MOVN, MOVK-32, BFM-32, EXTR, SDIV, UDIV, LSLV, LSRV, ASRV, RORV, ADC, ADCS, SBC, SBCS, CLS, CLZ, RBIT, REV-64, REV16, REV32, CSEL-32, CSINC, CSINV, CSNEG, CCMP, CCMN (register and immediate), ADR, ADRP: 88 instructions; the 64-bit sums of a shifted register proved at 20 times the prover's budget |
| loads and stores | LDR, LDRB, LDRH, LDRSB, LDRSH, LDRSW in every addressing form (unsigned, unscaled and register offsets, pre and post-indexed, the literal), STR, STRB, STRH but of a register's offset, LDP, LDPSW, LDNP, PRFM: 71 instructions |
| branches | BR, BLR, RET, BL, CBZ-32, CBNZ, TBNZ: 8 instructions |
| Advanced SIMD, the integer forms (`src/isa/a64/vint.lisp`: the maps of whole registers' elements, `a64-vmap`) | ADD and SUB (scalar and vector), MUL, MLA and MLS (halfwords and words), URHADD, SMAX, SMIN, UMAX, UMIN, SABD, UABD, SABA, UABA, ADDP (scalar), SADDLP, UADDLP, SADALP, UADALP, ADDV, UADDLV, ABS (vector), NEG, CLZ, CNT, NOT, REV16, REV32, REV64, AND, BIC, ORR, ORN, EOR, BSL, BIT, BIF, CMGT, CMGE, CMHI, CMHS, CMEQ, CMTST (register) and CMGT, CMGE, CMEQ, CMLE, CMLT (zero), each scalar and vector: 62 instructions (SABA and UABA proved at 20 times the prover's budget), both arrangements where the instruction has them: a lane map the x86 lane tiles take, the 64-bit arrangement the whole register's map cut to its low half |

Not yet, each searched alone: the products (MADD, MSUB, SMADDL ...
UMULH: their general variant is unknown to the prover at its budget, and
MADD-64's and SMULH's proofs at 20 times it run out of memory), the
logical immediates and UBFM-32, SBFM-32 (a variant the prover does not
support), UBFM-64, SBFM-64, BFM-64 and REV-32 (no covering), ADDS-32 and SUBS of an extended register (their
search fills ctil's cons container), the stores of a register's offset
(no covering), STP and STNP (two stores: the front refuses an instruction
whose second store would hide the first). A plan proved against an effect
that is not the instruction's fails its samples, which run the semantics:
`isel_a64x86` names every variant that fails one.

Of Advanced SIMD's integer forms, not yet, each searched alone and with no
covering: the halving sums and differences (SHADD, UHADD, SRHADD, SHSUB,
UHSUB), PMUL, CLS, RBIT, URECPE, URSQRTE, the scalar ABS, the pairwise forms
of a vector (ADDP, SMAXP ... UMINP), the across-lanes forms but ADDV and
UADDLV (SADDLV, SMAXV ... UMINV), and the saturating forms (SQADD ...
SQRDMULH, SQABS, SQNEG: FPSR.QC is set inside the lane); the shifts, the
widening and narrowing forms, the permutes and the floats were not searched.

**Tests.** `rec_a64_x86`: 40 random programs of 48 instructions with
forward branches, each run whole, again through the cells its first run
filled, and with small budgets, as x86-64 code: every run ends in the
interpreter's state (X0-X30, the SP, V0-V31, NZCV, FPSR, the data) with as
many instructions counted, a whole run's all in blocks; V0-V31 start with
random halves, and an Advanced SIMD form's arrangement is drawn until a
variant of its plan takes it; a thread's return to 0 stops `os-run` there, recompiled and
interpreted; other code written where a block ran runs its old block until
`os-code-gone` says the code went, then its own; eight shifted sums and a
BRK are one block; calls and returns through registers (BLR, BL, RET, BR)
end as the interpreter's, whole, linked and one instruction at a time.

## Next

* branches ending blocks natively (b, bl, blr, bctr; bc needs flags as tile
  operands: CMP/TEST then CMOVcc/Jcc), and then block chaining without the
  run loop;
* instructions with several results (update forms, CR0 with `rc = 1`,
  XER.CA), compares into CR fields;
* rotates and masks, shifts, high multiplies, divisions (isel.md);
* writing back only the aliases an interpreted instruction reads;
* invalidation on guest code writes (`icbi`, stores into translated pages);
* the vector aliases (`xmm8`–`xmm15`) for FPR/VMX plans.
