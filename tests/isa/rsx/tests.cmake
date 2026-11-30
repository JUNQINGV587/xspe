# SPDX-License-Identifier: GPL-3.0-or-later
# The RSX: command buffers through the FIFO, the methods' effects on the
# abstract graphics state, and their Vulkan plans (ctil --eval, golden output).
set(rsx_t ${CMAKE_CURRENT_LIST_DIR})
lps3_eval_test(rsx_fifo ${LPS3_CORE} ${LPS3_RSX} ${rsx_t}/util.lisp ${rsx_t}/fifo.lisp)
# RSX -> Vulkan: the method table, format tables against the registry, plans
lps3_eval_test(rsx_plan ${LPS3_CORE} ${LPS3_RSX} ${LPS3_VK} ${rsx_t}/util.lisp ${rsx_t}/plan.lisp)
