@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_boot's cartridge (tests/sys/gba/tests.cmake): ARM and Thumb code of ours that leaves what it saw
@ in IWRAM at 03000000h, which the test reads with --peek:
@   00h  a read of the BIOS from outside it, after the boot: the boot's last opcode
@   04h  a read of nothing (01000000h): the open bus, the word at pc + 8
@   08h  a read of the BIOS from the interrupt's handler: the opcode the BIOS fetched calling it
@   0Ch  a read of the BIOS after three VBlankIntrWaits: the opcode after a SWI
@   10h  the vertical blank's interrupts the handler took: 3
@   14h  1 + 2 + ... + 100 in Thumb
@   18h  a byte written to the palette's 05000001h, read as the halfword at 05000000h: in both halves
@   1Ch  a byte written over the OAM's halfword 1234h: lost
@   20h  600D600Dh at the end
@   24h  a halfword AABBh stored at 0E000001h, the save memory's 8-bit bus, read as the byte there: AAh
@ No logo at 04h (the loader does not check it); the header's complement check is the right one.
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPEBOOTTEST"          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0              @ B2h: the fixed byte, the unit, the device
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0xFC                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
main:
        ldr     r11, =0x03000000
        ldr     r10, =0x04000000
        mov     r0, #0
        ldr     r1, [r0]
        str     r1, [r11, #0x00]
        mov     r0, #0x01000000
        ldr     r1, [r0]
        b       1f
        .word   0xDEADBEEF
1:      str     r1, [r11, #0x04]
        ldr     r0, =0x05000000
        mov     r1, #0x7F
        strb    r1, [r0, #1]
        ldrh    r1, [r0]
        str     r1, [r11, #0x18]
        ldr     r0, =0x07000000
        ldr     r1, =0x1234
        strh    r1, [r0]
        mov     r1, #0xFF
        strb    r1, [r0]
        ldrh    r1, [r0]
        str     r1, [r11, #0x1C]
        @ a halfword stored at an odd address of the save memory's 8-bit bus: the byte of its lane, AAh
        ldr     r0, =0x0E000001
        ldr     r1, =0xAABB
        strh    r1, [r0]
        ldrb    r1, [r0]
        str     r1, [r11, #0x24]
        @ the handler at 03007FFCh; the vertical blank's interrupt on: DISPSTAT, IE, IME
        ldr     r0, =0x03007FFC
        ldr     r1, handler_at
        str     r1, [r0]
        mov     r0, #8
        strh    r0, [r10, #4]
        mov     r0, #1
        ldr     r1, =0x200
        strh    r0, [r10, r1]
        ldr     r1, =0x208
        strh    r0, [r10, r1]
        adr     r0, thumb_part + 1
        bx      r0
handler_at:
        .word   0x08000000 + (handler - start)
        .ltorg

        .thumb
thumb_part:
        movs    r4, #3
2:      swi     5                       @ VBlankIntrWait
        subs    r4, #1
        bne     2b
        movs    r0, #0
        ldr     r1, [r0]
        ldr     r2, =0x03000000
        str     r1, [r2, #0x0C]
        ldr     r3, =0x04000200
        movs    r0, #0
        strh    r0, [r3]                @ IE: none
        movs    r0, #0
        movs    r1, #100
3:      adds    r0, r0, r1
        subs    r1, #1
        bne     3b
        str     r0, [r2, #0x14]
        ldr     r0, =0x600D600D
        str     r0, [r2, #0x20]
4:      b       4b
        .ltorg

        .arm
        .balign 4
handler:                                @ r0 is 04000000h, from the BIOS
        ldr     r1, =0x03000000
        ldr     r2, [r1, #0x10]
        add     r2, r2, #1
        str     r2, [r1, #0x10]
        mov     r3, #0
        ldr     r3, [r3]
        str     r3, [r1, #0x08]
        ldr     r3, =0x202
        mov     r2, #1
        strh    r2, [r0, r3]            @ IF: the vertical blank's acknowledged
        ldr     r3, =0x03007FF8
        ldrh    r2, [r3]
        orr     r2, r2, #1
        strh    r2, [r3]                @ the BIOS's flags: the vertical blank's, for IntrWait
        bx      lr
        .ltorg
