# src/isa/i386: IA-32 (32-bit protected mode)

Package `ISA.I386`. IA-32 as a flat 32-bit program sees it: eight 32-bit
registers, EFLAGS, EIP, 32-bit addresses, every segment's base 0 except FS
and GS (the SDM's Vol. 1, 3.4 and Vol. 3A, 3.2.1, not the pinned Vol. 2:
*(unverified)*). It is a description of its own
(its state, its forms, its models) on the machinery of `src/isa/x86`:
`defx86.lisp`'s modes (this is the mode `:i386`), `fp.lisp`'s SSE float
rules and the encoding word. It can be a guest (`guest.lisp`) and a CPU
host (`XSPE_HOST=i386`).

## Why a description of its own

32-bit mode is not a subset of 64-bit mode. Its state is smaller (eight
GPRs of 32 bits: an interpreter or a host on a 32-bit CPU computes in 32
bits, not 64), its encoding differs (no REX: 40H-4FH are INC and DEC; a byte
register 4-7 is AH..BH; mod 00 r/m 101 is an absolute address, not
RIP-relative), its default operand size of the stack and branches is 32,
and some instructions exist only in it (PUSHA, DAA, BOUND, the one-byte INC
and DEC). The forms of the two modes have the same names (`add.r/m32.r32`)
and different semantics (a 32-bit write zero extends into 64 bits in one
and is the whole register in the other), so they live in two packages. The
machinery that is the same is not copied: `defx86-in` makes the forms of
both (src/isa/x86/defx86.lisp, "modes").

## Files

