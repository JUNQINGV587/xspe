# SPDX-License-Identifier: GPL-3.0-or-later
# RDNA (src/isa/rdna): the decoder on the RDNA 2 table (the gfx1030 model's) and on RDNA 1's with the BVH
# instructions (gfx1013's), whatever XSPE_RDNA_MODEL the build loads, against itself and against llvm-mc's words;
# the committed gen/ against a fresh gcngen run (the families and opcodes from AMD's XML, RDNA 1's and RDNA 2's
# semantics from their guides), and every instruction of each model against llvm-mc's
# disassembler for that gfx (REGEN mode only).
set(rdna_t ${CMAKE_CURRENT_LIST_DIR})
set(rdna_src ${PROJECT_SOURCE_DIR}/src/isa/rdna)
set(XSPE_RDNA_GFX1030 ${rdna_src}/package.lisp ${rdna_src}/model/gfx1030.lisp ${rdna_src}/state.lisp
    ${rdna_src}/defrdna.lisp ${rdna_src}/gen/fmt-rdna2.lisp ${rdna_src}/formats.lisp ${rdna_src}/gen/rdna2.lisp
    ${rdna_src}/add/atc.lisp ${rdna_src}/decode.lisp
    ${rdna_src}/encode.lisp ${rdna_src}/elf.lisp ${rdna_src}/sem.lisp ${rdna_src}/gen/sem-rdna2.lisp ${rdna_src}/gen/unread-rdna2.lisp
    ${rdna_src}/cost.lisp ${rdna_src}/cost/amd/rdna2/navi22.lisp ${rdna_src}/rop.lisp
    ${rdna_src}/kmd.lisp ${rdna_src}/pm4.lisp)
set(XSPE_RDNA_GFX1033 ${rdna_src}/package.lisp ${rdna_src}/model/gfx1033.lisp ${rdna_src}/state.lisp
    ${rdna_src}/defrdna.lisp ${rdna_src}/gen/fmt-rdna2.lisp ${rdna_src}/formats.lisp ${rdna_src}/gen/rdna2.lisp
    ${rdna_src}/add/atc.lisp ${rdna_src}/decode.lisp
    ${rdna_src}/encode.lisp ${rdna_src}/elf.lisp ${rdna_src}/sem.lisp ${rdna_src}/gen/sem-rdna2.lisp ${rdna_src}/gen/unread-rdna2.lisp
    ${rdna_src}/cost.lisp ${rdna_src}/cost/amd/rdna2/navi22.lisp ${rdna_src}/rop.lisp
    ${rdna_src}/kmd.lisp ${rdna_src}/pm4.lisp)
set(XSPE_RDNA_GFX1013 ${rdna_src}/package.lisp ${rdna_src}/model/gfx1013.lisp ${rdna_src}/state.lisp
    ${rdna_src}/defrdna.lisp ${rdna_src}/tile.lisp ${rdna_src}/desc.lisp ${rdna_src}/gen/fmt-rdna1.lisp ${rdna_src}/formats.lisp ${rdna_src}/gen/rdna1.lisp
    ${rdna_src}/add/bvh.lisp
    ${rdna_src}/decode.lisp ${rdna_src}/encode.lisp ${rdna_src}/sem.lisp ${rdna_src}/gen/sem-rdna1.lisp
    ${rdna_src}/gen/unread-rdna1.lisp)
