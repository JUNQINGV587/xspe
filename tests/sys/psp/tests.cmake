# SPDX-License-Identifier: GPL-3.0-or-later
# The PSP (src/sys/psp), in a build of it (XSPE_MACHINE=psp): pspautotests' CPU programs [PSPAUTOTESTS],
# prebuilt PRX files whose output on a PSP is in <name>.expected, each run by the emulator binary and its
# output compared with the console's (auto.cmake): psp_auto_<folder>_<name>. XSPE_TEST_PSPAUTOTESTS names
# the suite's checkout (-DXSPE_PSPAUTOTESTS_SUITE=ON fetches the pinned one); empty, they are not registered.
include(${PROJECT_SOURCE_DIR}/tests/input.cmake)
if(TARGET ${XSPE_PREFIX} AND XSPE_MACHINE STREQUAL "psp")
    xspe_test_input(XSPE_TEST_PSPAUTOTESTS PATH "a hrydgard/pspautotests checkout (read only)" psp_auto_*)
    if(XSPE_TEST_PSPAUTOTESTS_GIVEN AND NOT EXISTS "${XSPE_TEST_PSPAUTOTESTS}/tests/cpu/cpu_alu/cpu_alu.prx")
        message(FATAL_ERROR "XSPE_TEST_PSPAUTOTESTS=${XSPE_TEST_PSPAUTOTESTS} has no tests/cpu/cpu_alu/cpu_alu.prx: it is not a pspautotests checkout")
    endif()
endif()
# Every program of the suite's tests/cpu, as <folder>/<name>
set(psp_auto_cpu
    cop0/eret cpu_alu/allegrex_encodings cpu_alu/branch_link_ra cpu_alu/cpu_alu cpu_alu/cpu_branch
    cpu_alu/cpu_branch2 cpu_alu/cpu_div cpu_alu/shift_encodings delayslot/branch exec/exec_addr fpu/denormal
    fpu/fcr fpu/fpu fpu/fpu_branch fpu/fpu_branch_hazard fpu/fpu_nan fpu/rounding fpu/roundmode icache/icache
    jump/unaligned lsu/cacheop lsu/llsc lsu/lsu vfpu/callout vfpu/colors vfpu/convert vfpu/convert_scaled
    vfpu/exact vfpu/fcr31 vfpu/gum vfpu/matrix vfpu/minmax vfpu/minmax_tie vfpu/minmax_zero vfpu/nan_gen
    vfpu/overlap vfpu/overlap_vcrsp vfpu/prefix_branch vfpu/prefix_consume vfpu/prefix_ctrl vfpu/prefix_lanes
    vfpu/prefix_load vfpu/prefix_sat vfpu/prefix_unpack vfpu/prefixes vfpu/signed_zero vfpu/specials
    vfpu/undefined vfpu/vavg vfpu/vbranch vfpu/vbranch_hazard vfpu/vector vfpu/vfim vfpu/vregs vfpu/vrnd
    vfpu/vrot)
# Known failures: registered WILL_FAIL, so a fix shows as a failure to take off this list. Each with
# where it parts from the console's output, or stops:
set(psp_auto_xfail
    cop0/eret                       # coprocessor 0 (EXL, EPC, ERET) is refused
    cpu_alu/allegrex_encodings      # a word it writes and runs is refused as reserved
    cpu_alu/shift_encodings         # the same
    delayslot/branch                # a jump in a jump's delay slot
    fpu/denormal                    # SQRT.S and CEIL.W.S of a denormal
    fpu/fcr                         # FCR25 to FCR28 are refused
    fpu/fpu_branch                  # a thread's first FCR31
    fpu/fpu_branch_hazard           # BC1F right after a compare
    fpu/roundmode                   # an operation on a NaN operand gives the default NaN
    icache/icache                   # lines past the console's output
    jump/unaligned                  # a jump to an address that is not a word's
    lsu/cacheop                     # the cache operations
    lsu/llsc                        # a SYSCALL between LL and SC
    lsu/lsu                         # lines past the console's output
    vfpu/convert                    # a VFPU word refused as reserved
    vfpu/fcr31                      # VMUL of denormals
    vfpu/nan_gen                    # the NaN VADD makes of inf + -inf
    vfpu/overlap_vcrsp              # a VFPU word refused as reserved
    vfpu/prefix_consume             # a VFPU word refused
    vfpu/prefix_lanes               # a VFPU word refused as reserved
    vfpu/prefix_sat                 # a saturating D prefix on a NaN of sign 1
    vfpu/prefix_unpack              # VUC2I.S under a source prefix
    vfpu/specials                   # VCMP of denormals
    vfpu/undefined                  # a VFPU word refused as reserved
    vfpu/vavg                       # VAVG of negative zeros
    vfpu/vbranch_hazard             # BVF right after MTVC
    vfpu/vector                     # VCRSP.T of infinities
    vfpu/vregs                      # a VFPU word refused as reserved
    vfpu/vrnd                       # a VFPU word refused as reserved
)
if(TARGET ${XSPE_PREFIX} AND XSPE_MACHINE STREQUAL "psp" AND XSPE_TEST_PSPAUTOTESTS_GIVEN)
    foreach(t ${psp_auto_cpu})
        string(REPLACE "/" "_" id ${t})
        add_test(NAME psp_auto_cpu_${id}
            COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}>
                -DPROGRAM=${XSPE_TEST_PSPAUTOTESTS}/tests/cpu/${t}.prx
                -DOUT=${CMAKE_CURRENT_BINARY_DIR}/psp_auto/cpu_${id} -P ${CMAKE_CURRENT_LIST_DIR}/auto.cmake)
        set_tests_properties(psp_auto_cpu_${id} PROPERTIES TIMEOUT 300 LABELS psp_auto)
        if(t IN_LIST psp_auto_xfail)
            set_tests_properties(psp_auto_cpu_${id} PROPERTIES WILL_FAIL ON)
        endif()
    endforeach()
endif()
