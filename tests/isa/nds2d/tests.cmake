# SPDX-License-Identifier: GPL-3.0-or-later
# The DS's 2D engines (src/isa/nds2d): hand-made lines, each label with the
# value worked out by hand, then a frame of every part hashed, evaluated
# (nds2d_line) and lowered (lower_nds2d_line): the same output.
set(nds2d_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(nds2d_line ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/line.lisp ${nds2d_t}/run.lisp)
xspe_lower_test(nds2d_line ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/line.lisp)
# The same engine as the GBA's display (the agb-2d switch: agbbuild.lisp first): its bitmap modes, its 5-bit
# effects, its objects' 1D bit and bitmap-mode tiles, each label with the value worked out by hand (and where the
# DS differs, the DS's), then a frame hashed: nds2d_agb evaluated, lower_nds2d_agb lowered, the same output.
xspe_eval_test(nds2d_agb ${XSPE_CORE} ${nds2d_t}/agbbuild.lisp ${XSPE_NDS2D} ${nds2d_t}/agb.lisp ${nds2d_t}/run.lisp)
xspe_lower_test(nds2d_agb ${XSPE_CORE} ${nds2d_t}/agbbuild.lisp ${XSPE_NDS2D} ${nds2d_t}/agb.lisp)
# The engine on 64 frames of pseudo-random registers, palette, OAM and VRAM, some registers written again between
# lines (random.lisp): each frame's hash, so a rewrite of how a line is made shows any pixel it changes; lowered only
# (lower_nds2d_random as the DS's engine, lower_nds2d_agb_random as the GBA's).
xspe_lower_test(nds2d_random ${XSPE_CORE} ${XSPE_NDS2D} ${nds2d_t}/random.lisp)
xspe_lower_test(nds2d_agb_random ${XSPE_CORE} ${nds2d_t}/agbbuild.lisp ${XSPE_NDS2D} ${nds2d_t}/random.lisp)
