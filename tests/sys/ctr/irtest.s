@ irtest.s - ctr_ir's program: ir:USER with no infrared accessory in range, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ The block's header as InitializeIrNopShared writes it and RequireConnection and Disconnect change it, the
@ connection status event that never comes, and the refusals (src/sys/ctr/service/ir.lisp, after Azahar's
@ ir_user.cpp). REPORT says "ir: <what> R0 R1 R2".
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
        @ InitializeIrNopShared(1000h, 800h and 10, 400h and 10, baud 4; the block in r8)
        .macro  initialize
        word    0, 0x00180182
        word    1, 0x1000
        word    2, 0x800
        word    3, 10
        word    4, 0x400
        word    5, 10
        word    6, 4
        word    7, 0
        wordr   8, r8
        request
        .endm

code:   sub     sp, sp, #0x3000
        add     r9, sp, #0xFF0          @ two blocks of 1000h bytes, page-aligned, in the stack's own pages
        bic     r9, r9, #0xFF0
        bic     r9, r9, #0xF
        mrc     p15, 0, r10, c13, c0, 3
        ldr     r1, irname
        ldr     r2, irname+4
        mov     r3, #7
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "ir:USER from srv:, a session"

        mvn     r0, #0                  @ the header's first 16 bytes FFh, to see what the service writes
        str     r0, [r9]
        str     r0, [r9, #4]
        str     r0, [r9, #8]
        str     r0, [r9, #12]
        mov     r0, #3                  @ CreateMemoryBlock(others rw, r9, 1000h, own rw)
        mov     r1, r9
        mov     r2, #0x1000
        mov     r3, #3
        svc     0x1E
        mov     r8, r1
        initialize
        report  "InitializeIrNopShared"
        ldr     r0, [r9, #8]
        ldr     r1, [r9, #12]
        ldr     r2, [r9, #16]
        report  "the header's words 2 and 3, the queue's first"
        word    0, 0x00060040           @ RequireConnection(1)
        word    1, 1
        request
        ldr     r0, [r9, #8]
        report  "RequireConnection, the header's word 2"
        word    0, 0x000C0000           @ GetConnectionStatusEvent
        request
        ldr     r0, [r10, #0x8C]
        ldr     r2, =1000000            @ a wait of 1 ms: no accessory answers
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "the connection status event, a wait of 1 ms"
        word    0, 0x000D0042           @ SendIrNop(4; a buffer)
        word    1, 4
        word    2, (4<<14)|2
        wordr   3, r9
        request
        report  "SendIrNop"
        word    0, 0x00190040           @ ReleaseReceivedData(1), then (0)
        word    1, 1
        request
        report  "ReleaseReceivedData 1"
        word    0, 0x00190040
        word    1, 0
        request
        report  "ReleaseReceivedData 0"
        word    0, 0x00090000           @ Disconnect
        request
        ldr     r0, [r9, #8]
        report  "Disconnect, the header's word 2"
        word    0, 0x00020000           @ FinalizeIrNop
        request
        report  "FinalizeIrNop"

        add     r7, r9, #0x1000         @ a block others may only read
        mov     r0, #1
        mov     r1, r7
        mov     r2, #0x1000
        mov     r3, #3
        svc     0x1E
        mov     r8, r1
        initialize
        report  "InitializeIrNopShared, others read only"
        svc     0x03

        .balign 4
irname: .ascii  "ir:USER\0"
        ctr_service_routines
        ctr_report_routines ir
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
