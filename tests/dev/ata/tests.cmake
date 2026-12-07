# SPDX-License-Identifier: GPL-3.0-or-later
# The ATA channel's description (src/dev/ata), in every build: no machine maps
# one yet, so the tests take the baseline device's files, the medium's
# (src/dev/blk) and the channel's
# (channels of the test's own, its memory the test's). dev_ata evaluates
# tests/dev/ata/ata.lisp with its images as reference host files;
# lower_dev_ata lowers the same file to C and runs it on the images written
# below, which its two arguments name: the same output but the eval test's
# exit line.
set(xspe_ata_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/dev/dev/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/dev/blk/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/dev/ata/files.cmake)
set(xspe_ata_files ${XSPE_LISP})
set(XSPE_LISP ${xspe_ata_saved})
xspe_eval_test(dev_ata ${XSPE_CORE} ${XSPE_LIB} ${xspe_ata_files} ${CMAKE_CURRENT_LIST_DIR}/ata.lisp
    ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
# the images: A-Z, a-z, 0-9 again and again (the test's PAT), a disk of 64 KiB and an ISO of 21480 bytes
set(xspe_ata_dir ${CMAKE_CURRENT_BINARY_DIR}/dev_ata)
string(REPEAT "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789" 1058 xspe_ata_text)
string(SUBSTRING "${xspe_ata_text}" 0 65536 xspe_ata_disk)
string(SUBSTRING "${xspe_ata_text}" 0 21480 xspe_ata_iso)
file(WRITE ${xspe_ata_dir}/disk.img "${xspe_ata_disk}")
file(WRITE ${xspe_ata_dir}/dvd.iso "${xspe_ata_iso}")
add_test(NAME lower_dev_ata
    COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
        -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower
        "-DINPUT=${XSPE_CORE};${XSPE_LIB};${xspe_ata_files};${CMAKE_CURRENT_LIST_DIR}/ata.lisp"
        "-DARGS=${xspe_ata_dir}/disk.img;${xspe_ata_dir}/dvd.iso"
        -DNAME=dev_ata -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_dev_ata.out ${xspe_golden_args}
        -P ${xspe_tests}/lowcmp.cmake)
set_tests_properties(lower_dev_ata PROPERTIES LABELS golden)
