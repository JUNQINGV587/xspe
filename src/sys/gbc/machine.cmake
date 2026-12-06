# SPDX-License-Identifier: GPL-3.0-or-later
# Nintendo Game Boy Color (src/sys/gbc/README.md): the Game Boy's machine (src/sys/gb, loaded first,
# XSPE_MACHINE_BASE) with the Color's model (model.lisp, XSPE_GB_MODEL) and its own hardware here (files.cmake):
# the speed switch, VRAM's and work RAM's banks, the palettes, HDMA and the line with its attributes. The SM83 runs
# in its interpreter; the binary's entry is the Game Boy's, which reads the model.
set(XSPE_GUESTS sm83)
set(XSPE_MACHINE_MODES hle mle lle)
set(XSPE_MACHINE_CPU sm83)
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MACHINE_BASE dev/psg sys/gb)
set(XSPE_GB_MODEL ${CMAKE_CURRENT_LIST_DIR}/model.lisp)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/../gb/show.lisp ${CMAKE_CURRENT_LIST_DIR}/../gb/main.lisp)
