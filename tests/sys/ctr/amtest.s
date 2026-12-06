@ amtest.s - ctr_am's program: am:app on a console with no add-on content, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ Each command with an add-on content's title (high word 0004008Ch) and with another (00040000h, an
@ application), as am:app answers them with no TMD (src/sys/ctr/service/am.lisp, after Azahar's am.cpp).
@ REPORT says "am: <what> R0 R1 R2": the SVC's result, the reply's result and its word 2 (a count, or the
@ first buffer's descriptor), or the words named.
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .equ    DLC, 0x0004008C
        .equ    APP, 0x00040000

        .macro  word i, value
        ldr     r0, =\value
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        @ word I of the command buffer: r9 + OFF
        .macro  wordr9 i, off
        add     r0, r9, #\off
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        .macro  request
        mov     r0, r11
        svc     0x32
        ldr     r1, [r10, #0x84]
        ldr     r2, [r10, #0x88]
        .endm

code:   sub     sp, sp, #0x100
        mov     r9, sp
        mrc     p15, 0, r10, c13, c0, 3
        ldr     r1, amname
        ldr     r2, amname+4
        mov     r3, #6
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "am:app from srv:, a session"

        word    0, 0x100100C0               @ GetDLCContentInfoCount(media 1, a DLC title)
        word    1, 1
        word    2, 0x12345600
        word    3, DLC
        request
        report  "GetDLCContentInfoCount DLC"
        word    0, 0x100100C0
        word    1, 1
        word    2, 0x12345600
        word    3, APP
        request
        report  "GetDLCContentInfoCount application"

        word    0, 0x10030142               @ ListDLCContentInfos(4, media 1, a DLC title, 0; the buffer)
        word    1, 4
        word    2, 1
        word    3, 0x12345600
        word    4, DLC
        word    5, 0
        word    6, (0x60<<4)|0xC
        wordr9  7, 0x40
        request
        report  "ListDLCContentInfos DLC"
        word    0, 0x10030142
        word    1, 4
        word    2, 1
        word    3, 0x12345600
        word    4, APP
        word    5, 0
        word    6, (0x60<<4)|0xC
        wordr9  7, 0x40
        request
        report  "ListDLCContentInfos application"

        ldr     r0, =0x12345600             @ the titles: one DLC
        str     r0, [r9, #0x00]
        ldr     r0, =DLC
        str     r0, [r9, #0x04]
        word    0, 0x10050084               @ GetDLCTitleInfos(media 1, 1 title; the titles, the infos)
        word    1, 1
        word    2, 1
        word    3, (8<<4)|0xA
        wordr9  4, 0x00
        word    5, (0x18<<4)|0xC
        wordr9  6, 0x40
        request
        ldr     r0, [r10, #0x8C]
        sub     r0, r0, r9
        report  "GetDLCTitleInfos a DLC title, the titles' buffer given back"
        ldr     r0, =APP
        str     r0, [r9, #0x04]
        word    0, 0x10050084
        word    1, 1
        word    2, 1
        word    3, (8<<4)|0xA
        wordr9  4, 0x00
        word    5, (0x18<<4)|0xC
        wordr9  6, 0x40
        request
        report  "GetDLCTitleInfos an application"
        word    0, 0x10050084               @ no title
        word    1, 1
        word    2, 0
        word    3, (0<<4)|0xA
        wordr9  4, 0x00
        word    5, (0<<4)|0xC
        wordr9  6, 0x40
        request
        report  "GetDLCTitleInfos no title"

        word    0, 0x10070102               @ ListDataTitleTicketInfos(4, a data title, 0; the buffer)
        word    1, 4
        word    2, 0x12345600
        word    3, 0x0004000D
        word    4, 0
        word    5, (0x80<<4)|0xC
        wordr9  6, 0x40
        request
        report  "ListDataTitleTicketInfos data"
        word    0, 0x10070102
        word    1, 4
        word    2, 0x12345600
        word    3, APP
        word    4, 0
        word    5, (0x80<<4)|0xC
        wordr9  6, 0x40
        request
        ldr     r2, [r10, #0x80]
        report  "ListDataTitleTicketInfos application, the header"
        svc     0x03

        .balign 4
amname: .ascii  "am:app\0\0"
        ctr_service_routines
        ctr_report_routines am
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
