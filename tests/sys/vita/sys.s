@ SPDX-License-Identifier: GPL-3.0-or-later
@ sys.s - a fixed-address Vita program that calls the HLE's system functions from a table (vita_sys).
@ Its module_start walks `calls`: each entry is the stub to call (or 1: read the word at r0's value), the four
@ register arguments, four stack arguments and a label; it prints "label result" with sceClibPrintf for each, then
@ returns 0, the program's exit status. A fiber's entry (fiber_entry) is the other code. Our own code: no game
@ content. The expected lines are tests.cmake's vita_sys regular expression.
        .syntax unified
        .arch armv7-a
        .text
        .globl seg0
seg0:
        .arm
        .align 2
@ the import stubs, filled by the loader, in the order of `nids`
stubs:
s_printf:   .word 0, 0, 0
s_finit:    .word 0, 0, 0
s_frun:     .word 0, 0, 0
s_fret:     .word 0, 0, 0
s_fself:    .word 0, 0, 0
s_ffin:     .word 0, 0, 0
stubs_end:

        .thumb
        .thumb_func
main_start:
        push {r4-r7, lr}
        ldr r4, =calls
1:      ldr r5, [r4]
        cmp r5, #0
        beq 9f
        cmp r5, #1
        bne 2f
        ldr r0, [r4, #4]
        ldr r0, [r0]
        b 3f
2:      sub sp, sp, #16
        ldr r0, [r4, #20]
        str r0, [sp]
        ldr r0, [r4, #24]
        str r0, [sp, #4]
        ldr r0, [r4, #28]
        str r0, [sp, #8]
        ldr r0, [r4, #32]
        str r0, [sp, #12]
        ldr r0, [r4, #4]
        ldr r1, [r4, #8]
        ldr r2, [r4, #12]
        ldr r3, [r4, #16]
        blx r5
        add sp, sp, #16
3:      mov r2, r0
        ldr r1, [r4, #36]
        ldr r0, =fmt_line
        blx s_printf
        adds r4, r4, #40
        b 1b
9:      movs r0, #0
        pop {r4-r7, pc}

@ fiber_entry(argOnInitialize, argOnRunTo): returns their sum to the thread, then, run again, keeps what that run
@ gave in fiber_got and ends
        .thumb_func
fiber_entry:
        push {r4, lr}
        add r0, r0, r1
        ldr r1, =fiber_in
        blx s_fret
        ldr r0, =fiber_in
        ldr r0, [r0]
        ldr r1, =fiber_got
        str r0, [r1]
        pop {r4, pc}
        .ltorg

fmt_line:   .asciz "vita_sys %s %x\n"
l_finit:    .asciz "fiber.init"
l_frun:     .asciz "fiber.run"
l_fout:     .asciz "fiber.out"
l_frun2:    .asciz "fiber.run2"
l_fgot:     .asciz "fiber.got"
l_fself:    .asciz "fiber.self"
l_ffin:     .asciz "fiber.finalize"
l_frun3:    .asciz "fiber.run3"
fname:      .asciz "testfiber"
        .align 2
@ the calls: stub (1: read r0's word), r0-r3, the four stack words, the label
calls:
        .word s_finit, fiber, fname, fiber_entry, 0x10, fiber_ctx, 0x1000, 0, 0, l_finit
        .word s_frun, fiber, 0x20, fiber_out, 0, 0, 0, 0, 0, l_frun
        .word 1, fiber_out, 0, 0, 0, 0, 0, 0, 0, l_fout
        .word s_frun, fiber, 0x5, fiber_out, 0, 0, 0, 0, 0, l_frun2
        .word 1, fiber_got, 0, 0, 0, 0, 0, 0, 0, l_fgot
        .word s_fself, fiber_out, 0, 0, 0, 0, 0, 0, 0, l_fself
        .word s_ffin, fiber, 0, 0, 0, 0, 0, 0, 0, l_ffin
        .word s_frun, fiber, 0, fiber_out, 0, 0, 0, 0, 0, l_frun3
        .word 0

name_test:  .asciz "SceTest"
        .align 2
@ the HLE's functions by NID [VITAHEADERS db/360], in the order of the stubs
nids:
        .word 0xFA26BC62        @ sceClibPrintf
        .word 0xF24A298C        @ _sceFiberInitializeImpl
        .word 0x7DF23243        @ sceFiberRun
        .word 0x3B42921F        @ sceFiberReturnToThread
        .word 0x414D8CA5        @ sceFiberGetSelf
        .word 0xE160F844        @ sceFiberFinalize
nids_end:
ents:
        .word s_printf, s_finit, s_frun, s_fret, s_fself, s_ffin
@ the import table: one 0x34-byte entry for every function
imp_top:
        .short 0x34, 1, 0, (nids_end - nids) / 4, 0, 0
        .word 0, 0x22222222, name_test, 0, nids, ents, 0, 0, 0, 0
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
        .ascii "TestSys"
        .space 20
        .byte 0
        .word 0, exp_top - seg0, exp_end - seg0, imp_top - seg0, imp_end - seg0
        .word 0x87654322, 0, 0, 0
        .word 0xFFFFFFFF, 0xFFFFFFFF, 0, 0, 0, 0

        .data
        .globl seg1
seg1:
        .align 3
fiber:      .space 128
fiber_out:  .word 0
fiber_in:   .word 0
fiber_got:  .word 0
        .align 3
fiber_ctx:  .space 0x1000
