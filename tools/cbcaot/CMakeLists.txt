# SPDX-License-Identifier: GPL-3.0-or-later
# cbcaot: a C bitcode program ahead of time (src/rec/aot.lisp): IMAGE, made by xcc --native --exe, to an ELF
# object of the cbcx86 pair's blocks. The runtime an object links with (runtime.lisp, runtime.c), lowered in
# the native memory mode (XSPE_CBC_NATIVE, CTIL_WMEM_NATIVE): cbcaot_rt with its main and the resolute, for an
# image with an entry; cbcaot_lib without them, for a host program (a kit's resolute) that enters an image
# without one through its thunks. The object calls by SysV: x86-64 hosts with the unix resolute only. Built
# with tools/xcc (-DXSPE_BUILD_XCC=ON).
if(NOT CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64|amd64)$" OR NOT XSPE_PLATFORM STREQUAL "unix" OR WIN32)
    return()
endif()
set(cbcaot_gen ${CMAKE_CURRENT_BINARY_DIR})
configure_file(model.lisp.in ${cbcaot_gen}/model.lisp @ONLY)
set(cbcaot_base ${XSPE_CORE} ${cbcaot_gen}/model.lisp ${PROJECT_SOURCE_DIR}/src/lib/package.lisp
    ${PROJECT_SOURCE_DIR}/src/lib/hosts.lisp ${PROJECT_SOURCE_DIR}/src/run/package.lisp
    ${PROJECT_SOURCE_DIR}/src/run/hosts.lisp ${XSPE_CBC})
set(cbcaot_lisp ${cbcaot_base} ${XSPE_X86} ${XSPE_ISEL_CORE} ${XSPE_ISEL_X86} ${XSPE_ISEL_CBCX86})
foreach(f package regmap cbcx86m hosts emit vec space gen block lcode guest place cbcx86 elfout aot)
    list(APPEND cbcaot_lisp ${PROJECT_SOURCE_DIR}/src/rec/${f}.lisp)
endforeach()
list(APPEND cbcaot_lisp ${CMAKE_CURRENT_SOURCE_DIR}/main.lisp)
set(cbcaot_lib_lisp ${cbcaot_base} ${CMAKE_CURRENT_SOURCE_DIR}/runtime.lisp)
set(cbcaot_rt_lisp ${cbcaot_lib_lisp} ${CMAKE_CURRENT_SOURCE_DIR}/runtime-main.lisp)
foreach(t cbcaot cbcaot_rt cbcaot_lib)
    add_custom_command(OUTPUT ${cbcaot_gen}/${t}.c
        COMMAND ${CMAKE_COMMAND} -E env CTIL_WORKERS=${XSPE_CTIL_WORKERS} XSPE_SEARCH_CACHE=${xspe_search_cache}
            $<TARGET_FILE:ctil> --emit ${cbcaot_gen}/${t}.c ${xspe_ctil_cache_args} --prefix ${XSPE_PREFIX}
            ${${t}_lisp}
        DEPENDS ctil ${${t}_lisp} ${PROJECT_SOURCE_DIR}/tools/ctil/lisp/prelude.lisp
        COMMENT "ctil: ${t} to C"
        VERBATIM)
endforeach()
add_executable(cbcaot ${cbcaot_gen}/cbcaot.c ${xspe_rt}/unix/unix.c ${xspe_rt}/unix/media.c)
add_library(cbcaot_rt STATIC ${cbcaot_gen}/cbcaot_rt.c runtime.c ${xspe_rt}/unix/unix.c ${xspe_rt}/unix/media.c)
add_library(cbcaot_lib STATIC ${cbcaot_gen}/cbcaot_lib.c runtime.c)
find_package(Threads REQUIRED)
foreach(t cbcaot cbcaot_rt cbcaot_lib)
    target_compile_definitions(${t} PRIVATE CTIL_PREFIX=${XSPE_PREFIX} "CTIL_ENV_PREFIX=\"${xspe_env_prefix}_\"")
    target_include_directories(${t} PRIVATE ${xspe_rt}/common ${xspe_rt}/unix ${XSPE_GEN_DIR})
    target_compile_options(${t} PRIVATE ${XSPE_HOST_C_FLAGS})
    target_link_libraries(${t} PRIVATE m Threads::Threads)
endforeach()
target_compile_definitions(cbcaot_rt PRIVATE CTIL_WMEM_NATIVE=1)
target_compile_definitions(cbcaot_lib PRIVATE CTIL_WMEM_NATIVE=1)
target_include_directories(cbcaot_rt PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_include_directories(cbcaot_lib PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
# the generated C: what it does not use is normal; the runtime's host functions declared for it
set_source_files_properties(${cbcaot_gen}/cbcaot.c PROPERTIES COMPILE_OPTIONS
    "-Wno-unused-variable;-Wno-unused-label;-Wno-unused-parameter;-Wno-unused-function;-Wno-unused-but-set-variable")
set_source_files_properties(${cbcaot_gen}/cbcaot_rt.c ${cbcaot_gen}/cbcaot_lib.c PROPERTIES COMPILE_OPTIONS
    "-Wno-unused-variable;-Wno-unused-label;-Wno-unused-parameter;-Wno-unused-function;-Wno-unused-but-set-variable;-include;${CMAKE_CURRENT_SOURCE_DIR}/runtime.h")
