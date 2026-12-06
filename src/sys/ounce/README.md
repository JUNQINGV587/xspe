<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/ounce: the Nintendo Switch 2

`XSPE_MACHINE=ounce`. Packages `SYS.OUNCE` (the machine) and
`SYS.OUNCE.MAIN` (the binary's entry), on Horizon's shared area
(`SYS.HORIZON`, src/sys/horizon/README.md), which the build loads first
(`XSPE_MACHINE_BASE`) with this machine's parameters (`params.lisp`,
`XSPE_HORIZON_PARAMS`), as the PS5 loads `src/sys/orbis` with its own
(`XSPE_ORBIS_PARAMS`). "Ounce" is the name of the Switch 2 in ScarletNX
([SCARLETNX] `docs/platforms/nx/ounce.md`), the reference for each of its
facts here (docs/refs.md).

This is the first step of the Switch 2's plan: the machine, its build and
its loader. A Switch 2 program loads, relocates and runs on Horizon's
kernel as a Switch program does on `nx`, with the Switch's CPU and GPU
descriptions.

```sh
cmake -S . -B build-ounce -G Ninja -DXSPE_MACHINE=ounce && cmake --build build-ounce
build-ounce/kit --headless --no-gpu game/exefs
```

| File | What |
|---|---|
| `machine.cmake`, `files.cmake` | the guests, the CPU model, the modes and the areas; Horizon's area first (`XSPE_MACHINE_BASE sys/horizon`) with this machine's `params.lisp` (`XSPE_HORIZON_PARAMS`) |
| `params.lisp` | the Switch 2's constants of the shared area (in `SYS.HORIZON`): the ACID's magic at 0x300 and the Switch's at 0x200 refused, an NRR's fields 0x180 bytes further on; the other values are the Switch's for now |
| `package.lisp` | `SYS.OUNCE` and its exports |
| `main.lisp` | the binary's entry, from `src/sys/nx/main.lisp` with no lle mode: an NRO or an ExeFS loaded, then run on the kernel |

## The machine

The modes (`XSPE_MODE`, docs/design.md "HLE, MLE and LLE"):

| Mode | What runs | Areas |
|---|---|---|
| `mle` | a program (a game or homebrew) on Horizon's kernel and SwIPC services as xspe answers them | the `services` switch: src/sys/horizon/kernel |
| `hle` (the default) | as mle, with the nn hooks of the game's SDK functions, commercial games only | the `services` and `hle` switches: src/sys/horizon/nn after the kernel |

There is no `lle` mode: xspe has no description of the T239 and no boot
chain to run on it.

**The guests and the CPU model are the Switch's for now:** `a64`, `sm53`,
`mme` and `maxwell` (the mle and hle builds load the `el0` model, as
`nx`'s do). A window's title names the CPU `a78c`, a name only
(`XSPE_MACHINE_CPU`: `ounce-a78c-hle`). The Switch 2 has a
Cortex-A78C and an Ampere GPU (GA10F) with SM86 shaders and Turing's macro
unit ([SCARLETNX]). Each of those descriptions comes in a later step and
replaces the Switch's in `machine.cmake`. Until then the GPU's methods and
programs are read as the Switch's, which a Switch 2 program does not write,
and nothing of the GPU is shown (the Switch's `gpuvk.lisp` is not loaded).

## The NPDM: which machine a program is for

A Switch 2 ACID has a signature and a key of 0x180 bytes each, where a
Switch ACID's are 0x100 bytes, so its magic "ACID" is at 0x300 of the
ACID, not at 0x200 ([SCARLETNX] `src/nx/loader/ounce.h`; [SWITCHBREW]
"NPDM"). The offset is a parameter (`+acid-magic+`), not a run-time
test: the `ounce` build reads the magic at 0x300 and refuses a Switch
NPDM by name, and the `nx` build reads it at 0x200 and refuses a Switch 2
NPDM by name (src/sys/horizon/loader/npdm.lisp):

```
npdm: refused: the NPDM is a Switch program's (its ACID's magic at 0x200): XSPE_MACHINE=nx runs it
run: the image did not boot (-7)
```

An NPDM with no ACID tells no machine, and each build reads it as its own.
An NRO has no NPDM, so each build loads it.

An NRR has its fields 0x180 bytes further on than a Switch NRR, for the
same reason ([SCARLETNX] `src/nx/hle/services/ldr.c`): `+nrr-header-size+`
and `+nrr-size-at+` in `params.lisp`. No area reads an NRR yet.

The shared kernel's messages start with `nx:` in this build too
(src/sys/horizon/kernel/boot.lisp).

## Tests

`tests/sys/ounce`: `ounce_load` (in every build) loads the NRO and the
ExeFS of `tests/sys/horizon` with this machine's parameters, the ExeFS
with a Switch 2 NPDM (`nxpack npdm2`, its ACID's magic at 0x300), checks
the module table and the relocations, runs each program in the A64
interpreter to its `svc #0x7`, and checks that the Switch's NPDM is
refused. In a build of this machine, `kit_ounce_nro` and `kit_ounce_exefs`
run them in the binary to their exit, and `kit_ounce_nx_refused` checks
the refusal of the Switch's ExeFS by name; a build of `nx` has
`kit_nx_ounce_refused` for the other way (tests/sys/horizon).

## Plan

The Switch 2's plan, after this step: the system's parameters (the 31.25
MHz counter, GetInfo's pool, heap and alias sizes), LSE, the A78C's EL0
model and its features, FP16, nvdrv and the Ampere GPU model, the T239's
GOB and GMMU, the Turing macros, the Switch 2's services (gsv), then SM86
to SPIR-V and the NVN2 hooks.

## The command line

`kit [options] IMAGE`. The options and settings of every machine, what the
command line refuses and what a run says first are in
[docs/run.md](../../../docs/run.md#options-of-every-machine). This page has
the machine's own.

<!-- modes -->
Modes: `hle`, `mle` (the first is the default; `-DXSPE_MODE`).

The machine declares no option of its own.
