@ timeref.s - ctr_timeref's program: the shared page's time reference, as libctru's osGetTimeRef reads it.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ The counter at 1FF81000h selects one of two entries (at 1FF81020h when even, 1FF81040h when odd): the
@ milliseconds since 1900, the tick they were taken at, the tick rate in Hz and the drift, each 64 bits.
@ libctru's osGetTime divides the ticks since the entry by the rate as an integer, so a rate that is not
@ 268111856 there leaves the time standing between updates. REPORT says "timeref: <what> R0 R1 R2".
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .equ    PAGE, 0x1FF81000

        @ r5 the entry the counter selects now
        .macro  entry
        ldr     r0, =PAGE
        ldr     r1, [r0]
        and     r1, r1, #1
        add     r1, r1, #1
        add     r5, r0, r1, lsl #5
        .endm

code:   entry
        ldr     r0, [r5, #16]
        ldr     r1, [r5, #20]
        mov     r2, #0
        report  "the tick rate, low and high"
        ldr     r0, [r5, #24]
        ldr     r1, [r5, #28]
        mov     r2, #0
        report  "the drift, low and high"
        ldr     r0, =PAGE
        ldr     r6, [r0]
        ldr     r7, [r5, #8]            @ the entry's tick
        ldr     r8, [r5]                @ its milliseconds
        ldr     r0, =20000000           @ a sleep of 20 ms: past a frame
        mov     r1, #0
        svc     0x0A
        entry
        ldr     r0, =PAGE
        ldr     r0, [r0]
        sub     r0, r0, r6
        cmp     r0, #0
        movne   r0, #1
        ldr     r1, [r5, #8]
        cmp     r1, r7
        movhi   r1, #1
        movls   r1, #0
        ldr     r2, [r5]
        sub     r2, r2, r8
        cmp     r2, #16
        movhs   r2, #1
        movlo   r2, #0
        report  "after 20 ms: the counter moved, the tick later, 16 ms or more"
        svc     0x03

        ctr_report_routines timeref
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
