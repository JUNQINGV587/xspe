# SPDX-License-Identifier: GPL-3.0-or-later
# vnidgen: the PS Vita's NID table, src/sys/vita/gen/nid.lisp (committed), from ScarletNX's src/vita/hle/*.hook; built
# with XSPE_REGEN (cmake/vita.cmake).
add_executable(vnidgen vnidgen.c)
target_compile_options(vnidgen PRIVATE -Wall -Wextra)
