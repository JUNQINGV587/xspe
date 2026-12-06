# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo Switch 2 (README.md), "Ounce" in ScarletNX ([SCARLETNX]
# docs/platforms/nx/ounce.md). Its system is Horizon, as the Switch's: the
# shared area (src/sys/horizon: the loader, the kernel, IPC, the services)
# comes first, XSPE_MACHINE_BASE, with this machine's parameters
# (params.lisp, XSPE_HORIZON_PARAMS).
#
# The guests and the CPU model are the Switch's for now (src/sys/nx/
# machine.cmake): the Switch 2's CPU is a Cortex-A78C, its GPU an Ampere
# (GA10F) whose shaders are SM86 and whose macro unit is Turing's. Those
# descriptions (the A78C's EL0 model, the SM86 bodies, the Ampere classes,
# the Turing macros) come in later steps of the plan, each one replacing the
# Switch's here.
set(XSPE_GUESTS a64 sm53 mme maxwell)
# the GPU's model (src/isa/maxwell/model/ga10f.lisp): the Switch 2's Ampere
# (GA10F) on the Switch's host unit and engines, its classes, its QMD 3.0
# and nvdrv's answers for it (Maty's answer to Q5 of the plan: a model of
# src/isa/maxwell), unless the user's -DXSPE_MAXWELL_MODEL says otherwise
if(NOT DEFINED CACHE{XSPE_MAXWELL_MODEL})
    set(XSPE_MAXWELL_MODEL ga10f CACHE STRING "Maxwell GPU model: src/isa/maxwell/model/<model>.lisp (gm20b, ga10f)")
endif()
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MACHINE_BASE sys/horizon)
set(XSPE_HORIZON_PARAMS ${CMAKE_CURRENT_LIST_DIR}/params.lisp)
# the modes (cmake/switch.cmake): mle runs a program on Horizon's kernel and
# SwIPC services as xspe answers them; hle adds the nn hooks of a game's SDK
# functions on those. hle stays the default. No lle: xspe has no description
# of the T239 and no boot chain to run on it.
set(XSPE_MACHINE_MODES hle mle)
# the main CPU's name, which a window's title names after the machine
# (cmake/switch.cmake): a78c, the Switch 2's Cortex-A78C (Maty's answer of
# 2026-12-06 to PR #328). It is a name only: the mle and hle builds load
# the el0 model, as nx's do, until the A78C's EL0 model comes (above)
set(XSPE_MACHINE_CPU a78c)
# the system counter (CNTFRQ_EL0 and CNTPCT_EL0, src/isa/a64/sys.lisp): 31.25
# MHz. The SDK's nn::os::GetSystemTickFrequency returns 31,250,000 as a
# constant and never reads CNTFRQ_EL0 ([SCARLETNX] docs/platforms/nx/
# ounce.md, src/nx/runtime/clock.c, clock_rate). That CNTFRQ_EL0 reads the
# same on the console is a GUESS: no source says what it holds
set(XSPE_A64_CNTFRQ 31250000)
# the kernel, IPC, the services and the file system (src/sys/horizon/kernel)
# in mle and hle; the nn hooks (src/sys/horizon/nn) on them in hle
set(XSPE_MACHINE_AREAS sys/horizon/kernel sys/horizon/nn)
set(XSPE_MACHINE_SERVICE_AREAS sys/horizon/kernel)
set(XSPE_MACHINE_HLE_AREAS sys/horizon/nn)
# the kernel's threads on host threads, unless a run is --deterministic (src/sched)
set(XSPE_THREADS_HOST ON)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