| File | What |
|---|---|
| `package.lisp` | `ISA.I386`; imports the names of src/isa/x86's machinery that a body uses |
| `model.lisp` | `define-i386-model`; the features each form needs (`*i386-page-features*`, with the SDM's sentences) |
| `model/i486.lisp`, `i586.lisp`, `i686.lisp` | the models (`XSPE_I386_MODELS`), their base and optional features, their `-march` |
| `state.lisp` | `i386`: the state, `defregs`, `defexceptions`, `defmem i386 :addr-width 32`, `defcontrol` |
| `defi386.lisp` | the mode `:i386`, its `defx86`, `i386-form-index` (refuses a form the model hasn't) |
| `gen/gp.lisp`, `gen/sse.lisp` | the forms (generated: `sdmgen --mode 32`) |
| `gen/unread.lisp` | `*x86-unread*`: the rows valid in 32-bit mode that are not forms, with why (generated) |
| `bus.lisp` | `XSPE_I386_BUS`: the loads and stores through functions a machine defines again (its memory map) |
| `x87.lisp`, `x87f.lisp` | the x87: src/isa/x86/x87stack.lisp's register stack and helpers and x87forms.lisp's forms defined here (one text with x86-64's), FXSAVE's and FXRSTOR's rows |
| `mmx.lisp` | MMX on the x87's registers, the MMX forms and SSE's on mm |
| `enc.lisp`, `tables.lisp` | `i386-emit`, `i386-emit-mem` (each through `i386-check`: src/isa/x86/encfit.lisp's `x86-unfit-p` with 32-bit mode's room), `i386-no-vvvv` (the recompiler's vvvv, which no form here has), `i386-decode` over `*i386-enc*` and the forms' names |

## The forms

`tools/sdmgen --mode 32` reads the SDM's rows whose "Compat/Leg Mode"
column is Valid (protected mode, [SDM] Vol. 2A, 3.1.1.1), with no REX.W and
no VEX row, and the pseudocode with EIP, ESP and the 32-bit stack, ESI and
EDI, `AddressSize` 32, and every "64-bit mode" condition false
(src/isa/x86/README.md, "How the pseudocode is read"). The overrides of
`tools/sdmgen/sdm32` replace those of `tools/sdmgen/sdm` for the pages
whose override is the 64-bit part: CALL, RET, JMP, PUSHF, POPF, MOVS, STOS,
LODS, SCAS, CMPS (the 32-bit near branches, the 32-bit pushes and pops, the
string instructions at ESI and EDI). Two pages have an override only here:
LAHF and SAHF, whose 32-bit case names the flags in words
(`EFLAGS(SF:ZF:0:AF:0:PF:1:CF)`), written as their bits; IN and OUT, their
case at CPL <= IOPL (the guest keeps no CPL, IOPL or TSS, so the I/O
permission bits and their #GP(0) are not modelled). Their port (DX or an
imm8) is defx86's `port` class: `i386-port-in` and `i386-port-out`
(state.lisp), which a machine defines again; without one the port is
refused by name (`*i386-port-refused*`, the stop `+i386-port+`). INS and
OUTS stay unread. WBINVD: the guest has no caches, so its Operation is the
`Continue` that goes on. The 16-bit near branches and
PUSHF/POPF (66H) stay unread. Regenerate with
`cmake --build build --target i386-regen` (`-DXSPE_REGEN=ON`); the test
`i386_regen` requires identical files.

## Models

`XSPE_I386_MODELS` (cmake/models.cmake, the models facility) names one
model: `i486`, `i586` or `i686` (the default). It is a list in the facility,
but the description is defined under one ISA, `i386`, and its forms and
their table are not per model, so a list of two is refused by name. The old
key `XSPE_I386_MODEL` is read as the list's first entry, with a notice.

`XSPE_I386_FEATURES` adds the optional features the model allows. Each
feature is the SDM's CPUID flag in lower case, or for an instruction with no
flag the processor that introduced it (`model.lisp` quotes the SDM):

| Model | Base | Optional | `-march` |
|---|---|---|---|
| `i486` | `:fpu :i486` (BSWAP, CMPXCHG, XADD, INVD, INVLPG, WBINVD) | | `i486` |
| `i586` | + `:cpuid :cx8 :tsc :msr` (CPUID, CMPXCHG8B, RDTSC, RDMSR/WRMSR) | `:mmx` (implies `:pmc`) | `pentium`, `pentium-mmx` |
| `i686` | + `:cmov :pmc :i686` (CMOVcc, FCMOVcc, FCOMI/FUCOMI, RDPMC, UD2, the multi-byte NOP) | `:mmx :sep :fxsr :sse` (`:sse` implies `:fxsr`) | `pentiumpro`, `pentium2`, `pentium3` |

A form whose features the model lacks is registered (the decoder knows its
bytes) but has no function: the guest raises #UD on it, as the processor
does, and `i386-form-index` refuses to name it at transpile time, so no
emitter of that build can write it (tests `i386_model_*`, `i386_refuse`).

## Coverage and TODO

* x87: the register stack and its arithmetic on 80-bit values are forms
  (src/isa/x86/x87stack.lisp and x87forms.lisp, one text for every x86
  mode, defined here by `x87.lisp` and `x87f.lisp`; written from the FPU
  pages; sdmgen still reads these rows as "MMX and x87 are not modelled"),
  FBLD and FBSTP among them.
  Test `i386_x87diff` runs each against the host's x87. FSIN, FCOS, FSINCOS,
  FPTAN, FPATAN, F2XM1, FYL2X and FYL2XP1, whose pages give a result only
  within an accuracy, are computed in core's `:ext144` (a 128-bit
  significand, `src/core/fwide.lisp`, to about 2^-120) and rounded once in
  RC: the correctly rounded result of the x87's own reduction (the 66-bit
  Pi), which `i386_x87trans` checks against GNU MPFR, evaluated and as C.
  `i386_x87diff` takes their results within one unit in the last place of
  the host's (an Intel core's are not correctly rounded in 1% to 10% of
  them, an AMD core's in 1% to 4%: [X87HOST]) and never draws an operand
  whose result the page leaves undefined; what the pages are silent on is
  an Intel core's (and an AMD core's alike)
  ([X87HOST], `i386_x87edge`): F2XM1 of |x| > 1 gives x, FYL2XP1 of
  x <= -1 gives x, every computed result is inexact. Only a console can say
  whether a Pentium III does the same, and which of the reduction's
  quadrants or octants it rounds by near a multiple of pi/4 (the two agree
  but in the last bit there, and the Intel core follows neither in all
  cases). Open: FNSTENV's instruction and data pointers read 0;
  FISTTP is SSE3's (absent on the Pentium III); MXCSR_MASK of FXSAVE is not
  checked against a Pentium III.
* MMX: `mmx.lisp`, MMn on the x87's registers (state.lisp's view `mm`,
  `:alias (st 0)`; `x86-mmreg`, `x86-set-mmreg`), the MMX forms and SSE's
  forms on mm registers (checked by `i386_x87diff`). CVTPI2PS, CVTPS2PI
  and CVTTPS2PI stay unread.
