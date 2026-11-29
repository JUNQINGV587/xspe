# SPDX-License-Identifier: GPL-3.0-or-later
add_executable(lpc
    src/main.c
    src/obj.c
    src/i128.c
    src/reader.c
    src/print.c)
target_compile_options(lpc PRIVATE -Wall -Wextra -Wno-unused-parameter)
target_link_libraries(lpc PRIVATE m)
