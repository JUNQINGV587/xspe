# SPDX-License-Identifier: GPL-3.0-or-later
# RV64 as the build's CPU host (src/files.cmake reads every ISA's cpuhost.cmake: an ISA with one is a CPU host):
#   PROCESSORS  the CMAKE_SYSTEM_PROCESSOR names (a regex) whose default host it is (cmake/hostdefault.cmake)
#   REC_FAMILY  the recompiler's host layer that writes its code (src/rec/emit<family>.lisp, gen<family>.lisp),
#               none when it has no layer yet (src/files.cmake then names what it lacks)
# Its calling convention is a fact of the ABI (src/core/abi.lisp, DEFABI's :host), and its register names one of
# the ISA (DEFABI-ISA).
set(XSPE_CPU_HOST_PROCESSORS_rv64 "^(riscv64|RISCV64)$")
set(XSPE_CPU_HOST_REC_FAMILY_rv64 rv64)
