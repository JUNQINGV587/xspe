# SPDX-License-Identifier: GPL-3.0-or-later
# XSPE_KIT_CC and XSPE_TOOLS_CC (cmake/kitcc.cmake, docs/run.md "The kit's compiler" and "The tools'
# compiler"): each value they refuse, refused with the value given and what they take (kitcc_refuse.cmake),
# each with a value that is not the default; and xcc taken where it builds. Script runs: no build of the kit,
# no xcc needed.
set(kitcc_run ${CMAKE_COMMAND} -DSCRIPT=${PROJECT_SOURCE_DIR}/cmake/kitcc.cmake)
set(kitcc_check -P ${CMAKE_CURRENT_LIST_DIR}/kitcc_refuse.cmake)
set(kitcc_x86 "-DPROCESSOR=x86_64|-DXSPE_PLATFORM=unix|-DCOMPILER=/usr/bin/cc")
foreach(o KIT TOOLS)
    if(o STREQUAL "KIT")
        set(n kit_cc)
    else()
        set(n tools_cc)
    endif()
    string(CONCAT kitcc_said "XSPE_${o}_CC=gcc is not one of: cc (the build's C compiler, /usr/bin/cc), "
        "xcc (tools/xcc and tools/cbcaot)")
    add_test(NAME ${n}_unknown
        COMMAND ${kitcc_run} "-DARGS=-DXSPE_${o}_CC=gcc|${kitcc_x86}" "-DEXPECT=${kitcc_said}" ${kitcc_check})
    add_test(NAME ${n}_no_xcc
        COMMAND ${kitcc_run} "-DARGS=-DXSPE_${o}_CC=xcc|-DXSPE_BUILD_XCC=OFF|${kitcc_x86}"
            "-DEXPECT=XSPE_${o}_CC=xcc needs -DXSPE_BUILD_XCC=ON (given OFF)" ${kitcc_check})
    string(CONCAT kitcc_said "XSPE_${o}_CC=xcc needs tools/cbcaot, which builds on x86-64, AArch64, or RISC-V 64 with the unix resolute"
        "|this build is ppc64le, XSPE_PLATFORM=unix")
    add_test(NAME ${n}_no_cbcaot
        COMMAND ${kitcc_run} "-DARGS=-DXSPE_${o}_CC=xcc|-DXSPE_BUILD_XCC=ON|-DPROCESSOR=ppc64le|-DXSPE_PLATFORM=unix"
            "-DEXPECT=${kitcc_said}" ${kitcc_check})
    add_test(NAME ${n}_taken
        COMMAND ${kitcc_run} "-DARGS=-DXSPE_${o}_CC=xcc|-DXSPE_BUILD_XCC=ON|${kitcc_x86}" ${kitcc_check})
    add_test(NAME ${n}_taken_a64
        COMMAND ${kitcc_run} "-DARGS=-DXSPE_${o}_CC=xcc|-DXSPE_BUILD_XCC=ON|-DPROCESSOR=aarch64|-DXSPE_PLATFORM=unix|-DCOMPILER=/usr/bin/cc" ${kitcc_check})
    add_test(NAME ${n}_taken_rv64
        COMMAND ${kitcc_run} "-DARGS=-DXSPE_${o}_CC=xcc|-DXSPE_BUILD_XCC=ON|-DPROCESSOR=riscv64|-DXSPE_PLATFORM=unix|-DCOMPILER=/usr/bin/cc" ${kitcc_check})
endforeach()
add_test(NAME kit_cc_format_elf
    COMMAND ${CMAKE_COMMAND} -DXSPE_PLATFORM=unix -DAPPLE=0 -DWIN32=0 -DCHECK_OBJ_FORMAT=elf -P ${PROJECT_SOURCE_DIR}/cmake/kitcc.cmake)
add_test(NAME kit_cc_format_coff
    COMMAND ${CMAKE_COMMAND} -DXSPE_PLATFORM=win32 -DAPPLE=0 -DWIN32=1 -DCHECK_OBJ_FORMAT=coff -P ${PROJECT_SOURCE_DIR}/cmake/kitcc.cmake)
add_test(NAME kit_cc_format_macho
    COMMAND ${CMAKE_COMMAND} -DXSPE_PLATFORM=unix -DAPPLE=1 -DWIN32=0 -DCHECK_OBJ_FORMAT=macho -P ${PROJECT_SOURCE_DIR}/cmake/kitcc.cmake)
# the ctil every step of this tree runs is XSPE_TOOLS_CC's (xcc itself is lowered from Lisp by ctil2)
set(toolscc_tools $<TARGET_FILE:ctil> $<TARGET_FILE:ctil_moved>)
if(CMAKE_NM)
    add_test(NAME tools_cc_built COMMAND ${CMAKE_COMMAND} -DNM=${CMAKE_NM} -DCC=${XSPE_TOOLS_CC}
        "-DTOOLS=${toolscc_tools}" -P ${CMAKE_CURRENT_LIST_DIR}/toolscc_built.cmake)
endif()
