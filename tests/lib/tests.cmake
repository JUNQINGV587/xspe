# SPDX-License-Identifier: GPL-3.0-or-later
# The media layer (src/lib/media.lisp, tools/ctil/resolute/unix/media.c) against FFmpeg's own decoder and a known
# picture, in a build
# with FFmpeg (XSPE_WITH_FFMPEG, cmake/ffmpeg.cmake).
if(TARGET FFmpeg::avcodec)
    add_executable(media_ffmpeg ${CMAKE_CURRENT_LIST_DIR}/media_ffmpeg.c
        ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/unix/media.c)
    target_compile_definitions(media_ffmpeg PRIVATE CTIL_PREFIX=${XSPE_PREFIX} CTIL_HAVE_FFMPEG
        "CTIL_ENV_PREFIX=\"KIT_\"")
    target_include_directories(media_ffmpeg PRIVATE ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/common
        ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/unix)
    target_link_libraries(media_ffmpeg PRIVATE FFmpeg::avcodec FFmpeg::swscale)
    add_test(NAME media_ffmpeg COMMAND media_ffmpeg)
endif()
# The loopback network (src/lib/loopnet.lisp): streams and datagrams on 127.0.0.1, the ring's limit, a close, a
# shutdown, a full backlog and each refusal, evaluated and lowered (both print the same).
set(lib_loopnet ${XSPE_CORE} ${XSPE_LIB} ${CMAKE_CURRENT_LIST_DIR}/loopnet.lisp)
xspe_eval_test(lib_loopnet ${lib_loopnet} ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
xspe_lower_run(lower_lib_loopnet lib_loopnet ${lib_loopnet})
# The XDVDFS reader (src/lib/xdvdfs.lisp) on an XISO the test makes: lookups by name and path, the refusals, the
# preorder walk, the reads, an image that is not one.
xspe_eval_test(lib_xdvdfs ${XSPE_CORE} ${XSPE_LIB} ${CMAKE_CURRENT_LIST_DIR}/xdvdfs.lisp)
# the Opus decoder's own (src/lib/opus)
include(${CMAKE_CURRENT_LIST_DIR}/opus/tests.cmake)
# The network state (src/lib/net.lisp) on its loop backend: the refusals of an open, streams on 127.0.0.1 and ::1,
# datagrams with their sender, the options and their kinds, the timeval checks, the poll set, the address classes,
# every id taken; evaluated and lowered (both print the same). On `off': each open is ENETDOWN.
set(lib_net ${XSPE_CORE} ${XSPE_LIB} ${CMAKE_CURRENT_LIST_DIR}/net.lisp)
xspe_eval_test(lib_net ${lib_net} ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
xspe_lower_run(lower_lib_net lib_net ${lib_net})
xspe_eval_test(lib_net_off ${XSPE_CORE} ${XSPE_LIB} ${CMAKE_CURRENT_LIST_DIR}/netoff.lisp ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
# The host backend's glue (src/lib/nethost.lisp) in a build with net-host (netbld.lisp, right after core), on the
# reference bodies of its HOST-NET- functions (the loopback stack): the addresses in and out, IPv4 and IPv6, the
# tick and what it wakes, lan's reach, what is said once, the reset of each host socket at a state's load
xspe_eval_test(lib_net_ref ${XSPE_CORE} ${CMAKE_CURRENT_LIST_DIR}/netbld.lisp ${XSPE_LIB}
    ${CMAKE_CURRENT_LIST_DIR}/netref.lisp ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
