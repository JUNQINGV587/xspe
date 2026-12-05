# SPDX-License-Identifier: GPL-3.0-or-later
# The PICA200's shader units (src/isa/pica): the decoder against nihstro's opcodes, the float formats, each
# instruction on values; a vertex shader of our own evaluated and lowered (ctil --eval, golden output); the
# command processor on a command list of our own (pica_cmd).
set(pica_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(pica_sem ${XSPE_CORE} ${XSPE_PICA} ${pica_t}/util.lisp ${pica_t}/sem.lisp)
xspe_eval_test(pica_prog ${XSPE_CORE} ${XSPE_PICA} ${pica_t}/prog.lisp ${pica_t}/run.lisp)
xspe_eval_test(pica_cmd ${XSPE_CORE} ${XSPE_PICA} ${pica_t}/util.lisp ${pica_t}/cmd.lisp)
xspe_lower_test(pica ${XSPE_CORE} ${XSPE_PICA} ${pica_t}/prog.lisp)
# the reference PICA200 (src/isa/pica/raster.lisp, frag.lisp): triangles of our own rasterized into memory,
# their pixels against hand-worked values
xspe_eval_test(pica_raster ${XSPE_CORE} ${XSPE_PICA} ${pica_t}/util.lisp ${pica_t}/raster.lisp)
