# SPDX-License-Identifier: GPL-3.0-or-later
# emummc: a synthetic emuMMC for Atmosphère from a firmware's NCAs and a keys file (emummc.c; docs/run.md, "A
# synthetic emuMMC"). C99 and POSIX (fseeko, readdir), no dependency; its library is shared with the test's
# firmware maker (tests/emummc).
add_library(emummc_lib STATIC crypt.c nca.c fat32.c image.c cal0.c rsa.c)
target_include_directories(emummc_lib PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(emummc_lib PUBLIC _POSIX_C_SOURCE=200809L _FILE_OFFSET_BITS=64)
target_compile_options(emummc_lib PRIVATE -Wall -Wextra)
find_library(XSPE_LIBM m)
if(XSPE_LIBM)
    target_link_libraries(emummc_lib PUBLIC ${XSPE_LIBM})
endif()
add_executable(emummc emummc.c)
target_link_libraries(emummc PRIVATE emummc_lib)
target_compile_options(emummc PRIVATE -Wall -Wextra)
