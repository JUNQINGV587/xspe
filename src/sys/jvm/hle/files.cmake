# SPDX-License-Identifier: GPL-3.0-or-later
# The JVM's HLE (src/sys/jvm/machine.cmake's XSPE_MACHINE_HLE_AREAS): the
# Java SE class library's few classes and natives. The loader, the
# instructions and the run loop (src/sys/jvm) do not depend on it: they
# call its hooks (link.lisp), which do nothing without it.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/javase.lisp)
