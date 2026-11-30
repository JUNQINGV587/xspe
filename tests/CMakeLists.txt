# SPDX-License-Identifier: GPL-3.0-or-later
# the C prefix of the code ctil emits (ctil --prefix; tests/prefix.cmake)
set(LPS3_PREFIX kit CACHE STRING "the C prefix of the generated code and the resolutes")
string(TOUPPER ${LPS3_PREFIX} LPS3_ENV_PREFIX)

# Golden-output tests: run ctil, compare stdout with a .out file.
# Regenerate a golden file with: cmake -DACCEPT=1 -P tests/golden.cmake ...
function(ctil_golden name mode input expected)
    add_test(NAME ${name}
        COMMAND ${CMAKE_COMMAND}
            -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DMODE=${mode} -DINPUT=${input} -DEXPECTED=${expected}
            -P ${CMAKE_CURRENT_SOURCE_DIR}/golden.cmake)
endfunction()

ctil_golden(reader_basic --read ${CMAKE_CURRENT_SOURCE_DIR}/reader/basic.lisp
    ${CMAKE_CURRENT_SOURCE_DIR}/reader/basic.out)

# Evaluator tests: golden output, plus the same file run through ECL when it
# is installed (ECL is the reference Common Lisp; ctil must agree with it).
find_program(LPS3_ECL ecl)
foreach(t basic package)
    ctil_golden(eval_${t} --eval ${CMAKE_CURRENT_SOURCE_DIR}/eval/${t}.lisp
        ${CMAKE_CURRENT_SOURCE_DIR}/eval/${t}.out)
    if(LPS3_ECL)
        add_test(NAME eval_${t}_vs_ecl
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DECL=${LPS3_ECL}
                -DINPUT=${CMAKE_CURRENT_SOURCE_DIR}/eval/${t}.lisp
                -P ${CMAKE_CURRENT_SOURCE_DIR}/eclcmp.cmake)
    endif()
endforeach()

# Machine-description core: the same files through ctil and ECL.
include(${PROJECT_SOURCE_DIR}/src/files.cmake)
function(lps3_ecl_test name)
    if(LPS3_ECL)
        add_test(NAME ${name}
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DECL=${LPS3_ECL}
                "-DINPUT=${ARGN}" -P ${CMAKE_CURRENT_SOURCE_DIR}/eclcmp.cmake)
    endif()
endfunction()
lps3_ecl_test(core_isa ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/core/isa.lisp)
lps3_ecl_test(core_vecmem ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/core/vecmem.lisp)

# Each description area adds its own tests in tests/<area>/tests.cmake, using
# lps3_ecl_test(name files...) with ${LPS3_CORE} or ${LPS3_LISP} first.
foreach(area isa/ppc isa/spu isa/rsx isa/spirv isa/x86 isa/vk present sys/ps3/lv2 sys/ps3/loader isel rec sys/ps3/auto)
    if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/${area}/tests.cmake)
        include(${CMAKE_CURRENT_SOURCE_DIR}/${area}/tests.cmake)
    endif()
endforeach()

# Lowering tests: ECL vs the C that ctil emits, compiled and run (unix resolute).
function(lps3_lower_test name)
    if(LPS3_ECL)
        add_test(NAME lower_${name}
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DECL=${LPS3_ECL} -DCC=${CMAKE_C_COMPILER}
                -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower
                -DNAME=${name} "-DINPUT=${ARGN}" -P ${CMAKE_CURRENT_SOURCE_DIR}/lowcmp.cmake)
    endif()
endfunction()
lps3_lower_test(basic ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/lower/basic.lisp)
lps3_lower_test(toy ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/lower/toy.lisp)
lps3_lower_test(vec ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/lower/vec.lisp)

# Everything at once (the packages keep the areas apart).
lps3_ecl_test(all_areas ${LPS3_LISP} ${CMAKE_CURRENT_SOURCE_DIR}/all.lisp)
lps3_lower_test(spu ${LPS3_CORE} ${LPS3_SPU} ${CMAKE_CURRENT_SOURCE_DIR}/lower/spu.lisp)
lps3_lower_test(ppu ${LPS3_CORE} ${LPS3_PPC} ${CMAKE_CURRENT_SOURCE_DIR}/lower/ppu.lisp)
lps3_lower_test(rsx ${LPS3_CORE} ${LPS3_RSX} ${CMAKE_CURRENT_SOURCE_DIR}/lower/rsx.lisp)
lps3_lower_test(bytes ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/lower/bytes.lisp)
lps3_lower_test(case ${LPS3_CORE} ${CMAKE_CURRENT_SOURCE_DIR}/lower/case.lisp)
lps3_lower_test(loader ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${LPS3_LOADER} ${CMAKE_CURRENT_SOURCE_DIR}/lower/loader.lisp)
# the HLE's host interfaces in the unix resolute: real files below a sandbox root
lps3_lower_test(hle ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${CMAKE_CURRENT_SOURCE_DIR}/lower/hle.lisp)
if(LPS3_ECL)
    set_tests_properties(lower_hle PROPERTIES ENVIRONMENT "${LPS3_ENV_PREFIX}_FS_ROOT=${CMAKE_CURRENT_BINARY_DIR}/lower/hlefs")
endif()
lps3_lower_test(sched ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${CMAKE_CURRENT_SOURCE_DIR}/sys/ps3/lv2/schedprg.lisp
    ${CMAKE_CURRENT_SOURCE_DIR}/lower/sched.lisp)
lps3_lower_test(gcm ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${CMAKE_CURRENT_SOURCE_DIR}/lower/gcm.lisp)
