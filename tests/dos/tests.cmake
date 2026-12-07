# SPDX-License-Identifier: GPL-3.0-or-later
# Programs for MS-DOS (the dos resolute under the loader XSPE.COM, tools/dosload), run in 86Box under
# FreeDOS: what they write to port 0xE9 against golden files. Registered only when the loader is built
# and the inputs are given: an 86Box with [OPTN64]'s dos/86box.patch (port 0xE9 to a file, the exit
# port 0xEA), its ROM folder, and the FreeDOS 1.4 Lite USB zip (the boot disk is made from it, under
# XSPE_DOS_CACHE; nothing of it goes into the tree).
include(${xspe_tests}/input.cmake)
xspe_test_input(XSPE_86BOX FILEPATH "an 86Box binary with tools/dosload's debug ports (86box.patch of [OPTN64])" dos_hello lower_x87_dos lower_fltdiff_dos lower_hostmem_dos lower_fmalias_dos dos_vdcard)
xspe_test_input(XSPE_86BOX_ROMS PATH "86Box's ROM folder" dos_hello lower_x87_dos lower_fltdiff_dos lower_hostmem_dos lower_fmalias_dos dos_vdcard)
xspe_test_input(XSPE_FREEDOS_ZIP FILEPATH "FreeDOS 1.4 Lite USB (FD14-LiteUSB.zip)" dos_hello lower_x87_dos lower_fltdiff_dos lower_hostmem_dos lower_fmalias_dos dos_vdcard)
set(XSPE_DOS_CACHE "$ENV{HOME}/.cache/xspe-dos" CACHE PATH "where the DOS tests keep their disks (not tmpfs: they are large)")
find_program(XSPE_PYTHON3 python3)
if(XSPE_86BOX_GIVEN AND XSPE_86BOX_ROMS_GIVEN AND XSPE_FREEDOS_ZIP_GIVEN AND XSPE_DOSLOAD AND XSPE_PYTHON3
        AND EXISTS /usr/lib32/libcompiler_rt.a)
    # a host file of 297900 bytes with a known pattern: read through the loader's file mapping (X_MAPFILE)
    set(dos_data ${CMAKE_CURRENT_BINARY_DIR}/dos/data.bin)
    string(REPEAT "xspe-dos 0123456789abcdef ABCDEFGHIJKLMNOPQRSTUV-\n" 5958 dos_text)
    file(MAKE_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/dos)
    file(WRITE ${dos_data} "${dos_text}")
    set(dos_args -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} -DCC=${CMAKE_C_COMPILER} -DLLD=${XSPE_LLD}
        -DLIBDIR=/usr/lib32 -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DLOADER=${XSPE_DOSLOAD}
        -DDOS86=${PROJECT_SOURCE_DIR}/tools/dosload/dos86.py -DPYTHON=${XSPE_PYTHON3} -DBOX=${XSPE_86BOX}
        -DROMS=${XSPE_86BOX_ROMS} -DFREEDOS=${XSPE_FREEDOS_ZIP} -DCACHE=${XSPE_DOS_CACHE}
        -DOUT=${CMAKE_CURRENT_BINARY_DIR}/dos ${xspe_golden_args})
    set(dos_hello_in ${XSPE_CORE} ${PROJECT_SOURCE_DIR}/src/lib/package.lisp ${PROJECT_SOURCE_DIR}/src/lib/util.lisp
        ${PROJECT_SOURCE_DIR}/src/lib/gstruct.lisp ${PROJECT_SOURCE_DIR}/src/lib/hosts.lisp
        ${PROJECT_SOURCE_DIR}/src/run/package.lisp ${PROJECT_SOURCE_DIR}/src/run/hosts.lisp ${xspe_tests}/dos/hello.lisp)
    add_test(NAME dos_hello
        COMMAND ${CMAKE_COMMAND} ${dos_args} "-DINPUT=${dos_hello_in}" -DNAME=hello
            "-DARGS=alpha;beta-gamma;@1" -DDATA=${dos_data} -DSTATUS=3
            -DEXPECTED=${XSPE_GOLDEN_DIR}/dos_hello.out -P ${xspe_tests}/doscmp.cmake)
    # the x87 cases (tests/lower/x87.lisp) on the i486 under DOS: the resolute sets the precision control
    add_test(NAME lower_x87_dos
        COMMAND ${CMAKE_COMMAND} ${dos_args} "-DINPUT=${XSPE_CORE};${xspe_tests}/lower/x87.lisp" -DNAME=x87
            -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_x87.out -P ${xspe_tests}/doscmp.cmake)
    # the IEEE primitives on the i486 under DOS (tests/core/fltdiff.lisp): fmaf, sqrt, sqrtf and the
    # rest of dosrt.c's math.h, with no SSE (the host's 32-bit libm.a has it). (fltdir.lisp's cases
    # take longer than 15 minutes on the 486 in 86Box: not here.)
    add_test(NAME lower_fltdiff_dos
        COMMAND ${CMAKE_COMMAND} ${dos_args} "-DINPUT=${XSPE_CORE};${flt_cases};${xspe_tests}/core/fltdiff.lisp"
            -DNAME=fltdiff -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_fltdiff.out -P ${xspe_tests}/doscmp.cmake)
    set_tests_properties(lower_fltdiff_dos PROPERTIES FIXTURES_REQUIRED flt_cases)
    # guest memory in the window (tests/core/hostmem.lisp): host-mem-zero gives whole pages back to
    # the loader (X_DISCARD), which come again as zero pages
    add_test(NAME lower_hostmem_dos
        COMMAND ${CMAKE_COMMAND} ${dos_args}
            "-DINPUT=${XSPE_CORE};${xspe_tests}/core/hostmem-window.lisp;${xspe_tests}/core/hostmem.lisp"
            -DNAME=hostmem -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_hostmem_window.out -P ${xspe_tests}/doscmp.cmake)
    # two views of guest memory's pages (tests/core/fmalias.lisp): the loader's page tables show a frame
    # twice (X_ALIAS); the same output as the reference's and the unix resolute's
    add_test(NAME lower_fmalias_dos
        COMMAND ${CMAKE_COMMAND} ${dos_args} "-DINPUT=${XSPE_CORE};${xspe_tests}/core/fmalias.lisp"
            -DNAME=fmalias -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_fmalias.out -P ${xspe_tests}/doscmp.cmake)
    # the Voodoo2 found (PCI configuration mechanism #2 on this board), set up, swapped
    add_test(NAME dos_vdcard
        COMMAND ${CMAKE_COMMAND} ${dos_args} "-DINPUT=${XSPE_CORE};${XSPE_VOODOO};${xspe_tests}/dos/vdcard.lisp"
            -DNAME=vdcard -DVOODOO=ON -DEXPECTED=${XSPE_GOLDEN_DIR}/dos_vdcard.out -P ${xspe_tests}/doscmp.cmake)
    # one 86Box at a time: they share the data disk's lock and the machine is slow
    set_tests_properties(dos_hello lower_x87_dos lower_fltdiff_dos lower_hostmem_dos lower_fmalias_dos dos_vdcard
    PROPERTIES
        LABELS "golden;dos" TIMEOUT 1200 RESOURCE_LOCK xspe_86box)
