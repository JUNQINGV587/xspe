@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_rtc's cartridge (tests/sys/gba/tests.cmake): the real-time clock on the GPIO port (its tag below), read bit by
@ bit as a game does: CS high, the command byte from bit 0 on SIO with SCK rising, then a falling SCK for each bit
@ the clock gives. With --deterministic the clock starts at 2026-01-01 00:00:00, a Thursday. At 03000000h:
@   00h  the date and time's first four bytes, BCD: year 26h, month 01h, day 01h, weekday 04h: 04010126h
@   04h  the next three, hour, minute, second: 0
@   08h  the status register: 40h (the 24-hour mode the clock starts with)
@   0Ch  the port's control register read back once readable: 1
@   20h  600D600Dh at the end
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPECLOCK   "          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0xA4                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
        .ascii  "SIIRTC_V001"           @ the clock's tag
        .balign 4
main:
        ldr     r11, =0x03000000
        ldr     r10, =0x080000C4        @ the port's data; direction at +2, control at +4
        mov     r0, #1
        strh    r0, [r10, #4]           @ readable
        ldrh    r0, [r10, #4]
        str     r0, [r11, #0x0C]
        @ the date and time: command 2, a read
        mov     r0, #0xA6
        mov     lr, pc
        b       command
        mov     r4, #0
        mov     r5, #0
        mov     r6, #0
1:      mov     lr, pc
        b       recv
        orr     r4, r4, r0, lsl r5
        add     r5, r5, #8
        add     r6, r6, #1
        cmp     r6, #4
        bne     1b
        str     r4, [r11, #0x00]
        mov     r4, #0
        mov     r5, #0
2:      mov     lr, pc
        b       recv
        orr     r4, r4, r0, lsl r5
        add     r5, r5, #8
        add     r6, r6, #1
        cmp     r6, #7
        bne     2b
        str     r4, [r11, #0x04]
        mov     r0, #1
        strh    r0, [r10]               @ CS low: the transfer ends
        @ the status register: command 4, a read
        mov     r0, #0xC6
        mov     lr, pc
        b       command
        mov     lr, pc
        b       recv
        str     r0, [r11, #0x08]
        mov     r0, #1
        strh    r0, [r10]
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x20]
3:      b       3b

command:                                @ the command byte r0, CS high, then SIO an input
        mov     r9, lr
        mov     r1, #7
        strh    r1, [r10, #2]           @ SCK, SIO, CS the console's
        mov     r1, #1
        strh    r1, [r10]               @ SCK high, CS low
        mov     r1, #5
        strh    r1, [r10]               @ CS high
        mov     r2, #8
4:      and     r1, r0, #1
        lsl     r1, r1, #1
        orr     r1, r1, #4              @ SCK low, the bit on SIO
        strh    r1, [r10]
        orr     r1, r1, #1              @ SCK high: the clock takes it
        strh    r1, [r10]
        lsr     r0, r0, #1
        subs    r2, r2, #1
        bne     4b
        mov     r1, #5
        strh    r1, [r10, #2]           @ SIO the clock's
        mov     pc, r9

recv:                                   @ a byte from the clock into r0, its bit 0 first
        mov     r0, #0
        mov     r2, #0
5:      mov     r1, #4
        strh    r1, [r10]               @ SCK low: the clock puts its bit on SIO
        mov     r1, #5
        strh    r1, [r10]
        ldrh    r1, [r10]
        lsr     r1, r1, #1
        and     r1, r1, #1
        orr     r0, r0, r1, lsl r2
        add     r2, r2, #1
        cmp     r2, #8
        bne     5b
        mov     pc, lr
        .ltorg
