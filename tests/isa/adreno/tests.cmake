# SPDX-License-Identifier: GPL-3.0-or-later
# Adreno (src/isa/adreno): the tables, ir3's decoder and encoder, the packet headers, on the a610 model (a6xx)
# and on the a830 (a8xx), whatever XSPE_ADRENO_MODEL the build loads. In REGEN mode (Mesa's tarball fetched):
# the committed gen/ against a fresh adrenogen run, and everything judged by Mesa's own reference decodes of
# real command streams and its a6xx format table; with XSPE_MESA_IR3_DISASM, by its ir3-disasm on a word of
# every instruction too; with XSPE_MESA_NIR_BUILD, ir3's ALU semantics by NIR's constant folding.
set(adreno_t ${CMAKE_CURRENT_LIST_DIR})
set(adreno_src ${PROJECT_SOURCE_DIR}/src/isa/adreno)
foreach(m a610 a830)
    string(TOUPPER ${m} M)
    set(XSPE_ADRENO_${M} ${adreno_src}/package.lisp ${adreno_src}/model/${m}.lisp ${adreno_src}/defregs.lisp
        ${adreno_src}/gen/regs.lisp ${adreno_src}/defir3.lisp ${adreno_src}/gen/ir3.lisp ${adreno_src}/pm4.lisp
        ${adreno_src}/ir3.lisp ${adreno_src}/alu.lisp ${adreno_src}/format.lisp ${adreno_src}/host.lisp
        ${adreno_src}/kmd.lisp)
    xspe_eval_test(adreno_tables_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/tables.lisp)
    xspe_eval_test(adreno_ir3_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/ir3.lisp)
    xspe_eval_test(adreno_host_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${XSPE_ISEL_CORE} ${XSPE_ISEL_ADRENO}
        ${adreno_t}/host.lisp)
    xspe_eval_test(adreno_kmd_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/kmd.lisp)
    xspe_eval_test(adreno_formats_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/formats.lisp)
    # ir3's ALU semantics: what is described, values arithmetic fixes, Mesa's two ways of writing an operation
    xspe_eval_test(adreno_alu_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/alumap.lisp ${adreno_t}/alu.lisp)
endforeach()
# what the lookups refuse, each with the value given and what the chip has (a610); a source's modifier and a
# conversion's type that alu.lisp has none for, a semantics at a width the encoding has not
foreach(r field enum chip fit mod cov width)
    xspe_eval_test(adreno_refuse_${r} ${XSPE_CORE} ${XSPE_ADRENO_A610} ${adreno_t}/refuse-${r}.lisp)
endforeach()
xspe_eval_test(adreno_refuse_plan ${XSPE_CORE} ${XSPE_ADRENO_A610} ${XSPE_ISEL_CORE} ${XSPE_ISEL_ADRENO}
    ${adreno_t}/refuse-plan.lisp)
# a place whose element the registers' values choose (a binding's rate): every register that could write it named
xspe_eval_test(adreno_refuse_rate ${XSPE_CORE} ${XSPE_ADRENO_A610} ${XSPE_ISEL_CORE} ${XSPE_ISEL_ADRENO}
    ${adreno_t}/refuse-rate.lisp)
# the decoder and the headers lowered to C
xspe_lower_test(adreno ${XSPE_CORE} ${XSPE_ADRENO_A610} ${adreno_t}/lower.lisp)
# the kernel's steps lowered with the adreno resolute, on this host (no Adreno): the refusals (Linux only: elsewhere
# every open says ENOSYS)
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(adreno_rt ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/adreno)
    xspe_lower_run(lower_adreno_kmd adreno_kmd NO_ECL ${XSPE_CORE} ${XSPE_ADRENO_A610} ${adreno_t}/lowerkmd.lisp
        ${adreno_rt}/adreno.h ${adreno_rt}/adreno.c)
endif()
# the device run's program as C (not built: src/isa/adreno/README.md, "Running on a device", compiles it for a phone)
foreach(m a610 a830)
    string(TOUPPER ${m} M)
    add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/adreno_devrun_${m}.c
        COMMAND ctil --emit ${CMAKE_CURRENT_BINARY_DIR}/adreno_devrun_${m}.c --prefix ${XSPE_PREFIX} -R unix,adreno ${XSPE_CORE}
            ${XSPE_ADRENO_${M}} ${adreno_t}/devrun.lisp
        DEPENDS ctil ${XSPE_ADRENO_${M}} ${adreno_t}/devrun.lisp
        COMMENT "the Adreno device run's C for the ${m} model")
    add_custom_target(adreno_devrun_${m} DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/adreno_devrun_${m}.c)
