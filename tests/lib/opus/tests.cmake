# SPDX-License-Identifier: GPL-3.0-or-later
# The Opus decoder (src/lib/opus), lowered (and in ECL under the oracle): its fixed-point primitives against their
# meaning and the reference's hashes, the TOC byte and the framing of packets made for each rule of RFC 6716 3.4,
# and the range decoder against the encoder of ecenc.lisp. The golden lines of the last two are those of
# Appendix A's code on the same packets and symbols.
set(opus_lisp ${XSPE_CORE} ${XSPE_LIB} ${XSPE_OPUS})
xspe_lower_run(opus_fixq opus_fixq ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/fixq.lisp)
xspe_lower_run(opus_framing opus_framing ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/framing.lisp)
xspe_lower_run(opus_ecround opus_ecround ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/ecenc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ecround.lisp)
# With XSPE_OPUS_VECTORS (cmake/opus.cmake): the vectors against the SHA-1s of RFC 8251 section 11, opus_compare.c
# of RFC 6716 (the judge of section 6) built from the extracted source and checked on a vector against itself, and
# the vectors' packets as the .bit reader of the decoder's tests reads them, and as OPUS-PARSE frames them, every
# packet's symbols against the encoder's final range, the vectors decoded and judged, and the generated tables against
# their generator.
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
    set(opus_vecmodes ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/bitfile.lisp ${CMAKE_CURRENT_LIST_DIR}/vecmodes.lisp)
    add_test(NAME opus_vecmodes
        COMMAND ${CMAKE_COMMAND} ${args} "-DINPUT=${opus_vecmodes}" "-DARGS=${opus_bits}" -DNAME=opus_vecmodes
            -DEXPECTED=${XSPE_GOLDEN_DIR}/opus_vecmodes.out ${xspe_golden_args} -P ${xspe_tests}/lowcmp.cmake)
    set_tests_properties(opus_vecmodes PROPERTIES LABELS "golden;opus")
    # every packet through OPUS-DECODE, against the encoder's final range: each symbol of SILK, the redundancy and
    # CELT read
    set(opus_range ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/bitfile.lisp ${CMAKE_CURRENT_LIST_DIR}/range.lisp)
    add_test(NAME opus_range
        COMMAND ${CMAKE_COMMAND} ${args} "-DINPUT=${opus_range}" "-DARGS=${opus_bits}" -DNAME=opus_range
            -DEXPECTED=${XSPE_GOLDEN_DIR}/opus_range.out ${xspe_golden_args} -P ${xspe_tests}/lowcmp.cmake)
    set_tests_properties(opus_range PROPERTIES LABELS "golden;opus")
    # the vectors decoded by OPUS-DECODE at each rate and channel count: the final ranges, the SHA-1 of the PCM
    # (that of the fixed-point reference) and opus_compare's quality against the .dec files
    set(opus_decode ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/bitfile.lisp ${CMAKE_CURRENT_LIST_DIR}/decode.lisp)
    add_test(NAME opus_vectors
        COMMAND ${CMAKE_COMMAND} ${args} "-DINPUT=${opus_decode}" -DNAME=opus_decode -DVEC=${XSPE_OPUS_VECTOR_DIR}
            "-DVECTORS=01;02;03;04;05;06;07;08;09;10;11;12" -DCOMPARE=$<TARGET_FILE:opus_compare>
            -DEXPECTED=${XSPE_GOLDEN_DIR}/opus_vectors.out ${xspe_golden_args}
            -P ${CMAKE_CURRENT_LIST_DIR}/vectors.cmake)
    set_tests_properties(opus_vectors PROPERTIES LABELS "golden;opus")
    # the changes between CELT-only and SILK or hybrid with no redundant frame, which conceal the frame before
    # (celt_decode_lost, the SILK PLC): no vector has one, so these streams join packets of two vectors. Vectors 1
    # and 7 are CELT-only (7 from packet 996 and 1 from packet 993 in frames of 2.5 ms), 2 is SILK-only, 5 and 12
    # are hybrid. The SHA-1s are those of opus_demo of the fixed-point reference on the same joined streams
    add_test(NAME opus_transitions
        COMMAND ${CMAKE_COMMAND} ${args} "-DINPUT=${opus_decode}" -DNAME=opus_decode_tr -DVEC=${XSPE_OPUS_VECTOR_DIR}
            "-DVECTORS=" -DCOMPARE=$<TARGET_FILE:opus_compare>
            "-DSPLICES=joined20=01:0:200,02:0:100,01:200:100,05:0:100,01:300:100,02:100:50,05:100:50,01:400:50,07:0:100,12:0:40,07:100:40;joined2_5=02:0:100,07:996:50,05:0:100,07:1046:50,02:100:50,01:993:20,05:100:50,01:1013:20"
            -DEXPECTED=${XSPE_GOLDEN_DIR}/opus_transitions.out ${xspe_golden_args}
            -P ${CMAKE_CURRENT_LIST_DIR}/vectors.cmake)
    set_tests_properties(opus_transitions PROPERTIES LABELS "golden;opus")
    # the multistream decoder on packets made from the vectors (msdec.lisp): 4 streams (2 stereo) into 6 channels
    # at two rates, two mono streams with the channels swapped, one stereo stream into 4 channels with a channel
    # again and a silent one, and 255 mono streams from three vectors, the most a layout has
    set(opus_ms ${opus_lisp} ${CMAKE_CURRENT_LIST_DIR}/bitfile.lisp ${CMAKE_CURRENT_LIST_DIR}/msdec.lisp)
    add_test(NAME opus_ms
        COMMAND ${CMAKE_COMMAND} ${args} "-DINPUT=${opus_ms}" -DNAME=opus_msdec -DVEC=${XSPE_OPUS_VECTOR_DIR}
            "-DCASES=six48:48000:6:4:2:0.4.1.2.3.5:0:01,09;six16:16000:6:4:2:0.4.1.2.3.5:0:01,09;swap24:24000:2:2:0:1.0:0:08,10;dup8:8000:4:1:1:0.1.0.255:0:09;mono255:48000:255:255:0:id:50:05,06,12"
            -DEXPECTED=${XSPE_GOLDEN_DIR}/opus_ms.out ${xspe_golden_args} -P ${CMAKE_CURRENT_LIST_DIR}/ms.cmake)
    set_tests_properties(opus_ms PROPERTIES LABELS "golden;opus")
    # the committed tables against a fresh run of tools/opusgen on the extracted source
    add_test(NAME opus_gen_regen
        COMMAND ${CMAKE_COMMAND} "-DCMD=$<TARGET_FILE:opusgen>;--out;@OUT@;${XSPE_OPUS_REF_DIR}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/opusgen/silktab.lisp
            -DREF=${PROJECT_SOURCE_DIR}/src/lib/opus/gen/silktab.lisp
            -P ${PROJECT_SOURCE_DIR}/tests/regenfile.cmake)
    add_test(NAME opus_gen_regen_celt
        COMMAND ${CMAKE_COMMAND} "-DCMD=$<TARGET_FILE:opusgen>;--celt;--out;@OUT@;${XSPE_OPUS_REF_DIR}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/opusgen/celttab.lisp
            -DREF=${PROJECT_SOURCE_DIR}/src/lib/opus/gen/celttab.lisp
            -P ${PROJECT_SOURCE_DIR}/tests/regenfile.cmake)
endif()
