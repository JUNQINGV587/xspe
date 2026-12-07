# SPDX-License-Identifier: GPL-3.0-or-later
# The Opus decoder (src/lib/opus). Its fixed-point primitives against their meaning and the reference's hashes,
# lowered (and in ECL under the oracle).
set(opus_lisp ${XSPE_CORE} ${XSPE_LIB} ${XSPE_OPUS})
xspe_lower_run(opus_fixq opus_fixq ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/fixq.lisp)
# With XSPE_OPUS_VECTORS (cmake/opus.cmake): the vectors against the SHA-1s of RFC 8251 section 11, opus_compare.c
# of RFC 6716 (the judge of section 6) built from the extracted source and checked on a vector against itself, and
# the vectors' packets as the .bit reader of the decoder's tests reads them.
if(XSPE_OPUS_VECTOR_DIR)
    set(opus_vec ${XSPE_OPUS_VECTOR_DIR}/testvector)
    add_test(NAME opus_vectors_sha1 COMMAND ${CMAKE_COMMAND} -DDIR=${XSPE_OPUS_VECTOR_DIR}
        -P ${CMAKE_CURRENT_LIST_DIR}/sha1.cmake)
    add_executable(opus_compare ${XSPE_OPUS_REF_DIR}/src/opus_compare.c)
    target_link_libraries(opus_compare PRIVATE m)
    target_compile_options(opus_compare PRIVATE -w)
    add_test(NAME opus_compare_self COMMAND opus_compare -s -r 48000 ${opus_vec}01.dec ${opus_vec}01.dec)
    set_tests_properties(opus_compare_self PROPERTIES PASS_REGULAR_EXPRESSION "quality metric: 100.0 %")
    set(opus_bits)
    foreach(v 01 02 03 04 05 06 07 08 09 10 11 12)
        list(APPEND opus_bits ${opus_vec}${v}.bit)
    endforeach()
    set(args -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} "${XSPE_CC_ARG}"
        -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower)
    set(opus_bitread ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/bitfile.lisp ${CMAKE_CURRENT_LIST_DIR}/bitread.lisp)
    add_test(NAME opus_bitread
        COMMAND ${CMAKE_COMMAND} ${args} "-DINPUT=${opus_bitread}" "-DARGS=${opus_bits}" -DNAME=opus_bitread
            -DEXPECTED=${XSPE_GOLDEN_DIR}/opus_bitread.out ${xspe_golden_args} -P ${xspe_tests}/lowcmp.cmake)
    set_tests_properties(opus_bitread PROPERTIES LABELS "golden;opus")
endif()