endif()

# The game run of a DOS build (XSPE_PLATFORM=dos) of the N64: the cartridge XSPE_TEST_N64_ROM booted in
# 86Box on the 486 (16 MiB, 64 MiB for the recompiler's block table in a build with it: the default on
# IA-32; the Voodoo2 showing the frames), 60 frames, the run's lines, the ms a
# frame and the last frame's hash (tools/dosload/bench.py). The DOS builds are measured in hle
# (XSPE_MODE=hle, the machine's default).
if(XSPE_PLATFORM STREQUAL "dos" AND XSPE_MACHINE STREQUAL "n64" AND TARGET ${XSPE_PREFIX} AND XSPE_TEST_N64_ROM_GIVEN
        AND XSPE_86BOX_GIVEN AND XSPE_86BOX_ROMS_GIVEN AND XSPE_FREEDOS_ZIP_GIVEN AND XSPE_DOSLOAD AND XSPE_PYTHON3)
    if(NOT XSPE_MODE STREQUAL "hle")
        message(STATUS "gamerun_n64_dos: XSPE_MODE=${XSPE_MODE}; the DOS game run is measured in hle")
    endif()
    if(XSPE_MACHINE_INTERP)
        set(xspe_n64_dos_kib 16384)
    else()
        set(xspe_n64_dos_kib 65536)
    endif()
    add_custom_target(gamerun_n64_dos
        COMMAND ${CMAKE_COMMAND} -E env XSPE_86BOX=${XSPE_86BOX} XSPE_86BOX_ROMS=${XSPE_86BOX_ROMS}
            FREEDOS_ZIP=${XSPE_FREEDOS_ZIP} XSPE_DOS_CACHE=${XSPE_DOS_CACHE}
            ${XSPE_PYTHON3} ${PROJECT_SOURCE_DIR}/tools/dosload/bench.py --loader ${XSPE_DOSLOAD}
            --mem ${xspe_n64_dos_kib} -o ${CMAKE_BINARY_DIR}/gamerun_n64_dos $<TARGET_FILE:${XSPE_PREFIX}> ${XSPE_TEST_N64_ROM} 60
        DEPENDS ${XSPE_PREFIX} dosload USES_TERMINAL VERBATIM)
endif()
