# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita's GPU (src/isa/gxm): its memory layouts, levels and format codes (ctil --eval, golden output).
set(gxm_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(gxm_layout ${XSPE_CORE} ${XSPE_LIB} ${XSPE_GXM} ${gxm_t}/layout.lisp)
