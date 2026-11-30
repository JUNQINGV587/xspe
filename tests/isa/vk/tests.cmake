# SPDX-License-Identifier: GPL-3.0-or-later
# Vulkan as an ISA: registry tables, layouts, the abstract graphics state,
# command semantics and the run-time emitter (ctil --eval, golden output).
set(vk_dir ${CMAKE_CURRENT_LIST_DIR})
lps3_eval_test(vk_registry ${LPS3_CORE} ${LPS3_VK} ${vk_dir}/registry.lisp)

# the committed src/isa/vk/gen against a fresh run of the generator
if(LPS3_REGEN AND TARGET vkgen)
    add_test(NAME vk_gen_fresh
        COMMAND ${CMAKE_COMMAND} -DVKGEN=$<TARGET_FILE:vkgen> "-DARGS=${LPS3_VKGEN_ARGS}"
            -DXML=${LPS3_VK_REGISTRY} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vkgen
            -DLIMITS=${PROJECT_SOURCE_DIR}/tools/vkgen/limits.cmake "-DLIMITS_ARGS=${LPS3_VKLIMITS_GEN_ARGS}"
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/vk/gen -P ${vk_dir}/regen.cmake)
endif()

# struct layouts against the C compiler: the registry's own headers under
# LPS3_REGEN, else an installed vulkan/vulkan.h
if(LPS3_VK_INCLUDE)
    set(LPS3_VULKAN_INCLUDE ${LPS3_VK_INCLUDE})
else()
    find_path(LPS3_VULKAN_INCLUDE vulkan/vulkan.h)
endif()
if(LPS3_VULKAN_INCLUDE)
    add_test(NAME vk_layout
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} ${LPS3_CC_ARG}
            -DVKINC=${LPS3_VULKAN_INCLUDE} "-DINPUT=${LPS3_CORE};${LPS3_VK};${vk_dir}/layout.lisp"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vklayout -P ${vk_dir}/layout.cmake)
endif()

# semantics applied to the reference model, pipeline bake and bind, costs
lps3_eval_test(vk_sem ${LPS3_CORE} ${LPS3_VK} ${vk_dir}/sem.lisp)
lps3_eval_test(vk_cost ${LPS3_CORE} ${LPS3_VK} ${vk_dir}/cost.lisp)

# the emitter against the reference Vulkan (DEFVK semantics): state ->
# pipeline -> state, dynamic commands, events
lps3_eval_test(vk_emit_sem ${LPS3_CORE} ${LPS3_VK} ${vk_dir}/state.lisp ${vk_dir}/emitsem.lisp)

if(LPS3_VULKAN_INCLUDE)
    # the emitter lowered to C, against a trace resolute built from vulkan.h:
    # the calls it makes against tests/golden/vk_trace.out (and, under
    # LPS3_ECL_ORACLE, against the reference trace ECL prints)
    set(trace_args -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} "${LPS3_CC_ARG}"
        -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DVKINC=${LPS3_VULKAN_INCLUDE}
        -DTRACEC=${vk_dir}/tracec.lisp -DEMIT=${vk_dir}/emit.lisp)
    set(trace_lisp ${LPS3_CORE} ${LPS3_VK} ${vk_dir}/state.lisp)
    add_test(NAME vk_trace
        COMMAND ${CMAKE_COMMAND} ${trace_args} "-DLISP=${trace_lisp}" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vktrace
            -DEXPECTED=${LPS3_GOLDEN_DIR}/vk_trace.out ${lps3_golden_args} -P ${vk_dir}/trace.cmake)
    set_tests_properties(vk_trace PROPERTIES LABELS golden)
    if(LPS3_ECL_ORACLE)
        add_test(NAME vk_trace_ecl
            COMMAND ${CMAKE_COMMAND} ${trace_args} "-DLISP=${trace_lisp}" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vktrace_ecl -DECL=${LPS3_ECL}
                -P ${vk_dir}/trace.cmake)
        set_tests_properties(vk_trace_ecl PROPERTIES LABELS oracle)
    endif()
endif()
if(LPS3_VULKAN_INCLUDE)
    # the vulkan resolute compiles against vulkan.h
    add_test(NAME vk_resolute
        COMMAND ${LPS3_CC} -std=c99 -Wall -Wextra -Werror -c -DCTIL_PREFIX=${LPS3_PREFIX}
            -I${PROJECT_SOURCE_DIR}/tools/ctil/resolute/common
            -I${PROJECT_SOURCE_DIR}/tools/ctil/resolute/vulkan -I${LPS3_VULKAN_INCLUDE}
            ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/vulkan/vulkan.c -o ${CMAKE_CURRENT_BINARY_DIR}/vulkan.o)
endif()

# the build's limits (LPS3_VK_LIMITS): they load, fold to constants in C and
# in vklimits.h, a device meets the spec, the spec's values (ctil only)
function(vk_limits_test name part)
    add_test(NAME ${name}
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} ${LPS3_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DGEN=${LPS3_GEN_DIR} -DT=${vk_dir}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vklimits "-DLISP=${LPS3_CORE};${LPS3_VK}" -DPART=${part}
            -DSPEC=${PROJECT_SOURCE_DIR}/src/isa/vk/gen/limits.lisp -DAPI=1.3
            -DVKDEVICE=${PROJECT_SOURCE_DIR}/cmake/vkdevice.cmake
            -DEXPECTED=${LPS3_GOLDEN_DIR}/${name}.out ${lps3_golden_args} -P ${vk_dir}/limits.cmake)
endfunction()
vk_limits_test(vk_limits load)
vk_limits_test(vk_limits_fold fold)
vk_limits_test(vk_limits_spec spec)
if(LPS3_VK_LIMITS STREQUAL "device")
    vk_limits_test(vk_limits_device device)
endif()