endforeach()
if(XSPE_REGEN AND TARGET adrenogen)
    add_test(NAME adreno_regen
        COMMAND ${CMAKE_COMMAND} -DADRENOGEN=$<TARGET_FILE:adrenogen> "-DARGS=${XSPE_ADRENOGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/adreno_regen -DREF=${adreno_src}/gen -P ${adreno_t}/regen.cmake)
    # Mesa's reference decodes: a630 and a640 streams for the a6xx, a840 ones for the a8xx
    set(adreno_ref ${XSPE_MESA_DIR}/src/freedreno/tests/reference)
    set(adreno_logs_a610 ${adreno_ref}/fd-clouds.log
        ${adreno_ref}/dEQP-VK.draw.indirect_draw.indexed.indirect_draw_count.triangle_list.log)
    set(adreno_logs_a830 ${adreno_ref}/dEQP-VK.ray_query.multiple_ray_queries.compute_shader-a840.log
        ${adreno_ref}/dEQP-VK.ycbcr.plane_view.image_view.g8_b8_r8_3plane_420_unorm_plane_0-a840.log)
    add_executable(adreno_mesalog ${adreno_t}/mesalog.c)
    target_compile_options(adreno_mesalog PRIVATE -Wall -Wextra)
    # the formats read from the names, judged by Mesa's fd6_format_table.c and Gallium's u_format.yaml
    add_executable(adreno_mesafmt ${adreno_t}/mesafmt.c)
    target_compile_options(adreno_mesafmt PRIVATE -Wall -Wextra)
    set(adreno_fmt_data ${CMAKE_CURRENT_BINARY_DIR}/adreno_mesafmt.lisp)
    add_custom_command(OUTPUT ${adreno_fmt_data}
        COMMAND adreno_mesafmt ${adreno_fmt_data} ${XSPE_MESA_DIR}/src/freedreno/fdl/fd6_format_table.c
            ${XSPE_MESA_DIR}/src/util/format/u_format.yaml
        DEPENDS adreno_mesafmt COMMENT "Mesa's a6xx format table for adreno_fmtjudge_*")
    add_custom_target(adreno_mesafmt_data ALL DEPENDS ${adreno_fmt_data})
    foreach(m a610 a830)
        string(TOUPPER ${m} M)
        xspe_eval_test(adreno_fmtjudge_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/fmtjudge.lisp ${adreno_fmt_data}
            ${adreno_t}/fmtjudge-end.lisp)
    endforeach()
    # kmd.lisp's structs and numbers against Mesa's msm_drm.h and its copy of KGSL's msm_kgsl.h
    add_test(NAME adreno_kmd_layout
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> ${XSPE_CC_ARG} -DDRMINC=${XSPE_MESA_DIR}/include/drm-uapi
            -DKGSLINC=${XSPE_MESA_DIR}/src/freedreno/vulkan "-DINPUT=${XSPE_CORE};${XSPE_ADRENO_A610};${adreno_t}/kmdlayout.lisp"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/adreno_kmd_layout -P ${adreno_t}/kmdlayout.cmake)
    add_executable(adreno_mkrd ${adreno_t}/mkrd.c)
    target_compile_options(adreno_mkrd PRIVATE -Wall -Wextra)
    set(XSPE_MESA_CFFDUMP "" CACHE FILEPATH
        "Mesa's cffdump, built from the tarball cpmfile.json pins (src/isa/adreno/README.md), for adreno_plan_*")
    set(XSPE_MESA_IR3_DISASM "" CACHE FILEPATH
        "Mesa's ir3-disasm, built from the tarball cpmfile.json pins (src/isa/adreno/README.md), for adreno_disasm_*")
    # ir3's ALU semantics judged by NIR's constant folding: nirfold.c linked with Mesa's own libnir, from a Meson
    # build of the pinned tarball (src/isa/adreno/README.md, "The ALU")
    set(XSPE_MESA_NIR_BUILD "" CACHE PATH
        "a Meson build tree of the Mesa tarball cpmfile.json pins that has libnir.a (src/isa/adreno/README.md), for adreno_alujudge_*")
    if(XSPE_MESA_NIR_BUILD)
        foreach(lib src/compiler/nir/libnir.a src/compiler/libcompiler.a src/util/libmesa_util.a
                src/util/libmesa_util_simd.a src/util/blake3/libblake3.a)
            if(NOT EXISTS ${XSPE_MESA_NIR_BUILD}/${lib})
                message(FATAL_ERROR "XSPE_MESA_NIR_BUILD=${XSPE_MESA_NIR_BUILD}: no ${lib} there")
            endif()
            list(APPEND adreno_nir_libs ${XSPE_MESA_NIR_BUILD}/${lib})
        endforeach()
        add_executable(adreno_nirfold ${adreno_t}/nirfold.c)
        set_target_properties(adreno_nirfold PROPERTIES C_STANDARD 11 C_EXTENSIONS ON)
        # Mesa's own configuration macros: without them nir_op_infos has another layout
        target_compile_definitions(adreno_nirfold PRIVATE _GNU_SOURCE HAVE_ENDIAN_H HAVE_PTHREAD HAVE_STRUCT_TIMESPEC
            HAVE_FUNC_ATTRIBUTE_PACKED)
        target_include_directories(adreno_nirfold SYSTEM PRIVATE ${XSPE_MESA_DIR}/src/compiler/nir
            ${XSPE_MESA_NIR_BUILD}/src/compiler/nir ${XSPE_MESA_DIR}/src/compiler ${XSPE_MESA_NIR_BUILD}/src/compiler
            ${XSPE_MESA_DIR}/src ${XSPE_MESA_NIR_BUILD}/src ${XSPE_MESA_DIR}/include ${XSPE_MESA_DIR}/src/util
            ${XSPE_MESA_NIR_BUILD}/src/util)
        target_link_libraries(adreno_nirfold PRIVATE ${adreno_nir_libs} m pthread z)
        # 16-bit denormals: flushed up to the a7xx, kept from the a8xx on (the models' :f16-denormals)
        set(adreno_f16_flush_a610 1)
        set(adreno_f16_flush_a830 0)
        foreach(m a610 a830)
            string(TOUPPER ${m} M)
            set(folds ${CMAKE_CURRENT_BINARY_DIR}/adreno_nirfold_${m}.lisp)
            add_custom_command(OUTPUT ${folds} COMMAND adreno_nirfold ${folds} ${adreno_f16_flush_${m}}
                DEPENDS adreno_nirfold COMMENT "NIR's constant folding for adreno_alujudge_${m}")
            add_custom_target(adreno_nirfold_${m}_data ALL DEPENDS ${folds})
            xspe_eval_test(adreno_alujudge_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/alumap.lisp
                ${adreno_t}/alujudge.lisp ${folds} ${adreno_t}/alujudge-end.lisp)
        endforeach()
    endif()
    set(adreno_chip_a610 0x06010000)
    set(adreno_chip_a830 0x44050001)
    foreach(m a610 a830)
        string(TOUPPER ${m} M)
        set(data ${CMAKE_CURRENT_BINARY_DIR}/adreno_mesa_${m}.lisp)
        add_custom_command(OUTPUT ${data} COMMAND adreno_mesalog ${data} ${adreno_logs_${m}}
            DEPENDS adreno_mesalog ${adreno_logs_${m}} COMMENT "Mesa's reference decodes for adreno_mesa_${m}")
        add_custom_target(adreno_mesa_${m}_data ALL DEPENDS ${data})
        xspe_eval_test(adreno_mesa_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/mesa.lisp ${data}
            ${adreno_t}/mesa-end.lisp)
        if(XSPE_MESA_CFFDUMP)
            # isel's search's stream decoded by cffdump, judged as the reference decodes are
            set(plan ${CMAKE_CURRENT_BINARY_DIR}/adreno_plan_${m}.lisp)
            add_test(NAME adreno_plan_stream_${m}
                COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil>
                    "-DINPUT=${XSPE_CORE};${XSPE_ADRENO_${M}};${XSPE_ISEL_CORE};${XSPE_ISEL_ADRENO};${adreno_t}/planstream.lisp"
                    -DMKRD=$<TARGET_FILE:adreno_mkrd> -DCFFDUMP=${XSPE_MESA_CFFDUMP} -DMESALOG=$<TARGET_FILE:adreno_mesalog>
                    -DOUT=${plan} -P ${adreno_t}/plan.cmake)
            set_tests_properties(adreno_plan_stream_${m} PROPERTIES FIXTURES_SETUP adreno_plan_${m})
            xspe_eval_test(adreno_plan_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/mesa.lisp ${plan}
                ${adreno_t}/mesa-end.lisp)
            set_tests_properties(adreno_plan_${m} PROPERTIES FIXTURES_REQUIRED adreno_plan_${m})
        endif()
        if(XSPE_MESA_IR3_DISASM)
            set(words ${CMAKE_CURRENT_BINARY_DIR}/adreno_disasm_${m}.lisp)
            add_test(NAME adreno_disasm_words_${m}
                COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil>
                    "-DINPUT=${XSPE_CORE};${XSPE_ADRENO_${M}};${adreno_t}/words.lisp" -DDISASM=${XSPE_MESA_IR3_DISASM}
                    -DCHIP=${adreno_chip_${m}} -DOUT=${words} -P ${adreno_t}/disasm.cmake)
            set_tests_properties(adreno_disasm_words_${m} PROPERTIES FIXTURES_SETUP adreno_disasm_${m})
            xspe_eval_test(adreno_disasm_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/mesa.lisp ${words}
                ${adreno_t}/mesa-end.lisp)
            set_tests_properties(adreno_disasm_${m} PROPERTIES FIXTURES_REQUIRED adreno_disasm_${m})
        endif()
    endforeach()
endif()
