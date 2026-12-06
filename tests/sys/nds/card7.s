@ SPDX-License-Identifier: GPL-3.0-or-later
@ card7.s - nds_arm7_card's ARM7 program (mkcard.cmake), at 02380000h: our own code, no game content. It turns its IPC
@ FIFO on, waits for the ARM9's word and answers it plus 1; reads the RTC's date and time (command 65h, the date read
@ with its bits reversed: 7 bytes, the select high, a bit at each low clock) and sends its first four bytes; reads the
@ firmware's JEDEC ID over SPI (device 1, 9Fh, three bytes), says "arm7: done" on no$gba's debug port and sends the
@ ID; then waits for the ARM9's last word and turns the power off (the power chip's register 0, bit 6): the run ends.
        .syntax unified
        .arm
        .text
start:
        ldr     r9, =0x04000180         @ IPCSYNC, +4 IPCFIFOCNT, +8 IPCFIFOSEND
        ldr     r8, =0x04100000         @ IPCFIFORECV
        ldr     r10, =0x04000138        @ RTC
        ldr     r11, =0x040001C0        @ SPICNT, +2 SPIDATA
        ldr     r0, =0x8008             @ the FIFOs on, the send FIFO cleared
        strh    r0, [r9, #4]
        @ the ARM9's word, answered plus 1
        mov     lr, pc
        b       recv
        add     r0, r0, #1
        str     r0, [r9, #8]
        @ the RTC: the select up, the command 65h written, 7 bytes read; the first four sent as a word
        mov     r0, #0
        strh    r0, [r10]
        mov     r0, #0x04               @ select
        strh    r0, [r10]
        mov     r0, #0x65
        mov     lr, pc
        b       rtc_put
        mov     r4, #0
        mov     r5, #0
1:      mov     lr, pc
        b       rtc_get
        cmp     r5, #32
        orrlt   r4, r4, r0, lsl r5
        add     r5, r5, #8
        cmp     r5, #56
        bne     1b
        mov     r0, #0
        strh    r0, [r10]               @ the select down
        str     r4, [r9, #8]
        @ the firmware's JEDEC ID: 9Fh held, then three bytes, the last releasing the select
        ldr     r0, =0x8900             @ on, the firmware, held
        strh    r0, [r11]
        mov     r0, #0x9F
        mov     lr, pc
        b       spi_byte
        mov     r4, #0
        mov     lr, pc
        b       spi_byte
        orr     r4, r4, r0
        mov     lr, pc
        b       spi_byte
        orr     r4, r4, r0, lsl #8
        ldr     r0, =0x8100             @ the last byte: the select released after it
        strh    r0, [r11]
        mov     r0, #0
        mov     lr, pc
        b       spi_byte
        orr     r4, r4, r0, lsl #16
        @ "arm7: done" on the debug port before the last word, so its line comes before the ARM9's
        ldr     r1, =0x04FFFA1C
        adr     r2, done_text
2:      ldrb    r0, [r2], #1
        cmp     r0, #0
        strbne  r0, [r1]
        bne     2b
        str     r4, [r9, #8]
        @ the ARM9's last word, then the power off
        mov     lr, pc
        b       recv
        ldr     r0, =0x8800             @ on, the power chip, held
        strh    r0, [r11]
        mov     r0, #0x00               @ register 0, written
        mov     lr, pc
        b       spi_byte
        ldr     r0, =0x8000             @ the last byte
        strh    r0, [r11]
        mov     r0, #0x40               @ bit 6: the power off
        mov     lr, pc
        b       spi_byte
3:      b       3b

recv:                                   @ the next word of the receive FIFO into r0, waited for
        mov     r7, lr
4:      ldrh    r0, [r9, #4]
        tst     r0, #0x100
        bne     4b
        ldr     r0, [r8]
        mov     pc, r7

rtc_put:                                @ the byte r0 to the RTC, bit 0 first, each at a low clock
        mov     r2, #8
5:      and     r1, r0, #1
        orr     r1, r1, #0x14           @ written, select, the clock low
        strh    r1, [r10]
        orr     r1, r1, #0x02           @ the clock high
        strh    r1, [r10]
        lsr     r0, r0, #1
        subs    r2, r2, #1
        bne     5b
        mov     pc, lr

rtc_get:                                @ a byte from the RTC into r0, bit 0 first
        mov     r0, #0
        mov     r2, #0
6:      mov     r1, #0x04               @ read, select, the clock low: the RTC puts its bit
        strh    r1, [r10]
        ldrh    r3, [r10]
        and     r3, r3, #1
        orr     r0, r0, r3, lsl r2
        mov     r1, #0x06               @ the clock high
        strh    r1, [r10]
        add     r2, r2, #1
        cmp     r2, #8
        bne     6b
        mov     pc, lr

spi_byte:                               @ the byte r0 to the device SPICNT names, its answer into r0
        strh    r0, [r11, #2]
7:      ldrh    r0, [r11]
        tst     r0, #0x80               @ busy
        bne     7b
        ldrh    r0, [r11, #2]
        and     r0, r0, #0xFF
        mov     pc, lr

done_text:
        .asciz  "arm7: done\n"
        .balign 4
        .ltorg
