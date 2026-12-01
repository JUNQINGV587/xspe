# SPDX-License-Identifier: GPL-3.0-or-later
# AMD RDNA (gfx10), the shader ISA of the PS5's GPU (src/isa/rdna/README.md):
# a stub. The state of a wave, the encoding families of RDNA 2's guide
# (formats.lisp) and the run-time classifier of a first dword; the opcode
# table (gen/opcodes.lisp) is to be generated, and nothing has semantics
# yet.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defrdna.lisp
    ${CMAKE_CURRENT_LIST_DIR}/formats.lisp)
if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/gen/opcodes.lisp)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/gen/opcodes.lisp)
endif()
