# SPDX-License-Identifier: GPL-3.0-or-later
# xkgen: the Xbox kernel's exports by ordinal, src/sys/xbox/kernel/gen/exports.lisp (committed), from nxdk's
# lib/xboxkrnl/xboxkrnl.exe.def; built with XSPE_REGEN and XSPE_NXDK_DIR (cmake/xbox.cmake).
add_executable(xkgen xkgen.c)
target_compile_options(xkgen PRIVATE -Wall -Wextra)
