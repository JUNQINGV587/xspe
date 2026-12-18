# SPDX-License-Identifier: GPL-3.0-or-later
# C compiler targets for x86-64 and IA-32 (tools/xcc/targets.cmake derives sizes/align/char from defabi,
# endianness from defisa, and host detection from cpuhost.cmake).
xspe_cabi_target(x86_64-sysv
    ABI sysv-x86-64
    DEFISA state.lisp
    X86 64
    HOST_MACRO __x86_64__
    HOST_NAME x86
    ORDER 1
    PREDEF __x86_64__ 1 __x86_64 1 __amd64__ 1)

xspe_cabi_target(i386-sysv
    ABI sysv-i386
    DEFISA ia32/state.lisp
    X86 32
    HOST_MACRO __i386__
    HOST_NAME i386
    ORDER 5
    PREDEF __i386__ 1 __i386 1)

xspe_cabi_target(x86_64-win64
    ABI win64
    DEFISA state.lisp
    X86 64
    ELF OFF
    PREDEF __x86_64__ 1 __x86_64 1 __amd64__ 1 _WIN64 1 _WIN32 1)
