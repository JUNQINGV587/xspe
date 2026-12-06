@ aptclose.s - ctr_apt_close's program: APT's CloseApplication ends the run, as a console ends the process.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ Initialize, the startup's Wakeup, PrepareToCloseApplication back to the system and CloseApplication; then the
@ program sleeps for ever, as a game whose close never returns, and the run ends at the next vblank
@ (src/sys/ctr/service/apt.lisp). REPORT says "aptclose: <what> R0 R1 R2".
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

        initialize
        receive
        report  "Initialize and the Wakeup: the result, the sender, the signal"
        prepare 1
        report  "PrepareToCloseApplication back to the system"
        close
        report  "CloseApplication"
1:      ldr     r0, =1000000000         @ a second, then another, for ever
        mov     r1, #0
        svc     0x0A
        b       1b

        .balign 4
aptname: .ascii "APT:U\0\0\0"
        ctr_service_routines
        ctr_report_routines aptclose
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
