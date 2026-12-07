@ SPDX-License-Identifier: GPL-3.0-or-later
@ rec9.s - nds_rec's ARM9 program (mkcard.cmake), at 02000000h: our own code, no game content, run a block at a time
@ by the recompiler (src/rec/a32x86.lisp, src/sys/gbads/cpu.lisp). What it saw at 02300000h, which the test reads
@ with --peek:
@   00h  the CPSR after MSR clears the flags, then MOVS r0, #F000000Fh, in the middle of a block: A000001Fh
@   04h  the CPSR after MOVS r0, #0FF00000h, next in that block: 0000001Fh
@   08h  a Thumb function copied to the ITCM (100h) returns 1, MOVS r0, #1
@   0Ch  after a store of MOVS r0, #2 over it: 2
@   10h  the same function in main memory (02200000h): 1
@   14h  after DMA3 wrote MOVS r0, #3 over it: 3
@   18h  an ARM function at 020FFFF8h that runs on past 02100000h, run as one block: 1
@   1Ch  the DTCM then put at 02100000h (CP15) with MOV r0, #2 there, the function run again: 2, its last two
@        instructions the DTCM's
@   20h  VCOUNT polled until line 150, its load in the middle of a block: 96h
@   24h  600D600Dh at the end
@ nds_rec_same runs it, and nds_arm7_card's card, interpreted and recompiled: the same lines and state hash.
        .syntax unified
        .arm
        .text
start:
        ldr     r11, =0x02300000        @ what it saw
        ldr     r10, =0x04000000
        @ MOVS with a rotated immediate: N and C both its bit 31; MSR ends a block, so each MOVS is the second
        @ instruction of one
        msr     cpsr_f, #0
        mov     r3, #0
        movs    r0, #0xF000000F
        mrs     r1, cpsr
        movs    r0, #0x0FF00000
        mrs     r2, cpsr
        str     r1, [r11, #0x00]
        str     r2, [r11, #0x04]
        @ a Thumb function in the ITCM, run, then changed by a store and run again
        mov     r4, #0x100
        ldr     r0, thumb_func
        str     r0, [r4]
        add     r5, r4, #1
        mov     lr, pc
        bx      r5
        str     r0, [r11, #0x08]
        ldr     r0, =0x2002             @ MOVS r0, #2
        strh    r0, [r4]
        mov     lr, pc
        bx      r5
        str     r0, [r11, #0x0C]
        @ the same in main memory, then changed by DMA3 (a DMA does not see the TCMs)
        ldr     r4, =0x02200000
        ldr     r0, thumb_func
        str     r0, [r4]
        add     r5, r4, #1
        mov     lr, pc
        bx      r5
        str     r0, [r11, #0x10]
        adr     r0, movs_3
        str     r0, [r10, #0xD4]        @ DMA3SAD
        str     r4, [r10, #0xD8]        @ DMA3DAD
        ldr     r0, =0x80000001         @ one halfword, at once
        str     r0, [r10, #0xDC]
        mov     lr, pc
        bx      r5
        str     r0, [r11, #0x14]
        @ a function across 02100000h, run as a block; then the DTCM put over its second half, and run again
        ldr     r4, =0x020FFFF8
        adr     r0, across
        ldmia   r0, {r0-r3}
        stmia   r4, {r0-r3}
        mov     lr, pc
        bx      r4
        str     r0, [r11, #0x18]
        ldr     r0, =0x0210000A         @ the DTCM at 02100000h, 16 KiB (CP15 c9,c1,0)
        mcr     p15, 0, r0, c9, c1, 0
        ldr     r4, =0x02100000
        ldr     r0, =0xE3A00002         @ MOV r0, #2
        ldr     r1, =0xE12FFF1E         @ BX LR
        stmia   r4, {r0, r1}            @ into the DTCM
        ldr     r4, =0x020FFFF8
        mov     lr, pc
        bx      r4
        str     r0, [r11, #0x1C]
        @ VCOUNT until line 150, a load between native instructions
1:      ldrh    r1, [r10, #6]
        cmp     r1, #150
        bne     1b
        str     r1, [r11, #0x20]
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x24]
2:      b       2b

thumb_func:
        .short  0x2001                  @ MOVS r0, #1
        .short  0x4770                  @ BX LR
movs_3:
        .short  0x2003                  @ MOVS r0, #3
        .short  0
across:                                 @ ARM, copied to 020FFFF8h: its last two instructions at 02100000h
        mov     r0, r0
        mov     r0, r0
        mov     r0, #1
        bx      lr
        .ltorg