* The 16-bit near branches, far branches, segment loads: unread.

## The host role

`XSPE_HOST=i386` builds a 32-bit binary (`cmake/i386host.cmake`: `-m32`,
the model's `-march`). Its parts:

* the cost models (`cost.lisp`, `cost/i486.lisp`, `p5.lisp`, `p6.lisp`,
  chosen by `XSPE_I386_MODELS`), from [I486PRM] and [AGNER], the MMX
  forms' classes included. The P5's U/V pairing is an approximation (a
  pairable form has the reciprocal throughput 0.5): the cost machinery has
  no pairs of slots. The P5 and the P6 give their machine ([AGNERMA]: the
  P5's U and V pipes and x87 unit, the P6's five ports, its reorder buffer
  and reservation station), so isel prices a plan as the simulated block of
  its forms there (src/isel/i386.lisp, `i386-plan-cost`): the x87, MMX and
  the integer pipes are resources of their own; the i486 sums the forms'
  prices.
* the host map of guest addresses (core's `host-ea`, `XSPE_HOST_MAP`,
  docs/design.md "Guest addresses on a 32-bit host"); `r4o28` by default.
* the guest memory (`XSPE_HOST_MEM`): `window` (default, 1 GiB, a check
  past its top) or `regions` (256 MiB regions with `MAP_FIXED`). The build
  model's `:mem-size` tells the descriptions how much there is
  (`src/lib/util.lisp`'s staging area).
* no Vulkan: `tools/ctil/resolute/nogpu`, `--no-gpu` runs only.

The C of the IEEE primitives on the x87 (a compiler without SSE2 math: the
i486, i586 and i686 models) gives one IEEE rounding per operation
(`ctilrt.h`, `CTIL_X87`): the precision control at 53 bits, each result
stored at its type, and the products, quotients and fused multiply-adds of
doubles whose result is tiny made in integers. Tests `lower_x87_i486`,
`lower_fltdir_i486` and `lower_fltdiff_i486` run the programs as 32-bit
i486 programs against the golden files of the 64-bit ones. The recompiled
code's own float sequences (the x87's forms as tiles: 80-bit values, the
precision and rounding control, FST to a width, FSCALE) are not described
yet.

## MS-DOS

xspe is to run on MS-DOS on these models (the reference: ~/optn64's
`dos/O64.COM`, a loader that runs a flat 32-bit core in ring 3 with demand
paging, 4 KiB pages, a region table and its own service calls). Ready for
it: the models and their cost models (DOS machines are i486 to P6); the
host map and the window layout of guest memory (one fixed block, no
`mmap`: `XSPE_HOST_MEM=window` is the DOS layout; `regions` is POSIX-only);
no Vulkan (`nogpu`). A DOS resolute must give what `unix.c` gives through
`defhost`: guest memory (the window, from the loader's region table), files
(`host-file-*`, `host-fs-*`), time (`host-real-usec`: the TSC or the PIT),
the console, and an exit hook (O64's `O64_ATEXIT`). Still POSIX-only in the
unix resolute: `mmap`/`mincore` (state save and load), `pthread`
(`XSPE_THREADS_HOST`: a DOS build has it off), signals (`SIGALRM`, `SIGINT`),
`setenv`, `dlopen` of nothing yet. See docs/handoffs/i386.md (local) for the
loader's constraints.
