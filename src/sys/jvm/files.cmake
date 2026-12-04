# SPDX-License-Identifier: GPL-3.0-or-later
# The Java Virtual Machine as a machine (src/sys/jvm/README.md): the
# class loading and linking around the instructions of src/isa/jvm,
# resolution, the run loop. Needs src/lib and src/isa/jvm before it. The
# class library's HLE is hle/ (an HLE area, machine.cmake).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/link.lisp
    ${CMAKE_CURRENT_LIST_DIR}/rt.lisp)
