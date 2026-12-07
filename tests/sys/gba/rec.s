@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_rec's cartridge (tests/sys/gba/tests.cmake): code the recompiler runs a block at a time (src/rec/a32x86.lisp,
@ src/sys/gbads/cpu.lisp), and what it saw at 03000000h, which the test reads with --peek:
@   00h  the CPSR after MSR clears the flags, then MOVS r0, #F000000Fh, whose rotated immediate gives N and C its
@        bit 31, in the middle of a block: A000001Fh
@   04h  the CPSR after MOVS r0, #0FF00000h, next in that block: 0000001Fh (C its bit 31, 0)
@   08h  MOVCC after a MOVS that set C, in the same block, ran: 0, it did not
@   0Ch  a Thumb function copied to IWRAM returns 1, MOVS r0, #1
@   10h  after a store of MOVS r0, #2 over it: 2
@   14h  after DMA3 wrote MOVS r0, #3 over it: 3
@   18h  VCOUNT read in a block that loops on it, loads between native instructions, until line 100: 64h
@   1Ch  the sum of 100 words read from IWRAM in Thumb, each load in the middle of a block: 4950 (1356h)
@   20h  600D600Dh at the end
@   24h  the sum of a loop in IWRAM whose MOVS r0, #k a DMA at each horizontal blank writes as the loop runs: what
@        the interpreter sums (gba_rec_same)
@   28h  MOVEQ after CMP sets Z and an ADDSNE that does not run: 1, it ran (CMP's Z kept, though ADDSNE writes Z)
@   2Ch  Thumb's NEGS (its V has no plan) native, its flags dead (the ADDS after it writes them): -5 + 1, FFFFFFFCh
@   30h  NEGS of 80000000h where a BVS reads its V (1, the negation overflows), interpreted, its block ended
@        there: 1, the branch taken
@   34h  LDRBEQ, interpreted in the middle of its block, after CMP sets Z, an ADDS after it writing the flags
@        again: the byte it loads, 78h (CMP's Z put in the CPSR: the interpreter reads it)
@   38h  ADCS after an ADDS that sets C, whose N and Z a MOVS writes again (their commits left out, C's kept): 1
@   3Ch  BEQ after a plain branch that ends the block of an ADDS that sets Z: 1, taken (the block's end reads
@        every flag)
@ gba_rec_same runs it, and the other cartridges here, interpreted and recompiled: every line they say but the
@ recompiler's counts is the same, the frames' hashes and the state's hash too.
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPERECBLOCK"          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0              @ B2h: the fixed byte, the unit, the device
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0x2B                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
main:
        ldr     r11, =0x03000000
        ldr     r10, =0x04000000
        @ MOVS with a rotated immediate: N and C both its bit 31; MSR ends a block, so each MOVS is the second
        @ instruction of one
        msr     cpsr_f, #0
        mov     r3, #0
        movs    r0, #0xF000000F
        mrs     r1, cpsr
        movs    r0, #0x0FF00000
        mrs     r2, cpsr
        msr     cpsr_f, #0
        mov     r3, #0
        movs    r0, #0xF000000F
        movcc   r3, #1
        str     r1, [r11, #0x00]
        str     r2, [r11, #0x04]
        str     r3, [r11, #0x08]
        @ a flag's commit left out only where a later instruction writes it: not a conditional one that does not run
        mov     r3, #0
        mov     r0, #0
        cmp     r0, #0                  @ Z set
        addsne  r0, r0, #1              @ not run: Z stays set
        moveq   r3, #1
        str     r3, [r11, #0x28]
        @ an interpreted instruction reads every flag: LDRBEQ's Z is CMP's, though the ADDS after them writes Z
        adr     r4, word_12345678
        mov     r1, #0
        msr     cpsr_f, #0              @ Z clear in the CPSR; MSR ends a block
        mov     r0, #0
        cmp     r0, #0
        ldrbeq  r1, [r4]
        adds    r6, r0, #1
        str     r1, [r11, #0x34]
        @ a Thumb function in IWRAM, run, then changed by a store and by DMA3, run after each
        ldr     r4, =0x03001000
        ldr     r0, thumb_func
        str     r0, [r4]
        add     r5, r4, #1
        mov     lr, pc
        bx      r5
        str     r0, [r11, #0x0C]
        ldr     r0, =0x2002             @ MOVS r0, #2
        strh    r0, [r4]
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
        @ a Thumb loop in IWRAM polls VCOUNT up to line 150 and adds r0 each pass, while DMA1 writes MOVS r0, #k
        @ over its MOVS at each horizontal blank, k counting up: the loop's block dropped and made again each line
        ldr     r4, =0x03001100
        ldr     r0, poll_at
        ldmia   r0, {r1-r3}
        stmia   r4, {r1-r3}
        ldr     r0, movs_k_at
        str     r0, [r10, #0xBC]        @ DMA1SAD
        add     r0, r4, #2
        str     r0, [r10, #0xC0]        @ DMA1DAD: the MOVS
        ldr     r0, =0xA2400001         @ a halfword at each horizontal blank, repeated, its destination fixed
        str     r0, [r10, #0xC4]
        mov     r3, r10
        mov     r6, #0
        add     r5, r4, #1
        mov     lr, pc
        bx      r5
        mov     r0, #0
        strh    r0, [r10, #0xC6]        @ DMA1 off
        str     r6, [r11, #0x24]
        @ the words 0 to 99 at 03002000h
        ldr     r4, =0x03002000
        mov     r0, #0
1:      str     r0, [r4, r0, lsl #2]
        add     r0, r0, #1
        cmp     r0, #100
        bne     1b
        adr     r0, thumb_part + 1
        bx      r0
word_12345678:
        .word   0x12345678
thumb_func:
        .short  0x2001                  @ MOVS r0, #1
        .short  0x4770                  @ BX LR
movs_3:
        .short  0x2003                  @ MOVS r0, #3
        .short  0
poll_at:
        .word   0x08000000 + (poll_loop - start)
movs_k_at:
        .word   0x08000000 + (movs_k - start)
        .ltorg

        .thumb
thumb_part:
        ldr     r2, =0x03000000
        ldr     r3, =0x04000000
        @ VCOUNT until line 100, a load between native instructions
2:      ldrh    r1, [r3, #6]
        adds    r0, r1, #0
        subs    r0, #100
        bne     2b
        str     r1, [r2, #0x18]
        @ the words at 03002000h summed, each load in the middle of a block
        ldr     r4, =0x03002000
        movs    r0, #0
        movs    r5, #100
3:      ldr     r1, [r4]
        adds    r0, r0, r1
        adds    r4, #4
        subs    r5, #1
        bne     3b
        str     r0, [r2, #0x1C]
        @ NEGS, its flags dead: native only under that contract (isel's dead-fields)
        movs    r0, #5
        negs    r0, r0
        adds    r0, #1
        str     r0, [r2, #0x2C]
        @ the same where BVS reads its V: interpreted, and the block ends there
        movs    r0, #1
        lsls    r0, r0, #31
        negs    r0, r0
        bvs     5f
        movs    r3, #0
        b       6f
5:      movs    r3, #1
6:      str     r3, [r2, #0x30]
        @ ADDS's N and Z dead (MOVS writes them), its C and V live (ADCS reads the CPSR)
        movs    r0, #1
        lsls    r0, r0, #31
        adds    r0, r0, r0
        movs    r1, #2
        movs    r3, #0
        adcs    r3, r3
        str     r3, [r2, #0x38]
        @ a block ended by a plain branch: its ADDS's Z is the next block's
        movs    r0, #0
        adds    r0, #0
        b       7f
7:      beq     8f
        movs    r3, #2
        b       9f
8:      movs    r3, #1
9:      str     r3, [r2, #0x3C]
        ldr     r0, =0x600D600D
        str     r0, [r2, #0x20]
4:      b       4b
        .ltorg

        .balign 4
poll_loop:                              @ Thumb, copied to 03001100h
        .short  0x88D9                  @ LDRH r1, [r3, #6]: VCOUNT
        .short  0x2001                  @ MOVS r0, #1, which DMA1 writes over
        .short  0x1836                  @ ADDS r6, r6, r0
        .short  0x2996                  @ CMP r1, #150
        .short  0xD1FA                  @ BNE the LDRH
        .short  0x4770                  @ BX LR
movs_k:                                 @ MOVS r0, #k for k of 2 to 255
        .set    k, 2
        .rept   254
        .short  0x2000 + k
        .set    k, k + 1
        .endr
