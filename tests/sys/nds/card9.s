@ SPDX-License-Identifier: GPL-3.0-or-later
@ card9.s - nds_arm7_card's ARM9 program (mkcard.cmake), at 02000000h: our own code, no game content. It turns its IPC
@ FIFO on, sends 00001234h to the ARM7 (card7.s), takes its answer, says "arm9: ipc AAAAAAAA" on no$gba's debug port
@ and waits.
        .syntax unified
        .arm
        .text
start:
        ldr     r9, =0x04000180         @ IPCSYNC, +4 IPCFIFOCNT, +8 IPCFIFOSEND
        ldr     r8, =0x04100000         @ IPCFIFORECV
        ldr     r11, =0x04FFFA1C        @ no$gba's debug port
        ldr     r0, =0x8008             @ the FIFOs on, the send FIFO cleared
        strh    r0, [r9, #4]
        ldr     r0, =0x1234
        str     r0, [r9, #8]
        mov     lr, pc
        b       recv
        mov     r4, r0                  @ the answer
        adr     r1, t_ipc
        mov     lr, pc
        b       say_text
        mov     r0, r4
        mov     lr, pc
        b       say_hex
        mov     r0, #10
        strb    r0, [r11]
1:      b       1b

recv:                                   @ the next word of the receive FIFO into r0, waited for
        mov     r7, lr
2:      ldrh    r0, [r9, #4]
        tst     r0, #0x100
        bne     2b
        ldr     r0, [r8]
        mov     pc, r7

say_text:                               @ the text at r1 (ends with a zero) on the debug port
        ldrb    r0, [r1], #1
        cmp     r0, #0
        strbne  r0, [r11]
        bne     say_text
        mov     pc, lr

say_hex:                                @ r0 as 8 hexadecimal digits on the debug port
        mov     r2, #28
3:      mov     r1, r0, lsr r2
        and     r1, r1, #15
        cmp     r1, #10
        addlt   r1, r1, #48             @ 0-9
        addge   r1, r1, #55             @ A-F
        strb    r1, [r11]
        subs    r2, r2, #4
        bpl     3b
        mov     pc, lr

t_ipc:  .asciz  "arm9: ipc "
        .balign 4
        .ltorg
