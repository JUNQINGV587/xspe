# SPDX-License-Identifier: GPL-3.0-or-later
# The DS's 2D engines (src/isa/nds2d): hand-made lines, each label with the
# value worked out by hand, then a frame of every part hashed, evaluated
# (nds2d_line) and lowered (lower_nds2d_line): the same output.
set(nds2d_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(nds2d_line ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/line.lisp ${nds2d_t}/run.lisp)
xspe_lower_test(nds2d_line ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/line.lisp)
# The glue the nds board drives (src/sys/nds/gpu.lisp, with the board's
# stubs of src/sys/nds/boardstub.lisp until branch nds has them): engine A
# and B's lines, the 3D picture as BG0, POWCNT1's screen swap, GXFIFO's
# IRQ, the frame of both screens. Here and not in tests/sys/nds, which is
# the nds branch's.
set(nds2d_board ${XSPE_CORE} ${XSPE_NDSGX} ${XSPE_NDS2D} ${PROJECT_SOURCE_DIR}/src/sys/nds/boardstub.lisp
    ${PROJECT_SOURCE_DIR}/src/sys/nds/gpu.lisp ${nds2d_t}/board.lisp)
xspe_eval_test(nds_gpu_board ${nds2d_board} ${nds2d_t}/runboard.lisp)
xspe_lower_test(nds_gpu_board ${nds2d_board})
