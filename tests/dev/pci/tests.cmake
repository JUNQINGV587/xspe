# SPDX-License-Identifier: GPL-3.0-or-later
# A PCI function's interrupts (src/dev/pci), in every build: functions of the
# test's own, with no device behind them. dev_pci evaluates
# tests/dev/pci/pci.lisp (run.lisp its entry); lower_dev_pci lowers the same file to C and runs it:
# the same output but the eval test's exit line.
set(xspe_pci_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/dev/dev/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/dev/pci/files.cmake)
set(xspe_pci_files ${XSPE_LISP})
set(XSPE_LISP ${xspe_pci_saved})
xspe_eval_test(dev_pci ${XSPE_CORE} ${XSPE_LIB} ${xspe_pci_files} ${CMAKE_CURRENT_LIST_DIR}/pci.lisp
    ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
add_test(NAME lower_dev_pci
    COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
        -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower
        "-DINPUT=${XSPE_CORE};${XSPE_LIB};${xspe_pci_files};${CMAKE_CURRENT_LIST_DIR}/pci.lisp"
        -DNAME=dev_pci -DEXPECTED=${XSPE_GOLDEN_DIR}/lower_dev_pci.out ${xspe_golden_args}
        -P ${xspe_tests}/lowcmp.cmake)
set_tests_properties(lower_dev_pci PROPERTIES LABELS golden)
