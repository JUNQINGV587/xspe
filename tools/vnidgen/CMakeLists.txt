# SPDX-License-Identifier: GPL-3.0-or-later
# vnidgen: the PS Vita's NID table, <build>/gen/vitanid.lisp, from ScarletNX's src/vita/hle/*.hook (cmake/vita.cmake).
add_executable(vnidgen vnidgen.c)
target_compile_options(vnidgen PRIVATE -Wall -Wextra)
