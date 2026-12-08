# SPDX-License-Identifier: GPL-3.0-or-later
# The NVMe controller's description (src/dev/nvme), in every build: no machine
# maps one yet, so the tests take the baseline device's files, the PCI
# interrupts' (src/dev/pci), the medium's (src/dev/blk) and the controller's (a controller of the test's own, its
# memory the test's). dev_nvme evaluates tests/dev/nvme/nvme.lisp with its
# image as a reference host file; lower_dev_nvme lowers the same file to C
# and runs it on the image written below, which its argument names: the
# same output but the eval test's exit line.
set(xspe_nvme_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/dev/dev/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/dev/pci/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/dev/blk/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/dev/nvme/files.cmake)
set(xspe_nvme_files ${XSPE_LISP})
set(XSPE_LISP ${xspe_nvme_saved})
xspe_eval_test(dev_nvme ${XSPE_CORE} ${XSPE_LIB} ${xspe_nvme_files} ${CMAKE_CURRENT_LIST_DIR}/nvme.lisp
    ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
# the image: A-Z, a-z, 0-9 again and again (the test's PAT), 64 KiB
set(xspe_nvme_dir ${CMAKE_CURRENT_BINARY_DIR}/dev_nvme)
string(REPEAT "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789" 1058 xspe_nvme_text)
string(SUBSTRING "${xspe_nvme_text}" 0 65536 xspe_nvme_disk)
file(WRITE ${xspe_nvme_dir}/disk.img "${xspe_nvme_disk}")
add_test(NAME lower_dev_nvme
    COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
        -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower
        "-DINPUT=${XSPE_CORE};${XSPE_LIB};${xspe_nvme_files};${CMAKE_CURRENT_LIST_DIR}/nvme.lisp"
        "-DARGS=${xspe_nvme_dir}/disk.img"
        -DNAME=dev_nvme -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_dev_nvme.out ${xspe_golden_args}
        -P ${xspe_tests}/lowcmp.cmake)
set_tests_properties(lower_dev_nvme PROPERTIES LABELS golden)
