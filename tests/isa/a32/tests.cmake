# SPDX-License-Identifier: GPL-3.0-or-later
# AArch32 (docs/a32-from-sail.md): A32, T32 and T16 on words llvm-mc encoded, and a
# program evaluated and lowered to C. The tests pin the model they were written for,
# whatever the build's XSPE_A32_MODEL: a57 (the Cortex-A57's ARMv8 AArch32), and a9
# (the Cortex-A9's ARMv7-A) for a32_a9, arm7tdmi (ARMv4T with every processor mode) for a32_v4t,
# arm946e (ARMv5TE, its CP15) for a32_v5, arm11 (ARMv6K, its CP15, VFPv2-D16) for a32_v6.
set(a32_t ${CMAKE_CURRENT_LIST_DIR})
list(TRANSFORM XSPE_A32 REPLACE "/model/${XSPE_A32_MODEL}\\.lisp$" "/model/a57.lisp" OUTPUT_VARIABLE a32_a57)
list(TRANSFORM XSPE_A32 REPLACE "/model/${XSPE_A32_MODEL}\\.lisp$" "/model/a9.lisp" OUTPUT_VARIABLE a32_a9)
list(TRANSFORM XSPE_A32 REPLACE "/model/${XSPE_A32_MODEL}\\.lisp$" "/model/arm7tdmi.lisp" OUTPUT_VARIABLE a32_arm7tdmi)
list(TRANSFORM XSPE_A32 REPLACE "/model/${XSPE_A32_MODEL}\\.lisp$" "/model/arm946e.lisp" OUTPUT_VARIABLE a32_arm946e)
list(TRANSFORM XSPE_A32 REPLACE "/model/${XSPE_A32_MODEL}\\.lisp$" "/model/arm11.lisp" OUTPUT_VARIABLE a32_arm11)
xspe_eval_test(a32_sem ${XSPE_CORE} ${a32_a57} ${a32_t}/sem.lisp)
xspe_eval_test(a32_prog ${XSPE_CORE} ${a32_a57} ${a32_t}/prog.lisp ${a32_t}/run.lisp)
xspe_lower_test(a32 ${XSPE_CORE} ${a32_a57} ${a32_t}/prog.lisp)
xspe_eval_test(a32_sync ${XSPE_CORE} ${a32_a57} ${a32_t}/tdefs.lisp ${a32_t}/sync.lisp)
xspe_eval_test(a32_vfp ${XSPE_CORE} ${a32_a57} ${a32_t}/tdefs.lisp ${a32_t}/vfp.lisp)
xspe_eval_test(a32_neonint ${XSPE_CORE} ${a32_a57} ${a32_t}/tdefs.lisp ${a32_t}/neonint.lisp)
xspe_eval_test(a32_neonfp ${XSPE_CORE} ${a32_a57} ${a32_t}/tdefs.lisp ${a32_t}/neonfp.lisp)
xspe_eval_test(a32_neonmem ${XSPE_CORE} ${a32_a57} ${a32_t}/tdefs.lisp ${a32_t}/neonmem.lisp)
xspe_eval_test(a32_a9 ${XSPE_CORE} ${a32_a9} ${a32_t}/tdefs.lisp ${a32_t}/a9.lisp)
xspe_eval_test(a32_v4t ${XSPE_CORE} ${a32_arm7tdmi} ${a32_t}/tdefs.lisp ${a32_t}/v4t.lisp)
xspe_eval_test(a32_v5 ${XSPE_CORE} ${a32_arm946e} ${a32_t}/tdefs.lisp ${a32_t}/v5.lisp)
xspe_eval_test(a32_v6 ${XSPE_CORE} ${a32_arm11} ${a32_t}/tdefs.lisp ${a32_t}/v6.lisp)
