@ SPDX-License-Identifier: GPL-3.0-or-later
@ card7.s - nds_arm7_card's ARM7 program (mkcard.cmake), at 02380000h: our own code, no game content. It turns its IPC
@ FIFO on, waits for the ARM9's word, says "arm7: done" on no$gba's debug port and answers the word plus 1, so its
@ line comes before the ARM9's; then waits.
        .syntax unified
        .arm
        .text
start:
        ldr     r9, =0x04000180         @ IPCSYNC, +4 IPCFIFOCNT, +8 IPCFIFOSEND
        ldr     r8, =0x04100000         @ IPCFIFORECV
        ldr     r0, =0x8008             @ the FIFOs on, the send FIFO cleared
        strh    r0, [r9, #4]
        mov     lr, pc
        b       recv
        add     r4, r0, #1
        ldr     r1, =0x04FFFA1C
        adr     r2, done_text
2:      ldrb    r0, [r2], #1
        cmp     r0, #0
        strbne  r0, [r1]
        bne     2b
        str     r4, [r9, #8]
3:      b       3b

recv:                                   @ the next word of the receive FIFO into r0, waited for
        mov     r7, lr
4:      ldrh    r0, [r9, #4]
        tst     r0, #0x100
        bne     4b
        ldr     r0, [r8]
        mov     pc, r7

done_text:
        .asciz  "arm7: done\n"
        .balign 4
        .ltorg
