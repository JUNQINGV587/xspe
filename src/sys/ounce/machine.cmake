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
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MACHINE_BASE sys/horizon)
set(XSPE_HORIZON_PARAMS ${CMAKE_CURRENT_LIST_DIR}/params.lisp)
# the modes (cmake/switch.cmake): mle runs a program on Horizon's kernel and
# SwIPC services as xspe answers them; hle adds the nn hooks of a game's SDK
# functions on those. hle stays the default. No lle: xspe has no description
# of the T239 and no boot chain to run on it.
set(XSPE_MACHINE_MODES hle mle)
# the main CPU's model, which a window's title names after the machine
# (cmake/switch.cmake): the Switch's for now (above)
set(XSPE_MACHINE_CPU a57)
# the kernel, IPC, the services and the file system (src/sys/horizon/kernel)
# in mle and hle; the nn hooks (src/sys/horizon/nn) on them in hle
set(XSPE_MACHINE_AREAS sys/horizon/kernel sys/horizon/nn)
set(XSPE_MACHINE_SERVICE_AREAS sys/horizon/kernel)
set(XSPE_MACHINE_HLE_AREAS sys/horizon/nn)
# the kernel's threads on host threads, unless a run is --deterministic (src/sched)
set(XSPE_THREADS_HOST ON)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
