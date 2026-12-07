# SPDX-License-Identifier: GPL-3.0-or-later
# Intel's GPUs (src/isa/i915): the genxml tables and the EU's encodings on every model (one a generation, gen 4 to
# Xe3P), and the kernel's interface, whatever XSPE_I915_MODEL the build loads. In REGEN mode (Mesa's tarball
# fetched): the committed gen/ against a fresh i915gen run, every command's, struct's and register's packing
# against Mesa's own pack functions (gen_pack_header.py's), and kmd.lisp against Mesa's i915_drm.h.
set(i915_t ${CMAKE_CURRENT_LIST_DIR})
set(i915_src ${PROJECT_SOURCE_DIR}/src/isa/i915)
# each model and its genxml files (the generation's, its ray-tracing one where it has one)
set(i915_models i965 g4x ilk snb ivb hsw bdw cfl icl tgl mtl lnl ptl nvl)
set(i915_xml_i965 gen40.xml)
set(i915_xml_g4x gen45.xml)
set(i915_xml_ilk gen50.xml)
set(i915_xml_snb gen60.xml)
set(i915_xml_ivb gen70.xml)
set(i915_xml_hsw gen75.xml)
set(i915_xml_bdw gen80.xml)
set(i915_xml_cfl gen90.xml)
set(i915_xml_icl gen110.xml)
set(i915_xml_tgl gen120.xml)
set(i915_xml_mtl gen125.xml gen125_rt.xml)
set(i915_xml_lnl xe2.xml xe2_rt.xml)
set(i915_xml_ptl xe3.xml xe3_rt.xml)
set(i915_xml_nvl xe3p.xml xe3p_rt.xml)
foreach(m ${i915_models})
    string(TOUPPER ${m} M)
    set(XSPE_I915_${M} ${i915_src}/package.lisp ${i915_src}/model/${m}.lisp ${i915_src}/genxml.lisp
        ${i915_src}/gen/structs.lisp ${i915_src}/gen/cmds.lisp ${i915_src}/gen/mmio.lisp ${i915_src}/defeu.lisp
        ${i915_src}/gen/eu.lisp ${i915_src}/kmd.lisp ${i915_src}/drm.lisp)
    xspe_eval_test(i915_tables_${m} ${XSPE_CORE} ${XSPE_I915_${M}} ${i915_t}/tables.lisp)
    xspe_eval_test(i915_eu_${m} ${XSPE_CORE} ${XSPE_I915_${M}} ${i915_t}/eu.lisp)
endforeach()
# the kernel's interface does not depend on the model
xspe_eval_test(i915_kmd ${XSPE_CORE} ${XSPE_I915_CFL} ${i915_t}/kmd.lisp)
# the freebsd-drm host's steps against the reference kernel: the smoke batch (MI_STORE_DATA_IMM) run and read back
xspe_eval_test(i915_drm ${XSPE_CORE} ${XSPE_I915_CFL} ${i915_t}/smoke.lisp ${i915_t}/drm.lisp)
# the same on the xe driver (the model lnl, Xe2): DEVICE_QUERY, a VM, a queue, binds, syncobj waits
xspe_eval_test(i915_drm_xe ${XSPE_CORE} ${XSPE_I915_LNL} ${i915_t}/smoke.lisp ${i915_t}/drmxe.lisp)
# the presenter's fill (src/present/i9frame.lisp) against the reference kernel: its batches checked and run
xspe_eval_test(i915_fill ${XSPE_CORE} ${XSPE_I915_CFL} ${PROJECT_SOURCE_DIR}/src/present/i9pkg.lisp
    ${PROJECT_SOURCE_DIR}/src/present/vdhosts.lisp ${PROJECT_SOURCE_DIR}/src/present/i9frame.lisp ${i915_t}/fill.lisp)
# the same program as C with the unix resolute, for the device (not a ctest: src/isa/i915/README.md, "The
# freebsd-drm host", runs it): build the target i915_smoke, run build/tests/i915_smoke
add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/i915_smoke.c
    COMMAND ctil --emit ${CMAKE_CURRENT_BINARY_DIR}/i915_smoke.c --prefix ${XSPE_PREFIX} -R unix ${XSPE_CORE}
        ${XSPE_I915_CFL} ${i915_t}/smoke.lisp
    DEPENDS ctil ${XSPE_CORE} ${XSPE_I915_CFL} ${i915_t}/smoke.lisp
    COMMENT "the i915 smoke run's C")
set(i915_rt ${PROJECT_SOURCE_DIR}/tools/ctil/resolute)
add_executable(i915_smoke EXCLUDE_FROM_ALL ${CMAKE_CURRENT_BINARY_DIR}/i915_smoke.c ${i915_rt}/unix/unix.c
    ${i915_rt}/unix/media.c)
target_include_directories(i915_smoke PRIVATE ${i915_rt}/common ${i915_rt}/unix)
target_compile_definitions(i915_smoke PRIVATE CTIL_PREFIX=${XSPE_PREFIX})
target_compile_options(i915_smoke PRIVATE -w)
target_link_libraries(i915_smoke PRIVATE m pthread)
# the presenter's fill on the device, in growing steps (not a ctest): build the target i915_filldev
set(i915_present ${PROJECT_SOURCE_DIR}/src/present/i9pkg.lisp ${PROJECT_SOURCE_DIR}/src/present/vdhosts.lisp
    ${PROJECT_SOURCE_DIR}/src/present/i9frame.lisp)
add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/i915_filldev.c
    COMMAND ctil --emit ${CMAKE_CURRENT_BINARY_DIR}/i915_filldev.c --prefix ${XSPE_PREFIX} -R unix,screen ${XSPE_CORE}
        ${XSPE_I915_CFL} ${i915_present} ${i915_t}/filldev.lisp
    DEPENDS ctil ${XSPE_CORE} ${XSPE_I915_CFL} ${i915_present} ${i915_t}/filldev.lisp
    COMMENT "the i915 fill run's C")
add_executable(i915_filldev EXCLUDE_FROM_ALL ${CMAKE_CURRENT_BINARY_DIR}/i915_filldev.c ${i915_rt}/unix/unix.c
    ${i915_rt}/unix/media.c ${i915_rt}/screen/screen.c)
target_include_directories(i915_filldev PRIVATE ${i915_rt}/common ${i915_rt}/unix ${i915_rt}/screen ${i915_rt}/sdl3)
target_compile_definitions(i915_filldev PRIVATE CTIL_PREFIX=${XSPE_PREFIX} CTIL_SDL3_NO_VULKAN)
target_compile_options(i915_filldev PRIVATE -w)
target_link_libraries(i915_filldev PRIVATE m pthread)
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
        foreach(m ${i915_models})
            string(TOUPPER ${m} M)
            string(REPLACE ";" "," xml "${i915_xml_${m}}")
            add_test(NAME i915_pack_${m}
                COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> ${XSPE_CC_ARG} -DPYTHON=${XSPE_PYTHON3}
                    -DMESA=${XSPE_MESA_DIR} -DXML=${xml}
                    "-DINPUT=${XSPE_CORE};${XSPE_I915_${M}};${i915_t}/packjudge.lisp"
                    -DOUT=${CMAKE_CURRENT_BINARY_DIR}/i915_pack_${m} -P ${i915_t}/packjudge.cmake)
        endforeach()
    endif()
endif()
