# SPDX-License-Identifier: GPL-3.0-or-later
# tools/xcc (-DXSPE_BUILD_XCC=ON), against golden files: the tree of a program of
# ours, a node a line with each expression's C type; a program it refuses;
# what each target decides (sizes, alignment, char, the types of the
# built-in headers), one file a target; and programs lowered to the C
# bitcode and run, each also built by the C compiler of the build.
if(XSPE_BUILD_XCC AND TARGET xcc)
    set(cc_t ${CMAKE_CURRENT_LIST_DIR})
    function(xspe_cc_test name mode input)
        add_test(NAME ${name}
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:xcc> "-DMODE=${mode}" -DINPUT=${cc_t}/${input}
                -DEXPECTED=${PROJECT_SOURCE_DIR}/tests/golden/${name}.out
                -DSRC=${PROJECT_SOURCE_DIR} -DBIN=${PROJECT_BINARY_DIR} -DACCEPT=${XSPE_ACCEPT}
                -P ${PROJECT_SOURCE_DIR}/tests/golden.cmake)
        set_tests_properties(${name} PROPERTIES LABELS golden)
    endfunction()
    xspe_cc_test(xcc_tree --tree tree.c)
    xspe_cc_test(xcc_refuse --tree refuse.c)
    xspe_cc_test(xcc_options "-D WIDTH=3 -DFLAG -I ${cc_t}/inc --tree" options.c)
    foreach(target x86_64-sysv aarch64-aapcs mipsel-o32 arm-aapcs)
        string(REPLACE "-" "_" cc_target_id ${target})
        xspe_cc_test(xcc_layout_${cc_target_id} "-t ${target} --tree" layout.c)
    endforeach()
    # the lowering: a small program's words, a word a line; a program it
    # refuses; and lower.c run by the C bitcode's interpreter for each target,
    # from the image xcc writes at build time (the values are those a C
    # compiler gives for the same file)
    xspe_cc_test(xcc_bitcode --bitcode small.c)
    xspe_cc_test(xcc_lower_refuse --bitcode nolower.c)
    # -k: every refusal and every name no file defines, then the count;
    # one file given twice is two that define the same names
    xspe_cc_test(xcc_keep_going "-k --bitcode" nolower.c)
    xspe_cc_test(xcc_undefined "-k --bitcode" undef.c)
    xspe_cc_test(xcc_defined_twice "--bitcode ${cc_t}/undef.c" undef.c)
    set(cc_images)
    foreach(target x86_64-sysv aarch64-aapcs mipsel-o32 arm-aapcs)
        string(REPLACE "-" "_" cc_target_id ${target})
        set(cc_image ${CMAKE_CURRENT_BINARY_DIR}/xcc_run_${cc_target_id}.lisp)
        add_custom_command(OUTPUT ${cc_image}
            COMMAND xcc -t ${target} --lisp -o ${cc_image} ${cc_t}/lower.c
            DEPENDS xcc ${cc_t}/lower.c
            COMMENT "xcc: tests/xcc/lower.c as bitcode for ${target}"
            VERBATIM)
        list(APPEND cc_images ${cc_image})
        xspe_eval_test(xcc_run_${cc_target_id} ${XSPE_CORE} ${XSPE_CBC} ${cc_image} ${cc_t}/lower.lisp)
    endforeach()
    # the same program with each object in the frame (--frame): the lowering
    # without the assignment of registers gives the same answers
    set(cc_image ${CMAKE_CURRENT_BINARY_DIR}/xcc_run_frame.lisp)
    add_custom_command(OUTPUT ${cc_image}
        COMMAND xcc --frame --lisp -o ${cc_image} ${cc_t}/lower.c
        DEPENDS xcc ${cc_t}/lower.c
        COMMENT "xcc: tests/xcc/lower.c as bitcode, objects in the frame"
        VERBATIM)
    list(APPEND cc_images ${cc_image})
    xspe_eval_test(xcc_run_frame ${XSPE_CORE} ${XSPE_CBC} ${cc_image} ${cc_t}/lower.lisp)
    # a program of one or more files, x86_64-sysv, run two ways against one
    # golden file: check(k) in the C bitcode's interpreter (run.lisp), and
    # the same files built by the C compiler of the build with driver.c, on
    # an x86-64 build machine (whose ABI is the target's)
    # a file named libc/F is xcc's C library's tools/xcc/libc/F, lowered with
    # the program; the native build takes the host's C library instead.
    # XCC_ONLY: no native build (the program calls the bitcode's own sys)
    # NO_KIT: no run on the kit of XSPE_MACHINE=cbc (the program stands in for a part of the library)
    macro(xcc_program name)
        set(cc_srcs)
        set(cc_lib)
        set(cc_native ON)
        set(cc_kit ON)
        foreach(f ${ARGN})
            if(f STREQUAL "XCC_ONLY")
                set(cc_native OFF)
            elseif(f STREQUAL "NO_KIT")
                set(cc_kit OFF)
            elseif(f MATCHES "^libc/")
                list(APPEND cc_lib ${PROJECT_SOURCE_DIR}/tools/xcc/${f})
            else()
                list(APPEND cc_srcs ${cc_t}/${f})
            endif()
        endforeach()
        set(cc_image ${CMAKE_CURRENT_BINARY_DIR}/xcc_${name}.lisp)
        add_custom_command(OUTPUT ${cc_image} ${CMAKE_CURRENT_BINARY_DIR}/xcc_${name}.bin
            COMMAND xcc --lisp -o ${cc_image} --image ${CMAKE_CURRENT_BINARY_DIR}/xcc_${name}.bin
                ${cc_srcs} ${cc_lib}
            DEPENDS xcc ${cc_srcs} ${cc_lib}
            COMMENT "xcc: tests/xcc ${ARGN} as bitcode"
            VERBATIM)
        list(APPEND cc_images ${cc_image})
        # lowered to C by ctil and run, the words read from their file: the
        # evaluator runs the bitcode at some 20,000 instructions a second,
        # which the library's tests outgrow
        xspe_lower_run(xcc_${name} xcc_${name} ${XSPE_CORE} ${XSPE_CBC}
            ${PROJECT_SOURCE_DIR}/src/lib/package.lisp ${PROJECT_SOURCE_DIR}/src/lib/hosts.lisp
            ${cc_image} ${cc_t}/runfile.lisp NO_ECL)
        if(cc_native AND CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64|amd64)$")
            add_executable(xcc_${name}_cc ${cc_t}/driver.c ${cc_srcs})
            target_compile_options(xcc_${name}_cc PRIVATE -w)
            target_link_libraries(xcc_${name}_cc PRIVATE m)
            add_test(NAME xcc_${name}_cc
                COMMAND ${CMAKE_COMMAND} -DPROG=$<TARGET_FILE:xcc_${name}_cc>
                    -DEXPECTED=${XSPE_GOLDEN_DIR}/xcc_${name}.out -P ${cc_t}/native.cmake)
            set_tests_properties(xcc_${name}_cc PROPERTIES LABELS golden)
        endif()
        # in a build of the C bitcode's own machine (XSPE_MACHINE=cbc), a third way: the files with
        # driver.c and the library's start, stdio and system calls as one program (xcc --exe), run by
        # the kit, recompiled
        if(cc_kit AND XSPE_MACHINE STREQUAL "cbc" AND TARGET ${XSPE_PREFIX})
            set(cc_kit_lib ${cc_lib})
            foreach(f start.c stdio.c sys.c malloc.c string.c ctype.c stdlib.c)
                list(APPEND cc_kit_lib ${PROJECT_SOURCE_DIR}/tools/xcc/libc/${f})
            endforeach()
            list(REMOVE_DUPLICATES cc_kit_lib)
            set(cc_exe ${CMAKE_CURRENT_BINARY_DIR}/xcc_${name}.exe)
            add_custom_command(OUTPUT ${cc_exe}
                COMMAND xcc --exe ${cc_exe} ${cc_t}/driver.c ${cc_srcs} ${cc_kit_lib}
                DEPENDS xcc ${cc_t}/driver.c ${cc_srcs} ${cc_kit_lib}
                COMMENT "xcc: tests/xcc ${ARGN} with driver.c as a program for the kit"
                VERBATIM)
            list(APPEND cc_images ${cc_exe})
            add_test(NAME xcc_${name}_kit
                COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}> -DIMAGE=${cc_exe}
                    -DEXPECTED=${XSPE_GOLDEN_DIR}/xcc_${name}.out -P ${cc_t}/kit.cmake)
            set_tests_properties(xcc_${name}_kit PROPERTIES LABELS golden TIMEOUT 600)
        endif()
        # ahead of time (tools/cbcaot): the kit's program made with --native, its blocks an object that
        # links with the runtime, run as a binary of its own
        if(cc_kit AND TARGET cbcaot)
            set(cc_aot_lib ${cc_lib})
            foreach(f start.c stdio.c sys.c malloc.c string.c ctype.c stdlib.c)
                list(APPEND cc_aot_lib ${PROJECT_SOURCE_DIR}/tools/xcc/libc/${f})
            endforeach()
            list(REMOVE_DUPLICATES cc_aot_lib)
            set(cc_aot ${CMAKE_CURRENT_BINARY_DIR}/xcc_${name}_aot.exe)
            add_custom_command(OUTPUT ${cc_aot}
                COMMAND xcc --native --exe ${cc_aot} ${cc_t}/driver.c ${cc_srcs} ${cc_aot_lib}
                DEPENDS xcc ${cc_t}/driver.c ${cc_srcs} ${cc_aot_lib}
                COMMENT "xcc: tests/xcc ${ARGN} with driver.c as a native program for cbcaot"
                VERBATIM)
            list(APPEND cc_images ${cc_aot})
            add_test(NAME xcc_${name}_aot
                COMMAND ${CMAKE_COMMAND} -DCBCAOT=$<TARGET_FILE:cbcaot> -DRT=$<TARGET_FILE:cbcaot_rt>
                    -DCC=${CMAKE_C_COMPILER} -DIMAGE=${cc_aot} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/xcc_${name}_aot
                    -DEXPECTED=${XSPE_GOLDEN_DIR}/xcc_${name}.out -P ${cc_t}/aot.cmake)
            set_tests_properties(xcc_${name}_aot PROPERTIES LABELS golden TIMEOUT 300)
        endif()
    endmacro()
    # an image the host enters through its thunks (tools/cbcaot): aotlib.c with aothost.c, a resolute whose
    # main calls the image's kit_main, as a kit's C would be
    if(TARGET cbcaot)
        add_library(xcc_aot_resolute STATIC ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/unix/unix.c
            ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/unix/media.c)
        target_compile_definitions(xcc_aot_resolute PRIVATE CTIL_PREFIX=${XSPE_PREFIX}
            "CTIL_ENV_PREFIX=\"${xspe_env_prefix}_\"")
        target_include_directories(xcc_aot_resolute PRIVATE ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/common
            ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/unix ${XSPE_GEN_DIR})
        add_test(NAME xcc_aotlib
            COMMAND ${CMAKE_COMMAND} -DXCC=$<TARGET_FILE:xcc> -DCBCAOT=$<TARGET_FILE:cbcaot>
                -DLIB=$<TARGET_FILE:cbcaot_lib> -DRESOLUTE=$<TARGET_FILE:xcc_aot_resolute> -DCC=${CMAKE_C_COMPILER}
                -DSRC=${cc_t} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/xcc_aotlib
                -DEXPECTED=${XSPE_GOLDEN_DIR}/xcc_aotlib.out -P ${cc_t}/aotlib.cmake)
        set_tests_properties(xcc_aotlib PROPERTIES LABELS golden TIMEOUT 300)
    endif()
    xcc_program(agg agg.c)
    xcc_program(flt flt.c)
    xcc_program(vararg vararg.c libc/string.c)
    xcc_program(statics statics.c)
    xcc_program(link link_a.c link_b.c)
    xcc_program(libc libc.c libc/string.c libc/ctype.c libc/stdlib.c)
    # NO_KIT: its own __xcc_pages stands for libc/sys.c's, which the kit's program holds
    xcc_program(malloc malloc.c libc/malloc.c libc/string.c libc/ctype.c libc/stdlib.c NO_KIT)
    xcc_program(sys sys.c libc/sys.c libc/stdio.c libc/malloc.c libc/string.c libc/ctype.c libc/stdlib.c XCC_ONLY)
    xcc_program(printf printf.c libc/stdio.c libc/sys.c libc/malloc.c libc/string.c libc/ctype.c libc/stdlib.c)
    xcc_program(strtod strtod.c libc/strtod.c libc/string.c libc/ctype.c libc/stdlib.c)
    xcc_program(jmp jmp.c)
    # 1 MiB and 8000 bytes nothing initialises: the image file stays under 64 KiB
    xcc_program(bss bss.c)
    # calls of the host with --native: hcall and the host table, a second
    # signature refused by name, no host without --native
    add_test(NAME xcc_hostcall
        COMMAND ${CMAKE_COMMAND} -DXCC=$<TARGET_FILE:xcc> -DSRC=${PROJECT_SOURCE_DIR} -P ${cc_t}/hostcall.cmake)
    add_test(NAME xcc_bss_size
        COMMAND ${CMAKE_COMMAND} -DIMAGE=${CMAKE_CURRENT_BINARY_DIR}/xcc_bss.bin -DMAX=65536 -P ${cc_t}/imagesize.cmake)
    xcc_program(math math.c libc/math.c libc/stdlib.c libc/string.c libc/ctype.c)
    # stage 3 of #214, in a build of the C bitcode's machine: ctil's C and the
    # library built by xcc, run by the kit, lower lower_cbc's files to the C
    # the ctil of the build's C compiler writes, byte for byte
    if(XSPE_MACHINE STREQUAL "cbc" AND TARGET ${XSPE_PREFIX})
        file(GLOB cc_ctil_srcs ${PROJECT_SOURCE_DIR}/tools/ctil/src/*.c)
        list(SORT cc_ctil_srcs)
        set(cc_ctil_lib)
        foreach(f start.c stdio.c sys.c malloc.c string.c ctype.c stdlib.c strtod.c math.c)
            list(APPEND cc_ctil_lib ${PROJECT_SOURCE_DIR}/tools/xcc/libc/${f})
        endforeach()
        set(cc_ctil_exe ${CMAKE_CURRENT_BINARY_DIR}/xcc_ctil.exe)
        set(cc_lisp_dir ${PROJECT_SOURCE_DIR}/tools/ctil/lisp)
        add_custom_command(OUTPUT ${cc_ctil_exe}
            COMMAND xcc --exe ${cc_ctil_exe} "-DCTIL_PRELUDE=\"${cc_lisp_dir}/prelude.lisp\""
                "-DCTIL_CLSYMS=\"${cc_lisp_dir}/clsyms.lisp\"" ${cc_ctil_srcs} ${cc_ctil_lib}
            DEPENDS xcc ${cc_ctil_srcs} ${cc_ctil_lib}
            WORKING_DIRECTORY ${PROJECT_SOURCE_DIR}/tools/ctil/src
            COMMENT "xcc: tools/ctil/src with the library, a program for the kit (stage 3)"
            VERBATIM)
        list(APPEND cc_images ${cc_ctil_exe})
        add_test(NAME xcc_stage3
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DKIT=$<TARGET_FILE:${XSPE_PREFIX}>
                -DEXE=${cc_ctil_exe} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/stage3
                "-DINPUT=${XSPE_CORE};${XSPE_CBC};${PROJECT_SOURCE_DIR}/tests/isa/cbc/prog.lisp" -P ${cc_t}/stage3.cmake)
        set_tests_properties(xcc_stage3 PROPERTIES TIMEOUT 1800)
        # an image with a host table: refused by the kit, which calls no host
        add_test(NAME xcc_kithost
            COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}> -DXCC=$<TARGET_FILE:xcc>
                -DSRC=${PROJECT_SOURCE_DIR} -DOUT=${CMAKE_CURRENT_BINARY_DIR} -P ${cc_t}/kithost.cmake)
    endif()
    add_custom_target(xcc_run_images ALL DEPENDS ${cc_images})
endif()
include(${CMAKE_CURRENT_LIST_DIR}/kitc.cmake)
