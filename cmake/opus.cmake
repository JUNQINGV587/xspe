# SPDX-License-Identifier: GPL-3.0-or-later
# The inputs of the Opus decoder's conformance tests (src/lib/opus, tests/lib/opus): the text of [RFC6716], whose
# Appendix A holds the reference source with opus_compare.c (the judge that section 6 names), and the test vectors of
# [RFC8251] section 11 ([OPUSVEC]). Both are pinned in cpmfile.json and kept in the package cache; what is extracted
# from them goes into <build>/opus. Public test data, never in git. Off by default (the vectors are 75 MB):
#   XSPE_OPUS_REF_DIR      the source of Appendix A (RFC 6716 A.1: the lines that start "   ###", base64, a gzip tar)
#   XSPE_OPUS_VECTOR_DIR   the vectors: testvectorNN.bit, testvectorNN.dec and testvectorNNm.dec, NN 01 to 12
# With the source, tools/opusgen makes the decoder's tables (src/lib/opus/gen/*.lisp, committed) from it again: the
# target opus_gen writes them, and the test opus_gen_regen requires the committed files to be identical.
include_guard(GLOBAL)
option(XSPE_OPUS_VECTORS "fetch RFC 6716 and the Opus test vectors of RFC 8251, and add the Opus decoder's conformance tests (tests/lib/opus)" OFF)
set(XSPE_OPUS_REF_DIR "")
set(XSPE_OPUS_VECTOR_DIR "")
if(XSPE_OPUS_VECTORS)
    include(${CMAKE_CURRENT_LIST_DIR}/cpmfile.cmake)
    file(READ "${PROJECT_SOURCE_DIR}/cpmfile.json" xspe_opus_json)
    xspe_cpm_file("${xspe_opus_json}" rfc6716 xspe_opus_rfc "the Opus conformance tests are not added")
    xspe_cpm_file("${xspe_opus_json}" opus-testvectors xspe_opus_vec "the Opus conformance tests are not added")
    set(xspe_opus_dir ${PROJECT_BINARY_DIR}/opus)
    if(xspe_opus_rfc AND xspe_opus_vec AND NOT EXISTS ${xspe_opus_dir}/extracted.stamp)
        find_program(XSPE_BASE64 base64 REQUIRED)
        file(STRINGS ${xspe_opus_rfc} xspe_opus_lines REGEX "^   ###")
        list(TRANSFORM xspe_opus_lines REPLACE "^   ###" "")
        list(JOIN xspe_opus_lines "\n" xspe_opus_b64)
        file(WRITE ${xspe_opus_dir}/opus.b64 "${xspe_opus_b64}\n")
        execute_process(COMMAND ${XSPE_BASE64} -d ${xspe_opus_dir}/opus.b64
            OUTPUT_FILE ${xspe_opus_dir}/opus-rfc6716.tar.gz RESULT_VARIABLE rc)
        file(SHA1 ${xspe_opus_dir}/opus-rfc6716.tar.gz xspe_opus_sha1)
        # the SHA-1 that RFC 6716 A.1 gives for the archive
        if(NOT rc EQUAL 0 OR NOT xspe_opus_sha1 STREQUAL "86a927223e73d2476646a1b933fcd3fffb6ecc8c")
            message(FATAL_ERROR "the source of RFC 6716 Appendix A did not extract (base64 ${rc}, SHA-1 ${xspe_opus_sha1})")
        endif()
        file(ARCHIVE_EXTRACT INPUT ${xspe_opus_dir}/opus-rfc6716.tar.gz DESTINATION ${xspe_opus_dir})
        file(ARCHIVE_EXTRACT INPUT ${xspe_opus_vec} DESTINATION ${xspe_opus_dir})
        file(TOUCH ${xspe_opus_dir}/extracted.stamp)
    endif()
    if(EXISTS ${xspe_opus_dir}/extracted.stamp)
        set(XSPE_OPUS_REF_DIR ${xspe_opus_dir}/opus-rfc6716)
        set(XSPE_OPUS_VECTOR_DIR ${xspe_opus_dir}/opus_newvectors)
        message(STATUS "Opus: RFC 6716's source in ${XSPE_OPUS_REF_DIR}, the vectors in ${XSPE_OPUS_VECTOR_DIR}")
        add_subdirectory(${PROJECT_SOURCE_DIR}/tools/opusgen)
        add_custom_target(opus_gen
            COMMAND opusgen --out ${PROJECT_SOURCE_DIR}/src/lib/opus/gen/silktab.lisp ${XSPE_OPUS_REF_DIR}
            COMMAND opusgen --celt --out ${PROJECT_SOURCE_DIR}/src/lib/opus/gen/celttab.lisp ${XSPE_OPUS_REF_DIR}
            COMMENT "opusgen: src/lib/opus/gen/silktab.lisp and celttab.lisp from RFC 6716's Appendix A")
    endif()
endif()
