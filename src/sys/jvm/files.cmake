# SPDX-License-Identifier: GPL-3.0-or-later
# The HLE runtime of the Java Virtual Machine (src/isa/jvm): the classes
# it builds in, one class file loaded and linked, resolution and the
# native methods (src/sys/jvm/README.md). Needs src/lib and src/isa/jvm
# before it.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/link.lisp
    ${CMAKE_CURRENT_LIST_DIR}/rt.lisp)