xspe_eval_test(rdna_decode ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/decode.lisp)
# RDNA 1's semantics (the PS5's) on sample values worked out from the guide's rows (sem.lisp)
xspe_eval_test(rdna_sem ${XSPE_CORE} ${XSPE_RDNA_GFX1013} ${rdna_t}/sem.lisp)
# the descriptors' FORMAT as GCN's pair, each sample by its name in Mesa's enumeration (desc.lisp)
xspe_eval_test(rdna_desc ${XSPE_CORE} ${XSPE_RDNA_GFX1013} ${rdna_t}/desc.lisp)
xspe_eval_test(rdna_decode_gfx1013 ${XSPE_CORE} ${XSPE_RDNA_GFX1013} ${rdna_t}/decode.lisp)
# the decoder lowered to C, with the build's machine's RDNA model replaced by gfx1030
xspe_lower_test(rdna ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/lower.lisp)
if(XSPE_REGEN AND TARGET gcngen AND XSPE_RDNA1_TEXT AND XSPE_RDNA2_TEXT AND XSPE_MRISA_RDNA1_XML AND XSPE_MRISA_RDNA2_XML)
    add_test(NAME rdna_regen
        COMMAND ${CMAKE_COMMAND} -DGCNGEN=$<TARGET_FILE:gcngen> -DXML1=${XSPE_MRISA_RDNA1_XML}
            -DXSHA1=${XSPE_MRISA_RDNA1_SHA256} -DXML2=${XSPE_MRISA_RDNA2_XML} -DXSHA2=${XSPE_MRISA_RDNA2_SHA256}
            -DTEXT1=${XSPE_RDNA1_TEXT} -DSHA1=${XSPE_RDNA1_SHA256} -DTEXT2=${XSPE_RDNA2_TEXT} -DSHA2=${XSPE_RDNA2_SHA256}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_regen -DREF=${rdna_src}/gen -P ${rdna_t}/regen.cmake)
endif()
# the ROCm host's combinations (rop.lisp): both modes' roles and who runs the pixel output, a set that is none refused
xspe_eval_test(rdna_rop ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/rop.lisp)
# the cost model (cost.lisp, cost/amd/rdna2/navi22.lisp): each tile opcode's class and units
xspe_eval_test(rdna_cost ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/cost.lisp)
# the encoder (encode.lisp): the instructions it writes, and a value its field cannot hold refused with both named
xspe_eval_test(rdna_encode ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/encode.lisp)
xspe_eval_test(rdna_encode_refuse ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/encerr.lisp)
get_filename_component(xspe_cc_dir ${CMAKE_C_COMPILER} DIRECTORY)
find_program(XSPE_LLVM_MC NAMES llvm-mc llvm-mc19 HINTS ${xspe_cc_dir})
# the same instructions judged by llvm-mc's assembler: its bytes for each text must be the encoder's
add_test(NAME rdna_encode_llvm
    COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DLLVM_MC=${XSPE_LLVM_MC}
        "-DINPUT=${XSPE_CORE};${XSPE_RDNA_GFX1030};${rdna_t}/encode.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_encode_llvm
        -P ${rdna_t}/encode.cmake)
