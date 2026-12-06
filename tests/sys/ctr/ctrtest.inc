@ ctrtest.inc - what the kernel tests' programs share (svcinfo.s, socket.s), included by mk3dsx.cmake's llvm-mc.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ CTR_3DSX_HEADER: the 3DSX's header and its three relocation headers, the file's first bytes; the code is
@ CODE to CODE_END from 00100000h, then a rodata word to RO_END, and a data segment of one page of BSS.
@ ADDR reg, label: the label's address. REPORT "text": "NAME: text R0 R1 R2" through OutputDebugString, the
@ registers in hex (r0 to r3 are lost, r4 to r11 kept). CTR_REPORT_ROUTINES name: SHOW and HEX, which
@ REPORT calls, and the line's NAME.

        .macro  ctr_3dsx_header
        .ascii  "3DSX"
        .short  0x20, 8                 @ the header's size, a relocation header's
        .long   0, 0                    @ the format's version, the flags
        .long   code_end - code, ro_end - code_end, 0x1000, 0x1000   @ code, rodata, data, bss
        .long   0, 0, 0, 0, 0, 0        @ no relocations in any segment
        .endm

        @ the address of LABEL, anywhere in the code: its distance from here is the assembler's, so no
        @ relocation is needed (ADR reaches only some distances)
        .macro  addr reg, label
        ldr     \reg, =(\label-9f-8)
9:      add     \reg, pc, \reg
        .endm

        .macro  report text
        adr     r4, 8f
        mov     lr, pc
        b       show
        b       7f
8:      .asciz  "\text"
        .balign 4
7:
        .endm

        .macro  ctr_report_routines name
@ "NAME: " and the string at r4, then R0, R1 and R2 in hex, through OutputDebugString; r0 to r3 are lost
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

prefix: .asciz  "\name: "
        .balign 4
        .endm
