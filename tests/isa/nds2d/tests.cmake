# SPDX-License-Identifier: GPL-3.0-or-later
# The DS's 2D engines (src/isa/nds2d): hand-made lines, each label with the
# value worked out by hand, then a frame of every part hashed, evaluated
# (nds2d_line) and lowered (lower_nds2d_line): the same output.
set(nds2d_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(nds2d_line ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/line.lisp ${nds2d_t}/run.lisp)
xspe_lower_test(nds2d_line ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/line.lisp)
