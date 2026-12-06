@ unknown.s - ctr_unknown's program: a command the kit does not describe, and a service it does not have.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ Each request carries words of its own after its header; the reply is success with every other word 0, never
@ the request's (src/sys/ctr/ipc/ipc.lisp, IPC-ZEROS). REPORT says "unknown: <what> R0 R1 R2": the reply's
@ words 1, 2 and 3.
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        @ a request of command ID with words 1 to 4 their own, to the session in r11: the reply's words 1 to 3
        .macro  ask id
        ldr     r0, =\id
        str     r0, [r10, #0x80]
        ldr     r0, =0x11111111
        str     r0, [r10, #0x84]
        ldr     r0, =0x22222222
        str     r0, [r10, #0x88]
        ldr     r0, =0x33333333
        str     r0, [r10, #0x8C]
        ldr     r0, =0x44444444
        str     r0, [r10, #0x90]
        mov     r0, r11
        svc     0x32
        ldr     r0, [r10, #0x84]
        ldr     r1, [r10, #0x88]
        ldr     r2, [r10, #0x8C]
        .endm

code:   mrc     p15, 0, r10, c13, c0, 3
        ldr     r1, amname
        ldr     r2, amname+4
        mov     r3, #6
        mov     lr, pc
        b       service
        mov     r11, r0
        ask     0x10020100              @ am:app's FindDLCContentInfos, which the kit does not describe
        report  "am:app 1002, not described"
        ldr     r1, noname
        ldr     r2, noname+4
        mov     r3, #7
        mov     lr, pc
        b       service
        mov     r11, r0
        ask     0x00010100              @ a service the kit does not have
        report  "a stand-in's command 1"
        svc     0x03

        .balign 4
amname: .ascii  "am:app\0\0"
noname: .ascii  "xspe:no\0"
        ctr_service_routines
        ctr_report_routines unknown
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
