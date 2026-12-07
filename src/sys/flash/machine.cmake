# SPDX-License-Identifier: GPL-3.0-or-later
# Flash Player (src/sys/flash/README.md): supports both AVM1 (SWF 3..8+)
# and AVM2 (ABC v46.16, SWF 9+). Headless script VM; no vector GPU/display
# list yet.
set(XSPE_GUESTS avm1 avm2)
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MACHINE_MODES hle lle)
set(XSPE_MACHINE_AREAS sys/flash/hle)
set(XSPE_MACHINE_HLE_AREAS sys/flash/hle)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
