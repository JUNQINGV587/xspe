@ mictest.s - ctr_mic's program: mic:u sampling silence into a block the program lends, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ A block over 1000h bytes of the program's own memory is lent (MapSharedMem); a part of 100h bytes from 10h
@ is sampled in PCM8 unsigned at 8182 Hz (rate 3), not looping: 256 samples, about 31 ms. The buffer full event
@ comes once the part is full; the part holds silence (80h) and the block's last word the offset after it.
@ (src/sys/ctr/service/mic.lisp, after Azahar's mic_u.cpp.) REPORT says "mic: <what> R0 R1 R2".
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .macro  word i, value
        ldr     r0, =\value
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        .macro  wordr i, reg
        str     \reg, [r10, #(0x80+4*\i)]
        .endm
        .macro  request
        mov     r0, r11
        svc     0x32
        ldr     r1, [r10, #0x84]
        ldr     r2, [r10, #0x88]
        .endm

code:   sub     sp, sp, #0x2000
        add     r9, sp, #0xFF0          @ the block: 1000h bytes, page-aligned, in the stack's own pages
        bic     r9, r9, #0xFF0
        bic     r9, r9, #0xF
        mrc     p15, 0, r10, c13, c0, 3
        ldr     r1, micname
        ldr     r2, micname+4
        mov     r3, #5
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "mic:u from srv:, a session"

        mov     r0, #3                  @ CreateMemoryBlock(others rw, r9, 1000h, own rw)
        mov     r1, r9
        mov     r2, #0x1000
        mov     r3, #3
        svc     0x1E
        mov     r8, r1
        mov     r1, #0
        mov     r2, #0
        report  "CreateMemoryBlock"
        word    0, 0x00010042           @ MapSharedMem(1000h; the block)
        word    1, 0x1000
        word    2, 0
        wordr   3, r8
        request
        report  "MapSharedMem"
        word    0, 0x00070000           @ GetBufferFullEvent
        request
        ldr     r7, [r10, #0x8C]
        report  "GetBufferFullEvent"
        svc     0x28                    @ the tick the sampling starts at
        mov     r6, r0
        word    0, 0x00030140           @ StartSampling(PCM8, rate 3, 10h, 100h, no loop)
        word    1, 0
        word    2, 3
        word    3, 0x10
        word    4, 0x100
        word    5, 0
        request
        report  "StartSampling"
        word    0, 0x00060000           @ IsSampling
        request
        report  "IsSampling"
        mov     r0, r7                  @ the event: within a second
        ldr     r2, =1000000000
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "the buffer full event, a wait of 1 s"
        svc     0x28                    @ 256 samples at 8182 Hz: 31.3 ms, 8.39 million ticks; 18 units of 15
        sub     r0, r0, r6
        ldr     r1, =8390000
        cmp     r0, r1
        movhs   r1, #1
        movlo   r1, #0
        ldr     r2, =10000000
        cmp     r0, r2
        movlo   r2, #1
        movhs   r2, #0
        mov     r0, #0
        report  "the part took 31.3 ms or more, less than 37.3 ms"
        ldr     r0, [r9, #0x10]         @ the part's first and last words, the word before it, the offset word
        ldr     r1, [r9, #0x10C]
        ldr     r2, [r9, #0x0C]
        report  "the part's first and last words, the word before"
        ldr     r0, =0xFFC
        ldr     r0, [r9, r0]
        ldr     r1, [r9, #0x110]
        mov     r2, #0
        report  "the offset word, the word after the part"
        word    0, 0x00050000           @ StopSampling
        request
        report  "StopSampling"
        word    0, 0x00060000
        request
        report  "IsSampling after"
        word    0, 0x00080040           @ SetGain(0x2B), GetGain
        word    1, 0x2B
        request
        word    0, 0x00090000
        request
        report  "GetGain after SetGain 2B"
        word    0, 0x00030140           @ a rate past the four
        word    1, 0
        word    2, 4
        word    3, 0x10
        word    4, 0x100
        word    5, 0
        request
        report  "StartSampling rate 4"
        svc     0x03

        .balign 4
micname: .ascii "mic:u\0\0\0"
        ctr_service_routines
        ctr_report_routines mic
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
