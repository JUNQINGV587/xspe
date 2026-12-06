@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_sound's cartridge (tests/sys/gba/tests.cmake): the sound's channels as SOUNDCNT_X shows them, and FIFO A fed
@ by DMA1 at timer 0's pace. At 03000000h, read with --peek:
@   00h, 04h  square 1 with a length of 1 (1/256 s): SOUNDCNT_X 81h once started, 80h a frame later (it ran out)
@   08h, 0Ch  square 1 with its sweep up by f >> 1 from 1280: 81h (the trigger's check, 1920, passes), then 80h (the
@            sweep's step writes 1920 and its second check, 2880, passes 2047)
@   10h      square 2, its envelope down from 1 to 0, a frame later: 82h (an envelope at 0 keeps it on)
@   14h      the wave channel started beside it: 86h
@   18h, 1Ch  the sound off: SOUNDCNT_X 0, and SOUND1CNT_L written 77h meanwhile reads 0
@   20h      DMA1's transfers to FIFO A in 64 of timer 0's overflows: 5 (at the 1st, 2nd, 18th, 34th and 50th, when
@            the FIFO held 3 words or fewer: each overflow plays a byte, four a word)
@   24h      600D600Dh at the end
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPESOUND   "          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0x87                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
main:
        ldr     r11, =0x03000000
        ldr     r10, =0x04000000
        add     r9, r10, #0x200         @ IE, IF, IME
        add     r8, r10, #0x80          @ SOUNDCNT_L
        ldr     r0, =0x03007FFC
        ldr     r1, handler_at
        str     r1, [r0]
        mov     r0, #8
        strh    r0, [r10, #4]           @ DISPSTAT: the vertical blank's interrupt
        mov     r0, #1
        strh    r0, [r9]                @ IE: VBlank
        strh    r0, [r9, #8]            @ IME
        mov     r0, #0x80
        strh    r0, [r8, #4]            @ SOUNDCNT_X: on
        @ square 1, a length of 1, its envelope at 15
        add     r7, r10, #0x60
        mov     r0, #0
        strh    r0, [r7]                @ no sweep
        ldr     r0, =0xF03F             @ envelope 15, duty 0, length 64 - 63
        strh    r0, [r7, #2]
        ldr     r0, =0xC700             @ start, the length on, f 700h
        strh    r0, [r7, #4]
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x00]
        swi     0x50000
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x04]
        @ square 1, its sweep up by f >> 1 every step from 1280
        mov     r0, #0x11
        strh    r0, [r7]
        ldr     r0, =0xF000
        strh    r0, [r7, #2]
        ldr     r0, =0x8500             @ start, no length, f 500h
        strh    r0, [r7, #4]
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x08]
        swi     0x50000
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x0C]
        @ square 2, its envelope down from 1
        ldr     r0, =0x1100
        strh    r0, [r7, #8]            @ SOUND2CNT_L
        ldr     r0, =0x8400
        strh    r0, [r7, #0xC]          @ SOUND2CNT_H: start
        swi     0x50000
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x10]
        @ the wave channel
        mov     r0, #0x80
        strh    r0, [r7, #0x10]         @ SOUND3CNT_L: playing
        ldr     r0, =0x8400
        strh    r0, [r7, #0x14]         @ SOUND3CNT_X: start
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x14]
        @ the sound off; a write to SOUND1CNT_L then is lost
        mov     r0, #0
        strh    r0, [r8, #4]
        mov     r0, #0x77
        strh    r0, [r7]
        ldrh    r0, [r8, #4]
        str     r0, [r11, #0x18]
        ldrh    r0, [r7]
        str     r0, [r11, #0x1C]
        @ FIFO A at timer 0's pace, fed by DMA1; timer 1 counts 64 of timer 0's overflows
        mov     r0, #0x80
        strh    r0, [r8, #4]            @ on
        ldr     r0, =0x0B04             @ SOUNDCNT_H: A at 100%, right and left, timer 0, reset
        strh    r0, [r8, #2]
        add     r6, r10, #0xBC          @ DMA1SAD
        add     r0, r11, #0x100
        str     r0, [r6]
        add     r0, r10, #0xA0
        str     r0, [r6, #4]
        ldr     r0, =0xF640             @ on, its interrupt, the FIFO's start, words, repeat, the destination held
        strh    r0, [r6, #10]
        ldr     r0, =0x0210             @ IE: DMA1, timer 1
        strh    r0, [r9]
        add     r5, r10, #0x100
        ldr     r0, =0xFFC0
        strh    r0, [r5, #4]            @ TM1: 64 to go
        mov     r0, #0xC4
        strh    r0, [r5, #6]            @ TM1: count-up, its interrupt, on
        ldr     r0, =0xF000
        strh    r0, [r5]                @ TM0: an overflow every 4096 cycles
        mov     r0, #0x80
        strh    r0, [r5, #2]
1:      ldr     r0, [r11, #0x28]        @ the handler's mark: timer 1 overflowed
        cmp     r0, #0
        beq     1b
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x24]
2:      b       2b
handler_at:
        .word   0x08000000 + (handler - start)
        .ltorg

handler:                                @ r0 is 04000000h, from the BIOS
        add     r1, r0, #0x200
        ldrh    r2, [r1, #2]
        ldrh    r3, [r1]
        and     r2, r2, r3
        strh    r2, [r1, #2]
        ldr     r3, =0x03007FF8
        ldrh    r12, [r3]
        orr     r12, r12, r2
        strh    r12, [r3]
        ldr     r3, =0x03000000
        tst     r2, #0x200              @ DMA1: counted
        ldrne   r12, [r3, #0x20]
        addne   r12, r12, #1
        strne   r12, [r3, #0x20]
        tst     r2, #0x10               @ timer 1: timer 0 stopped, marked
        movne   r12, #0
        addne   r1, r0, #0x100
        strhne  r12, [r1, #2]
        movne   r12, #1
        strne   r12, [r3, #0x28]
        bx      lr
        .ltorg
