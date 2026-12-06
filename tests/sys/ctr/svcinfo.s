@ svcinfo.s - ctr_svc_info's program: the kernel's calls about a handle, a thread and the process, and the
@ process's cache calls, each with a handle of the kind it takes and one of another kind.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ A 3DSX with no relocations, made without a linker (mksvcinfo.cmake): the header and the three relocation
@ headers are this file's first bytes, the code follows from 00100000h and reaches its strings pc-relative,
@ and calls with MOV LR, PC and B. After each call, REPORT says "svcinfo: <what> R0 R1 R2" through
@ OutputDebugString, the registers in hex as the call left them; tests.cmake holds the lines to what the
@ kernel answers (src/sys/ctr/kernel/svc.lisp, after Azahar's svc.cpp: [AZAHAR], docs/refs.md).
        .syntax unified
        .arm
        .text
        .ascii  "3DSX"
        .short  0x20, 8                 @ the header's size, a relocation header's
        .long   0, 0                    @ the format's version, the flags
        .long   code_end - code, ro_end - code_end, 0x1000, 0x1000   @ code, rodata, data, bss
        .long   0, 0, 0, 0, 0, 0        @ no relocations in any segment

        .equ    THREAD, 0xFFFF8000      @ the pseudo-handles of this thread and this process
        .equ    PROCESS, 0xFFFF8001

        .macro  report text
        adr     r4, 8f
        mov     lr, pc
        b       show
        b       7f
8:      .asciz  "\text"
        .balign 4
7:
        .endm

code:   ldr     r1, =PROCESS
        svc     0x35
        report  "GetProcessId process"
        ldr     r1, =THREAD
        svc     0x35
        report  "GetProcessId thread"
        ldr     r1, =THREAD
        svc     0x36
        report  "GetProcessIdOfThread thread"
        mov     r1, #0                  @ an event that resets on one wake
        svc     0x17
        mov     r11, r1                 @ its handle, kept (show keeps r4 to r11)
        report  "CreateEvent"
        mov     r1, r11
        svc     0x36
        report  "GetProcessIdOfThread event"

        ldr     r1, =THREAD
        mov     r2, #0
        svc     0x2C
        report  "GetThreadInfo thread 0"
        ldr     r1, =THREAD
        mov     r2, #0x10000
        svc     0x2C
        mov     r9, r1
        report  "GetThreadInfo thread 10000"
        mrc     p15, 0, r0, c13, c0, 3  @ the thread's TLS as the CPU reads it, less the one the call gave
        eor     r0, r0, r9
        mov     r1, #0
        mov     r2, #0
        report  "TLS register less the TLS given"
        mov     r1, r11
        mov     r2, #0x10000
        svc     0x2C
        report  "GetThreadInfo event 10000"

        ldr     r1, =PROCESS
        mov     r2, #0
        svc     0x29
        report  "GetHandleInfo process 0"
        ldr     r1, =PROCESS
        mov     r2, #3
        svc     0x29
        report  "GetHandleInfo process 3"
        ldr     r1, =PROCESS
        ldr     r2, =0x32107
        svc     0x29
        report  "GetHandleInfo process 32107"
        mov     r1, r11
        mov     r2, #1
        svc     0x29
        report  "GetHandleInfo event 1"
        mov     r1, r11
        mov     r2, #0
        svc     0x29
        report  "GetHandleInfo event 0"
        mov     r1, #0
        mov     r2, #0
        svc     0x29
        report  "GetHandleInfo 0 0"

        ldr     r0, =PROCESS
        mov     r1, #0x00100000
        mov     r2, #0x1000
        svc     0x54
        report  "FlushProcessDataCache process"
        ldr     r0, =PROCESS
        mov     r1, #0x00100000
        mov     r2, #0x1000
        svc     0x53
        report  "StoreProcessDataCache process"
        ldr     r0, =PROCESS
        mov     r1, #0x00100000
        mov     r2, #0x1000
        svc     0x52
        report  "InvalidateProcessDataCache process"
        ldr     r0, =THREAD
        mov     r1, #0x00100000
        mov     r2, #0x1000
        svc     0x54
        report  "FlushProcessDataCache thread"
        mov     r0, r11
        mov     r1, #0x00100000
        mov     r2, #0x1000
        svc     0x53
        report  "StoreProcessDataCache event"
        mov     r0, #0x00100000
        mov     r1, #0x1000
        mov     r2, #0
        svc     0x93
        report  "InvalidateInstructionCacheRange"
        mov     r0, #0
        mov     r1, #0
        mov     r2, #0
        svc     0x94
        report  "InvalidateEntireInstructionCache"
        mov     r0, r11
        svc     0x23
        report  "CloseHandle event"
        svc     0x03

@ "svcinfo: " and the string at r4, then R0, R1 and R2 in hex, through OutputDebugString; r0 to r3 are lost
show:   push    {r4-r11, lr}
        sub     sp, sp, #128
        mov     r6, r0
        mov     r7, r1
        mov     r8, r2
        mov     r9, sp
        adr     r10, prefix
1:      ldrb    r3, [r10], #1
        cmp     r3, #0
        strbne  r3, [r9], #1
        bne     1b
2:      ldrb    r3, [r4], #1
        cmp     r3, #0
        strbne  r3, [r9], #1
        bne     2b
        mov     r0, r6
        mov     lr, pc
        b       hex
        mov     r0, r7
        mov     lr, pc
        b       hex
        mov     r0, r8
        mov     lr, pc
        b       hex
        mov     r0, sp
        sub     r1, r9, sp
        svc     0x3D
        add     sp, sp, #128
        pop     {r4-r11, pc}

@ a space and r0 in 8 hex digits at r9, which moves past them; r0 to r3 are lost
hex:    mov     r3, #' '
        strb    r3, [r9], #1
        mov     r1, #8
3:      mov     r2, r0, lsr #28
        cmp     r2, #10
        addlo   r2, r2, #'0'
        addhs   r2, r2, #('A' - 10)
        strb    r2, [r9], #1
        mov     r0, r0, lsl #4
        subs    r1, r1, #1
        bne     3b
        bx      lr

prefix: .asciz  "svcinfo: "
        .balign 4
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