set_tests_properties(rdna_encode_llvm PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: ")
if(XSPE_REGEN AND XSPE_LLVM_MC)
    foreach(m gfx1030 gfx1013)
        string(TOUPPER ${m} M)
        add_test(NAME rdna_llvm_${m}
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DLLVM_MC=${XSPE_LLVM_MC} -DMCPU=${m}
                "-DINPUT=${XSPE_CORE};${XSPE_RDNA_${M}};${rdna_t}/llvm.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_llvm_${m}
                -P ${rdna_t}/llvm.cmake)
        set_tests_properties(rdna_llvm_${m} PROPERTIES TIMEOUT 900)
    endforeach()
endif()
# The ROCm host's device (tests/isel/rocmgpu.cmake, hsarun.c): ROCm's HSA runtime from XSPE_ROCM_DIR (a prefix with
# lib/libhsa-runtime64.so.1 and include/hsa/hsa.h), kernels written by the encoder into code objects of our own
# (elf.lisp) for the agent's processor. rdna_hsa: a kernel against its formula (hsasmoke.lisp); rdna_sem_gpu: every
# 32-bit integer VALU semantics on the device against the semantics (semgpu.lisp). Without the runtime, /dev/kfd
# or a GPU they print SKIP and the option or the device that is missing (XSPE_ROCM_DIR: src/files.cmake).
if(NOT XSPE_ROCM_DIR)
    message(STATUS "the ROCm host's GPU tests (rdna_hsa, rdna_sem_gpu, isel_sm53rdna_gpu) will SKIP: XSPE_ROCM_DIR is not set")
endif()
set(xspe_rocm_args -DCC=${CMAKE_C_COMPILER} -DROCM=${XSPE_ROCM_DIR} -DCTIL=$<TARGET_FILE:ctil>
    -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DRUNNER=${PROJECT_SOURCE_DIR}/tests/isel/hsarun.c)
add_test(NAME rdna_hsa
    COMMAND ${CMAKE_COMMAND} ${xspe_rocm_args} -DSMOKE=ON "-DINPUT=${XSPE_CORE};${XSPE_RDNA_GFX1030};${rdna_t}/hsasmoke.lisp"
        -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_hsa -P ${PROJECT_SOURCE_DIR}/tests/isel/rocmgpu.cmake)
add_test(NAME rdna_sem_gpu
    COMMAND ${CMAKE_COMMAND} ${xspe_rocm_args}
        "-DINPUT=${XSPE_CORE};${XSPE_RDNA_GFX1030};${rdna_t}/semgpu.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_sem_gpu
        -P ${PROJECT_SOURCE_DIR}/tests/isel/rocmgpu.cmake)
set_tests_properties(rdna_hsa rdna_sem_gpu PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " RUN_SERIAL TRUE TIMEOUT 600)
# the code object writer (elf.lisp): a file's header, segments, symbols, descriptor and metadata read back, and
# a processor it refuses; with an llvm-readelf beside the compiler, its reading of the same file (the processor,
# both symbol tables, the metadata note)
xspe_eval_test(rdna_elf ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/elf.lisp)
xspe_eval_test(rdna_elf_refuse ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/elferr.lisp)
# the same writer lowered to C, as a kit runs it: each file's size and hash, and what it refuses (elflow.lisp)
xspe_lower_test(rdna_elf ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/elflow.lisp)
find_program(XSPE_LLVM_READELF NAMES llvm-readelf HINTS ${xspe_cc_dir})
add_test(NAME rdna_elf_llvm
    COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DREADELF=${XSPE_LLVM_READELF}
        "-DINPUT=${XSPE_CORE};${XSPE_RDNA_GFX1030};${rdna_t}/elf.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_elf_llvm
        -P ${rdna_t}/elf.cmake)
set_tests_properties(rdna_elf_llvm PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: ")
# the Linux amdgpu DRM kernel interface (kmd.lisp, pm4.lisp; resolute amdgpu): reference-kernel trace,
# struct/ioctl layout verification against <drm/amdgpu_drm.h>, and C target for real hardware runs (deckrun.lisp)
xspe_eval_test(rdna_kmd ${XSPE_CORE} ${XSPE_RDNA_GFX1033} ${rdna_t}/kmd.lisp)
add_test(NAME rdna_kmd_layout
    COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> ${XSPE_CC_ARG}
        "-DINPUT=${XSPE_CORE};${XSPE_RDNA_GFX1033};${rdna_t}/kmdlayout.lisp"
        -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_kmd_layout -P ${rdna_t}/kmdlayout.cmake)
set_tests_properties(rdna_kmd_layout PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: ")
add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/rdna_deckrun.c
    COMMAND ctil --emit ${CMAKE_CURRENT_BINARY_DIR}/rdna_deckrun.c --prefix ${XSPE_PREFIX} -R unix,amdgpu
        ${XSPE_CORE} ${XSPE_RDNA_GFX1033} ${rdna_t}/deckrun.lisp
    DEPENDS ctil ${XSPE_RDNA_GFX1033} ${rdna_t}/deckrun.lisp
    COMMENT "the direct amdgpu DRM hardware test C for gfx1033")
add_custom_target(rdna_deckrun DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/rdna_deckrun.c)
