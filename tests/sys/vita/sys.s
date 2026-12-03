@ SPDX-License-Identifier: GPL-3.0-or-later
@ sys.s - a fixed-address Vita program that calls the HLE's system functions from a table (vita_sys).
@ Its module_start walks `calls`: each entry is the stub to call (or 1: read the word at r0's value), the four
@ register arguments, four stack arguments and a label; it prints "vita_sys label result" with sceClibPrintf for each,
@ then returns 0, the program's exit status. A fiber's entry (fiber_entry) is the other code. Our own code: no game
@ content. The expected lines are tests/sys/vita/sys.txt; tests/sys/vita/sys.pad is the pad script the test runs
@ with. The NIDs are vita-headers' db/360 [VITAHEADERS].
        .syntax unified
        .arch armv7-a

@ imp STUB, NID: an import stub (12 bytes of A32 that the loader fills), its NID and its address in the import's
@ lists
        .macro imp stub, nid
        .arm
\stub:  .word 0, 0, 0
        .pushsection .rodata.nids, "a"
        .word \nid
        .popsection
        .pushsection .rodata.ents, "a"
        .word \stub
        .popsection
        .endm

@ t LABEL, STUB, R0, R1, R2, R3, S0, S1, S2, S3: an entry of `calls`
        .macro t name, stub, a0=0, a1=0, a2=0, a3=0, s0=0, s1=0, s2=0, s3=0
        .pushsection .rodata.labels, "a"
.Llabel\@: .asciz "\name"
        .popsection
        .word \stub, \a0, \a1, \a2, \a3, \s0, \s1, \s2, \s3, .Llabel\@
        .endm

        .text
        .globl seg0
seg0:
        .pushsection .rodata.nids, "a"
        .align 2
nids:
        .popsection
        .pushsection .rodata.ents, "a"
        .align 2
ents:
        .popsection
        .align 2
        imp s_printf, 0xFA26BC62        @ sceClibPrintf
        imp s_finit, 0xF24A298C         @ _sceFiberInitializeImpl
        imp s_frun, 0x7DF23243          @ sceFiberRun
        imp s_fret, 0x3B42921F          @ sceFiberReturnToThread
        imp s_fself, 0x414D8CA5         @ sceFiberGetSelf
        imp s_ffin, 0xE160F844          @ sceFiberFinalize
        imp s_tstate, 0x1B9C5D14        @ sceTouchSetSamplingState
        imp s_tpeek, 0xFF082DF0         @ sceTouchPeek
        imp s_tinfo, 0x10A2CA25         @ sceTouchGetPanelInfo
        imp s_mstate, 0xBDB32767        @ sceMotionGetState
        imp s_mstart, 0x28034AC9        @ sceMotionStartSampling
        imp s_cneg, 0x104ED1A7          @ sceCtrlPeekBufferNegative
        imp s_cports, 0x324F1B66        @ sceCtrlGetControllerPortInfo
        imp s_cext2, 0x860BF292         @ sceCtrlPeekBufferPositiveExt2
        .pushsection .rodata.nids, "a"
nids_end:
        .popsection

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
fname:      .asciz "testfiber"
        .align 2
@ the calls: stub (1: read r0's word), r0-r3, the four stack words, the label
calls:
        @ SceFiber
        t fiber.init, s_finit, fiber, fname, fiber_entry, 0x10, fiber_ctx, 0x1000
        t fiber.run, s_frun, fiber, 0x20, fiber_out
        t fiber.out, 1, fiber_out
        t fiber.run2, s_frun, fiber, 0x5, fiber_out
        t fiber.got, 1, fiber_got
        t fiber.self, s_fself, fiber_out
        t fiber.finalize, s_ffin, fiber
        t fiber.run3, s_frun, fiber, 0, fiber_out
        @ SceTouch (sys.pad touches the front panel at .5 .25), SceMotion, SceCtrl
        t touch.state, s_tstate, 0, 1
        t touch.peek, s_tpeek, 0, buf, 1
        t touch.reports, 1, buf + 12
        t touch.report, 1, buf + 16
        t touch.y, 1, buf + 20
        t touch.rear, s_tpeek, 1, buf, 1
        t touch.rear.reports, 1, buf + 12
        t touch.info, s_tinfo, 1, buf
        t touch.info.max, 1, buf + 4
        t touch.port2, s_tpeek, 2, buf, 1
        t motion.state, s_mstate, buf
        t motion.accel.z, 1, buf + 12
        t motion.start, s_mstart
        t motion.start2, s_mstart
        t ctrl.negative, s_cneg, 0, buf, 1
        t ctrl.negative.buttons, 1, buf + 8
        t ctrl.ports, s_cports, buf
        t ctrl.port0, 1, buf
        t ctrl.ext2.port2, s_cext2, 2, buf, 1
        .word 0

name_test:  .asciz "SceTest"
        .align 2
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
buf:        .space 0x400
        .align 3
fiber_ctx:  .space 0x1000
