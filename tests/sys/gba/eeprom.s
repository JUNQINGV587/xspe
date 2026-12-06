@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_eeprom's cartridge (tests/sys/gba/tests.cmake): the EEPROM save (its tag below) written and read a bit a
@ halfword through DMA3, as the SDK does. It writes block 1 of the 512-byte chip with 0123456789ABCDEFh (the most
@ significant bit first), waits until a read gives 1 (the write's busy time over, after reads of 0), asks for the
@ block back and takes its 68 bits. At 03000000h, read with --peek:
@   00h, 04h  the 64 bits read back, high word first: 01234567h 89ABCDEFh
@   08h  the reads of 0 while the write was busy: more than 0
@   0Ch  the first four bits of the answer, which mean nothing: 0
@   20h  600D600Dh at the end
@ With --saves the block lands in FS-ROOT/gba/XSPE.sav at its bytes 8-15.
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPEEEPROM  "          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0x68                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
        .ascii  "EEPROM_V124"           @ the save's tag
        .balign 4
main:
        ldr     r11, =0x03000000
        ldr     r10, =0x04000000
        add     r8, r10, #0xD4          @ DMA3SAD
        ldr     r9, =0x03000100         @ the request's halfwords
        @ the write request: 1 0, block 000001, 64 bits, 0
        mov     r0, r9
        mov     r1, #1
        strh    r1, [r0], #2
        mov     r1, #0
        strh    r1, [r0], #2
        mov     r2, #5
1:      strh    r1, [r0], #2            @ the block's five high bits: 0
        subs    r2, r2, #1
        bne     1b
        mov     r1, #1
        strh    r1, [r0], #2            @ its low bit: 1
        ldr     r3, =0x01234567
        mov     lr, pc                  @ the return: the instruction after the branch
        b       bits32
        ldr     r3, =0x89ABCDEF
        mov     lr, pc                  @ the return: the instruction after the branch
        b       bits32
        mov     r1, #0
        strh    r1, [r0], #2            @ the closing 0
        str     r9, [r8]
        ldr     r1, =0x0D000000
        str     r1, [r8, #4]
        mov     r1, #73
        strh    r1, [r8, #8]
        ldr     r1, =0x8000             @ on, halfwords, at once
        strh    r1, [r8, #10]
        @ the busy time: reads of 0, then 1
        ldr     r0, =0x0D000000
        mov     r2, #0
2:      ldrh    r1, [r0]
        tst     r1, #1
        addeq   r2, r2, #1
        beq     2b
        str     r2, [r11, #0x08]
        @ the read request: 1 1, block 000001, 0
        mov     r0, r9
        mov     r1, #1
        strh    r1, [r0], #2
        strh    r1, [r0], #2
        mov     r1, #0
        mov     r2, #5
3:      strh    r1, [r0], #2
        subs    r2, r2, #1
        bne     3b
        mov     r1, #1
        strh    r1, [r0], #2
        mov     r1, #0
        strh    r1, [r0], #2
        str     r9, [r8]
        ldr     r1, =0x0D000000
        str     r1, [r8, #4]
        mov     r1, #9
        strh    r1, [r8, #8]
        ldr     r1, =0x8000
        strh    r1, [r8, #10]
        @ the answer: 68 halfwords into the buffer
        ldr     r1, =0x0D000000
        str     r1, [r8]
        str     r9, [r8, #4]
        mov     r1, #68
        strh    r1, [r8, #8]
        ldr     r1, =0x8000
        strh    r1, [r8, #10]
        mov     r0, r9
        mov     r4, #0                  @ the four first bits
        mov     r2, #4
4:      ldrh    r1, [r0], #2
        and     r1, r1, #1
        orr     r4, r1, r4, lsl #1
        subs    r2, r2, #1
        bne     4b
        str     r4, [r11, #0x0C]
        mov     lr, pc                  @ the return: the instruction after the branch
        b       take32
        str     r3, [r11, #0x00]
        mov     lr, pc                  @ the return: the instruction after the branch
        b       take32
        str     r3, [r11, #0x04]
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x20]
5:      b       5b

bits32:                                 @ r3's 32 bits, the highest first, a halfword each at r0
        mov     r2, #32
6:      lsr     r1, r3, #31
        strh    r1, [r0], #2
        lsl     r3, r3, #1
        subs    r2, r2, #1
        bne     6b
        bx      lr

take32:                                 @ 32 halfwords' bit 0 from r0 into r3, the first the highest
        mov     r3, #0
        mov     r2, #32
7:      ldrh    r1, [r0], #2
        and     r1, r1, #1
        orr     r3, r1, r3, lsl #1
        subs    r2, r2, #1
        bne     7b
        bx      lr
        .ltorg
