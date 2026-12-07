# SPDX-License-Identifier: GPL-3.0-or-later
# The Opus decoder ([RFC6716], README.md), in load order. Not in every build:
# src/files.cmake keeps the list in XSPE_OPUS, for the machines and tests that use it.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/fixq.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ecdec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/packet.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/silktab.lisp
    ${CMAKE_CURRENT_LIST_DIR}/silkres.lisp
    ${CMAKE_CURRENT_LIST_DIR}/silkdec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/silkexc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/silkpar.lisp
    ${CMAKE_CURRENT_LIST_DIR}/silksyn.lisp
    ${CMAKE_CURRENT_LIST_DIR}/silkplc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/celttab.lisp
    ${CMAKE_CURRENT_LIST_DIR}/celtdec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/celtnrg.lisp
    ${CMAKE_CURRENT_LIST_DIR}/celtalo.lisp
    ${CMAKE_CURRENT_LIST_DIR}/celtpvq.lisp
    ${CMAKE_CURRENT_LIST_DIR}/celtsyn.lisp
    ${CMAKE_CURRENT_LIST_DIR}/celtplc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/opusdec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/opusms.lisp)
