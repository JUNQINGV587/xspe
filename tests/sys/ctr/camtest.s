@ camtest.s - ctr_cam's program: cam:u pointed at nothing, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ The outer right camera at 30 fps (33 ms a frame) on the first port; a receiving of 200h bytes of its
@ 256 x 192 YUV422 frame (DS_LCD, context A's default) completes a frame later with black (80008000h a word)
@ and leaves the bytes after it; the vsync comes and is kept; the transfer arithmetic, the trimming and a
@ refusal (src/sys/ctr/service/cam.lisp, after Azahar's cam.cpp). REPORT says "cam: <what> R0 R1 R2".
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
        @ a command of one word
        .macro  ask1 header, value
        word    0, \header
        word    1, \value
        request
        .endm

code:   sub     sp, sp, #0x1000
        mov     r9, sp
        mrc     p15, 0, r10, c13, c0, 3
        ldr     r1, camname
        ldr     r2, camname+4
        mov     r3, #5
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "cam:u from srv:, a session"

        word    0, 0x00390000           @ DriverInitialize
        request
        report  "DriverInitialize"
        word    0, 0x00200080           @ SetFrameRate(outer right, 8: 30 fps)
        word    1, 1
        word    2, 8
        request
        report  "SetFrameRate 30 fps"
        mvn     r0, #0                  @ the destination FFh, to see what is written
        mov     r1, #0
1:      str     r0, [r9, r1]
        add     r1, r1, #4
        cmp     r1, #0x400
        bne     1b
        svc     0x28
        mov     r6, r0                  @ the tick of the activation
        ask1    0x00130040, 1           @ Activate(outer right)
        report  "Activate the outer right camera"
        ask1    0x00050040, 1           @ GetVsyncInterruptEvent(port 1)
        ldr     r7, [r10, #0x8C]
        report  "GetVsyncInterruptEvent"
        word    0, 0x00070102           @ SetReceiving(r9, port 1, 200h, 100h; this process)
        wordr   1, r9
        word    2, 1
        word    3, 0x200
        word    4, 0x100
        word    5, 0
        word    6, 0xFFFF8001
        request
        ldr     r8, [r10, #0x8C]
        report  "SetReceiving"
        ask1    0x00080040, 1           @ IsFinishedReceiving(port 1)
        report  "IsFinishedReceiving before StartCapture"
        ask1    0x00010040, 1           @ StartCapture(port 1)
        report  "StartCapture"
        ask1    0x00030040, 1           @ IsBusy(port 1)
        report  "IsBusy"
        mov     r0, r8                  @ the completion event: within a second
        ldr     r2, =1000000000
        mov     r3, #0
        svc     0x24
        mov     r5, r0
        svc     0x28
        sub     r0, r0, r6
        ldr     r1, =8800000            @ 33 ms: 8.85 million ticks
        cmp     r0, r1
        movhs   r1, #1
        movlo   r1, #0
        mov     r0, r5
        mov     r2, #0
        report  "the completion event, a wait of 1 s, 33 ms or more"
        ldr     r0, [r9]
        ldr     r1, [r9, #0x1FC]
        ldr     r2, [r9, #0x200]
        report  "the frame's first and last words, the word after"
        ask1    0x00080040, 1
        report  "IsFinishedReceiving"
        mov     r0, r7                  @ the vsync event, already signalled
        mov     r2, #0
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "the vsync event, a wait of 0"
        word    0, 0x002A0080           @ GetLatestVsyncTiming(port 1, 2)
        word    1, 1
        word    2, 2
        ldr     r0, =(16<<14)|2
        str     r0, [r10, #0x180]
        add     r0, r9, #0x800
        str     r0, [r10, #0x184]
        request
        ldr     r0, [r10, #0x88]
        ldr     r1, [r9, #0x800]
        cmp     r1, #0
        movne   r1, #1
        ldr     r2, [r9, #0x808]
        report  "GetLatestVsyncTiming 2: the descriptor, the newest nonzero, the other's low word"
        word    0, 0x000A0080           @ GetMaxLines(640, 480)
        word    1, 640
        word    2, 480
        request
        report  "GetMaxLines 640 480"
        word    0, 0x000D0080           @ GetMaxBytes(640, 480)
        word    1, 640
        word    2, 480
        request
        report  "GetMaxBytes 640 480"
        word    0, 0x000A0080           @ GetMaxLines(0, 0)
        word    1, 0
        word    2, 0
        request
        report  "GetMaxLines 0 0"
        word    0, 0x00120140           @ SetTrimmingParamsCenter(port 1, 16, 8, 160, 120)
        word    1, 1
        word    2, 16
        word    3, 8
        word    4, 160
        word    5, 120
        request
        ask1    0x00110040, 1           @ GetTrimmingParams(port 1)
        ldr     r0, [r10, #0x88]
        ldr     r1, [r10, #0x8C]
        ldr     r2, [r10, #0x90]
        report  "GetTrimmingParams after the centre: x0, y0, x1"
        ask1    0x00130040, 3           @ Activate(outer right and inner)
        report  "Activate both the outer right and the inner"
        ask1    0x00020040, 1           @ StopCapture(port 1)
        report  "StopCapture"
        ask1    0x00130040, 0           @ Activate(none)
        report  "Activate none"
        word    0, 0x003A0000           @ DriverFinalize
        request
        report  "DriverFinalize"
        svc     0x03

        .balign 4
camname: .ascii "cam:u\0\0\0"
        ctr_service_routines
        ctr_report_routines cam
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
