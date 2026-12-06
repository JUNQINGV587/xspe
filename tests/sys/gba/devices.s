@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_devices' cartridge (tests/sys/gba/tests.cmake): the timers, the DMA channels and the interrupts they and the
@ display raise. What it saw at 03000000h, which the test reads with --peek:
@   00h  timer 0 read at once after its start at a prescaler of 1024, its reload 1234h: 1234h
@   04h  DMA3CNT_H after an immediate transfer of words with its interrupt: 4400h (bit 15 clear)
@   10h  VCOUNT in the handler of the VCount interrupt at line 100: 64h
@   14h  the halfwords a DMA1 at each horizontal blank (one unit, repeat) wrote between two vertical blanks: 160
@   18h  timer 0's interrupts: 1 (its handler stops it; it woke the CPU from HALTCNT's halt)
@   1Ch  DMA3's interrupts: 1
@   20h  600D600Dh at the end
@   40h-4Fh  four words DMA3 copied from the cartridge: 11111111h ... 44444444h
@   60h-6Fh  eight halfwords DMA3 filled from one in IWRAM (its source held): BEEFh
@   80h  two halfwords DMA3 moved from the cartridge, its source held: the source counts up there, 1234BEEFh
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPEDEVICES "          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0x4D                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
main:
        ldr     r11, =0x03000000
        ldr     r10, =0x04000000
        add     r9, r10, #0x200         @ IE, IF, IME
        add     r7, r10, #0x100         @ the timers
        ldr     r0, =0x03007FFC
        ldr     r1, handler_at
        str     r1, [r0]
        mov     r0, #1
        strh    r0, [r9, #8]            @ IME on
        @ timer 0 at a prescaler of 1024, read at once
        ldr     r0, =0x1234
        strh    r0, [r7]
        mov     r0, #0x83
        strh    r0, [r7, #2]
        ldrh    r1, [r7]
        str     r1, [r11, #0x00]
        mov     r0, #0
        strh    r0, [r7, #2]
        @ DMA3: four words from the cartridge, its interrupt on
        ldr     r0, =0x0800
        strh    r0, [r9]                @ IE: DMA3
        add     r8, r10, #0xD4          @ DMA3SAD
        ldr     r0, table_at
        str     r0, [r8]
        ldr     r0, =0x03000040
        str     r0, [r8, #4]
        mov     r0, #4
        strh    r0, [r8, #8]
        ldr     r0, =0xC400             @ on, its interrupt, words
        strh    r0, [r8, #10]
        ldrh    r0, [r8, #10]
        str     r0, [r11, #0x04]
        @ DMA3: eight halfwords from one in IWRAM, the source held
        ldr     r0, =0xBEEF
        add     r1, r11, #0x204
        strh    r0, [r1]
        str     r1, [r8]
        ldr     r0, =0x03000060
        str     r0, [r8, #4]
        mov     r0, #8
        strh    r0, [r8, #8]
        ldr     r0, =0x8100             @ on, the source held
        strh    r0, [r8, #10]
        @ DMA3: two halfwords from the cartridge, the source held: it counts up there
        ldr     r0, beef_at
        str     r0, [r8]
        ldr     r0, =0x03000080
        str     r0, [r8, #4]
        mov     r0, #2
        strh    r0, [r8, #8]
        ldr     r0, =0x8100
        strh    r0, [r8, #10]
        @ timer 0 wakes the halted CPU: its reload FFF0h at a prescaler of 64, its interrupt
        mov     r0, #0x08
        strh    r0, [r9]                @ IE: timer 0
        ldr     r0, =0xFFF0
        strh    r0, [r7]
        mov     r0, #0xC1
        strh    r0, [r7, #2]
        mov     r0, #0
        strb    r0, [r10, #0x301]       @ HALTCNT: halt
        @ the VCount interrupt at line 100, waited for with IntrWait
        ldr     r0, =0x6420             @ DISPSTAT: VCOUNT 100, its interrupt
        strh    r0, [r10, #4]
        mov     r0, #4
        strh    r0, [r9]                @ IE: VCount
        mov     r0, #1
        mov     r1, #4
        swi     0x40000                 @ IntrWait
        @ DMA1 at each horizontal blank between two vertical blanks
        mov     r0, #8
        strh    r0, [r10, #4]           @ DISPSTAT: the vertical blank's interrupt
        mov     r0, #1
        strh    r0, [r9]                @ IE: VBlank
        mov     r0, #1
        add     r1, r11, #0x200
        strh    r0, [r1]                @ the unit: 1
        swi     0x50000                 @ VBlankIntrWait
        add     r8, r10, #0xBC          @ DMA1SAD
        add     r0, r11, #0x200
        str     r0, [r8]
        ldr     r0, =0x02000000
        str     r0, [r8, #4]
        mov     r0, #1
        strh    r0, [r8, #8]
        ldr     r0, =0xA300             @ on, the horizontal blank, repeat, the source held
        strh    r0, [r8, #10]
        swi     0x50000                 @ VBlankIntrWait
        mov     r0, #0
        strh    r0, [r8, #10]
        ldr     r0, =0x02000000         @ the halfwords that are 1 among the first 256
        mov     r1, #0
        mov     r2, #256
1:      ldrh    r3, [r0], #2
        cmp     r3, #1
        addeq   r1, r1, #1
        subs    r2, r2, #1
        bne     1b
        str     r1, [r11, #0x14]
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x20]
2:      b       2b
handler_at:
        .word   0x08000000 + (handler - start)
table_at:
        .word   0x08000000 + (table - start)
beef_at:
        .word   0x08000000 + (beef - start)
table:
        .word   0x11111111, 0x22222222, 0x33333333, 0x44444444
beef:
        .hword  0xBEEF, 0x1234
        .ltorg

handler:                                @ r0 is 04000000h, from the BIOS
        add     r1, r0, #0x200
        ldrh    r2, [r1, #2]            @ IF
        ldrh    r3, [r1]                @ IE
        and     r2, r2, r3
        strh    r2, [r1, #2]            @ acknowledged
        ldr     r3, =0x03007FF8
        ldrh    r12, [r3]
        orr     r12, r12, r2
        strh    r12, [r3]               @ the BIOS's flags, for IntrWait
        ldr     r3, =0x03000000
        tst     r2, #0x08               @ timer 0: counted and stopped
        ldrne   r12, [r3, #0x18]
        addne   r12, r12, #1
        strne   r12, [r3, #0x18]
        movne   r12, #0
        addne   r1, r0, #0x100
        strhne  r12, [r1, #2]
        tst     r2, #0x04               @ VCount: the line
        ldrhne  r12, [r0, #6]
        strne   r12, [r3, #0x10]
        tst     r2, #0x800              @ DMA3: counted
        ldrne   r12, [r3, #0x1C]
        addne   r12, r12, #1
        strne   r12, [r3, #0x1C]
        bx      lr
        .ltorg
