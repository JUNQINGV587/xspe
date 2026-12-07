# SPDX-License-Identifier: GPL-3.0-or-later
# Intel's GPUs (src/isa/i915): the genxml tables, the EU's encodings and the kernel's interface on the cfl model
# (gen 9.5) and on the tgl (gen 12), whatever XSPE_I915_MODEL the build loads. In REGEN mode (Mesa's tarball
# fetched): the committed gen/ against a fresh i915gen run, every command's, struct's and register's packing
# against Mesa's own pack functions (gen_pack_header.py's), and kmd.lisp against Mesa's i915_drm.h.
set(i915_t ${CMAKE_CURRENT_LIST_DIR})
set(i915_src ${PROJECT_SOURCE_DIR}/src/isa/i915)
foreach(m cfl tgl)
    string(TOUPPER ${m} M)
    set(XSPE_I915_${M} ${i915_src}/package.lisp ${i915_src}/model/${m}.lisp ${i915_src}/genxml.lisp
        ${i915_src}/gen/structs.lisp ${i915_src}/gen/cmds.lisp ${i915_src}/gen/mmio.lisp ${i915_src}/defeu.lisp
        ${i915_src}/gen/eu.lisp ${i915_src}/kmd.lisp)
    xspe_eval_test(i915_tables_${m} ${XSPE_CORE} ${XSPE_I915_${M}} ${i915_t}/tables.lisp)
    xspe_eval_test(i915_eu_${m} ${XSPE_CORE} ${XSPE_I915_${M}} ${i915_t}/eu.lisp)
endforeach()
# the kernel's interface does not depend on the model
xspe_eval_test(i915_kmd ${XSPE_CORE} ${XSPE_I915_CFL} ${i915_t}/kmd.lisp)
# what the lookups refuse, each with the value given and what the generation has (cfl)
foreach(r cmd field fit enum op)
    xspe_eval_test(i915_refuse_${r} ${XSPE_CORE} ${XSPE_I915_CFL} ${i915_t}/refuse-${r}.lisp)
endforeach()
if(XSPE_REGEN AND TARGET i915gen)
    add_test(NAME i915_regen
        COMMAND ${CMAKE_COMMAND} -DI915GEN=$<TARGET_FILE:i915gen> "-DARGS=${XSPE_I915GEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/i915_regen -DREF=${i915_src}/gen -P ${i915_t}/regen.cmake)
    # kmd.lisp's structs, numbers and constants against Mesa's i915_drm.h and drm.h, on this host's OS
    add_test(NAME i915_kmd_layout
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> ${XSPE_CC_ARG} -DDRMINC=${XSPE_MESA_DIR}/include/drm-uapi
            "-DINPUT=${XSPE_CORE};${XSPE_I915_CFL};${i915_t}/kmdlayout.lisp"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/i915_kmd_layout -P ${i915_t}/kmdlayout.cmake)
    # every command's, struct's and register's length, header, MMIO offset and top-level field bits against
    # Mesa's pack functions (gen_pack_header.py run on the generation's genxml)
    find_program(XSPE_PYTHON3 python3)
    if(XSPE_PYTHON3)
        set(i915_xml_cfl gen90.xml)
        set(i915_xml_tgl gen120.xml)
        foreach(m cfl tgl)
            string(TOUPPER ${m} M)
            add_test(NAME i915_pack_${m}
                COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> ${XSPE_CC_ARG} -DPYTHON=${XSPE_PYTHON3}
                    -DMESA=${XSPE_MESA_DIR} -DXML=${i915_xml_${m}}
                    "-DINPUT=${XSPE_CORE};${XSPE_I915_${M}};${i915_t}/packjudge.lisp"
                    -DOUT=${CMAKE_CURRENT_BINARY_DIR}/i915_pack_${m} -P ${i915_t}/packjudge.cmake)
        endforeach()
    endif()
endif()
