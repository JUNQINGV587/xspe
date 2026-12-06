# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo 3DS (src/sys/ctr), in a build of it (XSPE_MACHINE=ctr):
# - ctr_ipc_regen (XSPE_REGEN): the committed interface table (src/sys/ctr/ipc/gen/ifaces.lisp) against a fresh
#   run of tools/swipcgen --ctr on the .swipc files xspe keeps (cmake/ctr.cmake), with the Switch's regen.cmake.
if(XSPE_MACHINE STREQUAL "ctr" AND XSPE_REGEN AND TARGET swipcgen)
    add_test(NAME ctr_ipc_regen
        COMMAND ${CMAKE_COMMAND} -DSWIPCGEN=$<TARGET_FILE:swipcgen> "-DARGS=${XSPE_CTR_SWIPCGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ctr-swipcgen
            -DREF=${PROJECT_SOURCE_DIR}/src/sys/ctr/ipc/gen/ifaces.lisp
            -P ${PROJECT_SOURCE_DIR}/tests/sys/horizon/regen.cmake)
endif()
# The LCDs' glue (src/sys/ctr/gpulcd.lisp, with lcdfix.lisp standing in for the presenter's picture, so no
# machine build is needed): frame buffers given by their virtual addresses, as GSP's SetBufferSwap takes them,
# shown at a vblank in the picture's layout.
set(ctr_t ${CMAKE_CURRENT_LIST_DIR})
set(ctr_src ${PROJECT_SOURCE_DIR}/src/sys/ctr)
xspe_eval_test(ctr_lcd_fb ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A32} ${XSPE_PICA} ${ctr_t}/lcdfix.lisp
    ${ctr_src}/package.lisp ${ctr_src}/params.lisp ${ctr_src}/mem.lisp ${ctr_src}/gpu.lisp ${ctr_src}/gpulcd.lisp
    ${ctr_t}/lcdfb.lisp)
# The Y2R engine (src/sys/ctr/y2r.lisp) on pictures of our own: the input formats, the layouts, the rotations,
# an output with gaps, a stream it refuses.
xspe_eval_test(ctr_y2r ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A32} ${XSPE_PICA}
    ${ctr_src}/package.lisp ${ctr_src}/params.lisp ${ctr_src}/mem.lisp ${ctr_src}/y2r.lisp ${ctr_t}/y2rconv.lisp)
# FCRAM at its linear address and at each mapping (src/sys/ctr/mem.lisp on core's HOST-FMEM-ALIAS): the loader's
# and the heap's pages, ControlMemory MAP and UNMAP with their refusals and their table of 16, a memory block at a
# second address, the aliases made again after a state load, FREE. The reference evaluated, and the unix
# resolute's memory with no file behind it.
set(ctr_alias ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A32} ${ctr_src}/package.lisp ${ctr_src}/params.lisp ${ctr_src}/mem.lisp
    ${ctr_t}/ctralias.lisp)
xspe_eval_test(ctr_alias ${ctr_alias} ${ctr_t}/aliasr.lisp)
xspe_lower_run(lower_ctr_alias ctr_alias ${ctr_alias})
# The kernel's SVCs from A32 code (src/sys/ctr/kernel/svc.lisp), in a build of the machine: ctr_svc_info runs
# svcinfo.s, a 3DSX made with no linker (mk3dsx.cmake), which calls GetProcessId, GetProcessIdOfThread,
# GetThreadInfo, GetHandleInfo and the process's cache calls, each with a handle of the kind it takes and one of
# another kind, and says what each left in R0 to R2; the lines are Azahar's kernel's answers ([AZAHAR], svc.cpp).
if(NOT XSPE_MACHINE STREQUAL "ctr" OR NOT TARGET ${XSPE_PREFIX})
    return()
endif()
find_program(XSPE_LLVM_MC llvm-mc)
find_program(XSPE_LLVM_OBJCOPY llvm-objcopy)
if(NOT XSPE_LLVM_MC OR NOT XSPE_LLVM_OBJCOPY)
    message(STATUS "ctr_svc_info: not registered, it needs llvm-mc and llvm-objcopy")
    return()
endif()
set(ctr_out ${CMAKE_CURRENT_BINARY_DIR}/ctr)
add_test(NAME ctr_programs
    COMMAND ${CMAKE_COMMAND} -DMC=${XSPE_LLVM_MC} -DOBJCOPY=${XSPE_LLVM_OBJCOPY} -DSRC=${ctr_t} -DOUT=${ctr_out}
        "-DPROGS=svcinfo" -P ${ctr_t}/mk3dsx.cmake)
set_tests_properties(ctr_programs PROPERTIES FIXTURES_SETUP ctr_prog)
add_test(NAME ctr_svc_info COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --headless --no-gpu --deterministic --frames 30
    ${ctr_out}/svcinfo.3dsx)
# Each line: what was asked, then R0 (the result), R1 and R2 as the call left them, or their start where nothing
# after it is the answer. 00000010 is the application's process id; D8E007F7 a handle of another kind (or none),
# D8E007ED a type the call has not. The TLS line is the TLS register (TPIDRURO) less what GetThreadInfo 10000 gave.
set(ctr_svcinfo
    "GetProcessId process 00000000 00000010 "
    "GetProcessId thread D8E007F7 00000000 "
    "GetProcessIdOfThread thread 00000000 00000010 "
    "CreateEvent 00000000 "
    "GetProcessIdOfThread event D8E007F7 00000000 "
    "GetThreadInfo thread 0 D8E007ED 00000000 00000000"
    "GetThreadInfo thread 10000 00000000 [0-9A-F]+ 00000000"
    "TLS register less the TLS given 00000000 "
    "GetThreadInfo event 10000 D8E007F7 00000000 00000000"
    "GetHandleInfo process 0 00000000 00000000 00000000"
    "GetHandleInfo process 3 D8E007ED 00000000 00000000"
    "GetHandleInfo process 32107 00000000 00000000 00000000"
    "GetHandleInfo event 1 00000000 00000000 00000000"
    "GetHandleInfo event 0 00000000 00000000 00000000"
    "GetHandleInfo 0 0 D8E007F7 00000000 00000000"
    "FlushProcessDataCache process 00000000 "
    "StoreProcessDataCache process 00000000 "
    "InvalidateProcessDataCache process 00000000 "
    "FlushProcessDataCache thread D8E007F7 "
    "StoreProcessDataCache event D8E007F7 "
    "InvalidateInstructionCacheRange 00000000 "
    "InvalidateEntireInstructionCache 00000000 "
    "CloseHandle event 00000000 ")
string(JOIN "[^\n]*\nctr: debug: svcinfo: " ctr_svcinfo_re ${ctr_svcinfo})
set_tests_properties(ctr_svc_info PROPERTIES FIXTURES_REQUIRED ctr_prog
    PASS_REGULAR_EXPRESSION "ctr: debug: svcinfo: ${ctr_svcinfo_re}[^\n]*\nctr: the program exited\n.*unknown SVCs 0\n")
