@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_rec_lines' cartridge (tests/sys/gba/tests.cmake): data beside code in IWRAM, as a sound driver keeps its work
@ area right after its routine. A Thumb function at 03001000h (MOVS r0, #1; BX LR) is called 60 times, and after
@ each call the loop stores its count to the word right after the function, 03001004h; then a store of MOVS r0, #2
@ over the function, and one more call. What it saw at 03000000h, which the test reads with --peek:
@   00h  the sum of the 60 calls: 60 (3Ch)
@   04h  the call after the store over the function: 2
@   08h  the word after the function: 60 (3Ch)
@   0Ch  600D600Dh at the end
@ A recompiled run says one line of code stored to with blocks, the function's: the stores to the word after it
@ reach no line a block holds code of (src/sys/gbads/board.lisp's 4-byte lines).
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPERECDATA "          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0              @ B2h: the fixed byte, the unit, the device
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0x5C                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
main:
        ldr     r11, =0x03000000
        ldr     r4, =0x03001000
        ldr     r0, thumb_func
        str     r0, [r4]
        add     r5, r4, #1
        mov     r6, #0                  @ the sum
        mov     r7, #0                  @ the count
1:      mov     lr, pc
        bx      r5
        add     r6, r6, r0
        add     r7, r7, #1
        str     r7, [r4, #4]            @ the word after the function
        cmp     r7, #60
        bne     1b
        str     r6, [r11, #0x00]
        ldr     r0, =0x2002             @ MOVS r0, #2
        strh    r0, [r4]
        mov     lr, pc
        bx      r5
        str     r0, [r11, #0x04]
        ldr     r0, [r4, #4]
        str     r0, [r11, #0x08]
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x0C]
2:      b       2b
        .ltorg
        .balign 4
thumb_func:
        .short  0x2001                  @ MOVS r0, #1
        .short  0x4770                  @ BX LR
