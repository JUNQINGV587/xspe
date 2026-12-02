@ SPDX-License-Identifier: GPL-3.0-or-later
@ main.s - a fixed-address Vita program for the loader's tests (ET_SCE_EXEC at 0x81000000 once vitapack wraps it).
@ Its module_start (Thumb) calls through its import stubs (A32, filled by the loader): TestLib's lib_add(2, 3) and
@ lib_value_ptr() (bound to lib.s's exports: LLE), SceLibKernel's sceKernelGetThreadId (the HLE) and an unknown
@ NID of SceNope (logged, 0), reads TestLib's variable counter through a variable import's reference, and returns
@ their sum: 5 + 0x1234 + 7 + 0x10000 when the thread ID is the main thread's UID (0x40010001) = 0x11240, the
@ program's exit status. Our own code: no game content.
        .syntax unified
        .arch armv7-a
        .text
        .globl seg0
seg0:
        .arm
        .align 2
stub_add:   .word 0, 0, 0
stub_ptr:   .word 0, 0, 0
stub_tid:   .word 0, 0, 0
stub_nope:  .word 0, 0, 0
        .thumb
        .thumb_func
main_start:
        push {r4, lr}
        movs r0, #2
        movs r1, #3
        blx stub_add
        mov r4, r0              @ 5
        blx stub_ptr
        ldr r0, [r0]
        add r4, r4, r0          @ + 0x1234
        ldr r0, =vref
        ldr r0, [r0]
        ldr r0, [r0]
        add r4, r4, r0          @ + 7
        blx stub_tid
        ldr r1, =0x40010001
        cmp r0, r1
        bne 1f
        movs r0, #1
        lsls r0, r0, #16
        add r4, r4, r0          @ + 0x10000
1:      blx stub_nope
        add r0, r0, r4          @ + 0
        pop {r4, pc}
        .ltorg
        .align 2
name_test:  .asciz "TestLib"
name_kern:  .asciz "SceLibKernel"
name_nope:  .asciz "SceNope"
        .align 2
nids_test:  .word 0xAAAA0001, 0xAAAA0002
ents_test:  .word stub_add, stub_ptr
vnids_test: .word 0xBBBB0001
vents_test: .word vrefs
nids_kern:  .word 0x0FB972F9
ents_kern:  .word stub_tid
nids_nope:  .word 0xDEADBEEF
ents_nope:  .word stub_nope
@ a variable's references: 0x40 | count << 7, then format 1 entries: patched segment 1, ABS32, addend 0; the offset
vrefs:
        .word 0x40 | (1 << 7)
        .word 1 | (1 << 4) | (2 << 8)
        .word vref - seg1
@ the import table: the 0x34-byte entries
imp_top:
        .short 0x34, 1, 0, 2, 1, 0
        .word 0, 0x11111111, name_test, 0, nids_test, ents_test, vnids_test, vents_test, 0, 0
        .short 0x34, 1, 0, 1, 0, 0
        .word 0, 0xCAE9ACE6, name_kern, 0, nids_kern, ents_kern, 0, 0, 0, 0
        .short 0x34, 1, 0, 1, 0, 0
        .word 0, 0x12345678, name_nope, 0, nids_nope, ents_nope, 0, 0, 0, 0
imp_end:
own_nids:   .word 0x935CD196
own_ents:   .word main_start
exp_top:
        .short 0x20, 1, 0x8000, 1
        .word 0, 0, 0, 0, own_nids, own_ents
exp_end:
        .align 2
        .globl __sce_modinfo
__sce_modinfo:
        .short 0, 0x101
        .ascii "TestMain"
        .space 19
        .byte 0
        .word 0, exp_top - seg0, exp_end - seg0, imp_top - seg0, imp_end - seg0
        .word 0x87654321, 0, 0, 0
        .word 0xFFFFFFFF, 0xFFFFFFFF, 0, 0, 0, 0

        .data
        .globl seg1
seg1:
vref:   .word 0
