@ aptprep.s - ctr_apt_prepare's program: APT's PrepareToCloseApplication, and a CloseApplication it did not prepare.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ Before Initialize, with the startup's Wakeup waiting, not back to the system, then a CloseApplication that
@ nothing prepared (the program runs on), and the one that goes (src/sys/ctr/service/apt.lisp, after Azahar's
@ applet_manager.cpp). REPORT says "aptprep: <what> R0 R1 R2".
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .macro  word i, value
        ldr     r0, =\value
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        @ r0 the result alone
        .macro  only
        mov     r0, r11
        svc     0x32
        ldr     r0, [r10, #0x84]
        mov     r1, #0
        mov     r2, #0
        .endm
        .macro  prepare back
        word    0, 0x00220040
        word    1, \back
        only
        .endm
        @ CloseApplication(0; no handle; no parameter)
        .macro  close
        word    0, 0x00270044
        word    1, 0
        word    2, 0
        word    3, 0
        word    4, 2
        word    5, 0
        only
        .endm
        @ Initialize(300h, 0), then ReceiveParameter(300h, 0): the startup's Wakeup
        .macro  initialize
        word    0, 0x00020080
        word    1, 0x300
        word    2, 0
        only
        .endm
        .macro  receive
        word    0, 0x000D0080
        word    1, 0x300
        word    2, 0
        mov     r0, #2
        str     r0, [r10, #0x180]
        mov     r0, #0
        str     r0, [r10, #0x184]
        mov     r0, r11
        svc     0x32
        ldr     r0, [r10, #0x84]
        ldr     r1, [r10, #0x88]
        ldr     r2, [r10, #0x8C]
        .endm

code:   mrc     p15, 0, r10, c13, c0, 3
        addr    r3, aptname
        ldr     r1, [r3]
        ldr     r2, [r3, #4]
        mov     r3, #5
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "APT:U from srv:, a session"

        prepare 1
        report  "PrepareToCloseApplication before Initialize"
        initialize
        report  "Initialize"
        prepare 1
        report  "PrepareToCloseApplication with the Wakeup waiting"
        receive
        report  "ReceiveParameter: the result, the sender, the signal"
        prepare 0
        report  "PrepareToCloseApplication not back to the system"
        close
        report  "CloseApplication not prepared"
        ldr     r0, =100000000          @ 100 ms: past a vblank, the program runs on
        mov     r1, #0
        svc     0x0A
        mov     r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "100 ms later, running"
        prepare 1
        report  "PrepareToCloseApplication back to the system"
        svc     0x03

        .balign 4
aptname: .ascii "APT:U\0\0\0"
        ctr_service_routines
        ctr_report_routines aptprep
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
