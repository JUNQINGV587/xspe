# SPDX-License-Identifier: GPL-3.0-or-later
# svcgen: Horizon's SVC table, src/sys/horizon/gen/svc.lisp (committed), from ScarletNX's hos.svc; built with XSPE_REGEN
# (cmake/horizon.cmake).
add_executable(svcgen svcgen.c)
target_compile_options(svcgen PRIVATE -Wall -Wextra)
