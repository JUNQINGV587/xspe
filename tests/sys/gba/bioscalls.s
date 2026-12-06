@ SPDX-License-Identifier: GPL-3.0-or-later
@ gba_bioscalls' cartridge (tests/sys/gba/tests.cmake): the HLE BIOS's calls that end at once, on inputs whose
@ results are worked out by hand from GBATEK's "GBA BIOS Functions" (calls.lisp says each rule). At 03000000h, read
@ with --peek:
@   00h-08h  Div(7, -2): -3 (FFFFFFFDh), 1, |q| 3
@   0Ch-14h  Div(5, 0): 1, 5, 1 (the BIOS would loop; the values a caller sees)
@   18h      Sqrt(1000): 31 (1Fh)
@   1Ch-24h  ArcTan2(100h, 100h): 2000h (45 degrees in a 16-bit turn), R1 FFFFC000h (its ArcTan's a), R3 170h
@   28h      GetBiosChecksum: BAAE187Fh
@   2Ch      BitUnPack of A5h from 1 bit to 4 bits, the offset 1 added to the units not zero: 20200202h
@   30h-38h  LZ77UnCompWram of "ABC" and a back reference of 6 at a distance of 3: "ABCABCABC"
@   40h-44h  RLUnCompWram of a run of 5 "Z" and the bytes "xy": "ZZZZZxy"
@   48h      Diff8bitUnFilterWram of 1, 1, 1, 1: 04030201h
@   4Ch-50h  ObjAffineSet of the scale 1.0 at 90 degrees (4000h), a stride of 2: pa 0, pb FF00h, pc 100h, pd 0
@   54h      CpuFastSet's fill of 3 words, rounded up to 8: the 8th word is the fill (CAFEF00Dh)
@   58h      MidiKey2Freq of a 10000h rate at key 168 (an octave below 180): 8000h
@   5Ch      RegisterRamReset(1) over an EWRAM word: 0
@   7Ch      600D600Dh at the end
        .syntax unified
        .arm
        .text
start:
        b       main
        .space  0xA0 - (. - start)
        .ascii  "XSPEBIOSCALL"          @ A0h: the title
        .ascii  "XSPE"                  @ ACh: the game code
        .ascii  "01"                    @ B0h: the maker code
        .byte   0x96, 0, 0
        .space  7
        .byte   0                       @ BCh: the version
        .byte   0x27                    @ BDh: -(the sum of A0h-BCh) - 19h
        .space  2
main:
        ldr     r11, =0x03000000
        mov     r0, #7
        mvn     r1, #1                  @ -2
        swi     0x60000                 @ Div
        stmia   r11, {r0, r1}
        str     r3, [r11, #0x08]
        mov     r0, #5
        mov     r1, #0
        swi     0x60000
        str     r0, [r11, #0x0C]
        str     r1, [r11, #0x10]
        str     r3, [r11, #0x14]
        ldr     r0, =1000
        swi     0x80000                 @ Sqrt
        str     r0, [r11, #0x18]
        mov     r0, #0x100
        mov     r1, #0x100
        swi     0xA0000                 @ ArcTan2
        str     r0, [r11, #0x1C]
        str     r1, [r11, #0x20]
        str     r3, [r11, #0x24]
        swi     0xD0000                 @ GetBiosChecksum
        str     r0, [r11, #0x28]
        ldr     r0, unpack_src
        add     r1, r11, #0x2C
        ldr     r2, unpack_info
        swi     0x100000                @ BitUnPack
        ldr     r0, lz_src
        add     r1, r11, #0x30
        swi     0x110000                @ LZ77UnCompWram
        ldr     r0, rl_src
        add     r1, r11, #0x40
        swi     0x140000                @ RLUnCompWram
        ldr     r0, diff_src
        add     r1, r11, #0x48
        swi     0x160000                @ Diff8bitUnFilterWram
        ldr     r0, affine_src
        add     r1, r11, #0x4C
        mov     r2, #1
        mov     r3, #2
        swi     0xF0000                 @ ObjAffineSet
        ldr     r0, =0xCAFEF00D
        str     r0, [r11, #0x80]
        add     r0, r11, #0x80
        add     r1, r11, #0x60          @ eight words from 60h: the eighth at 7Ch, then overwritten below
        ldr     r2, =0x01000003         @ fill, 3 words
        swi     0xC0000                 @ CpuFastSet
        ldr     r0, [r11, #0x7C]
        str     r0, [r11, #0x54]
        ldr     r0, wave_src
        mov     r1, #168
        mov     r2, #0
        swi     0x1F0000                @ MidiKey2Freq
        str     r0, [r11, #0x58]
        ldr     r0, =0x02000000
        ldr     r1, =0x12345678
        str     r1, [r0]
        mov     r0, #1
        swi     0x10000                 @ RegisterRamReset: EWRAM
        ldr     r0, =0x02000000
        ldr     r0, [r0]
        str     r0, [r11, #0x5C]
        ldr     r0, =0x600D600D
        str     r0, [r11, #0x7C]
1:      b       1b
unpack_src:
        .word   0x08000000 + (unpack_data - start)
unpack_info:
        .word   0x08000000 + (unpack_head - start)
lz_src:
        .word   0x08000000 + (lz_data - start)
rl_src:
        .word   0x08000000 + (rl_data - start)
diff_src:
        .word   0x08000000 + (diff_data - start)
affine_src:
        .word   0x08000000 + (affine_data - start)
wave_src:
        .word   0x08000000 + (wave_data - start)
        .ltorg
        .balign 4
unpack_head:                            @ the length 1, widths 1 and 4, the offset 1 to the units not zero
        .hword  1
        .byte   1, 4
        .word   1
unpack_data:
        .byte   0xA5
        .balign 4
lz_data:                                @ 9 bytes: A B C, then 6 from 3 back
        .word   0x00000910
        .byte   0x10, 0x41, 0x42, 0x43, 0x30, 0x02
        .balign 4
rl_data:                                @ 7 bytes: a run of 5 Z, then x y
        .word   0x00000730
        .byte   0x82, 0x5A, 0x01, 0x78, 0x79
        .balign 4
diff_data:                              @ 4 bytes, each 1 more than the one before
        .word   0x00000481
        .byte   1, 1, 1, 1
        .balign 4
affine_data:                            @ the scale 1.0 and 1.0, the angle 90 degrees
        .hword  0x0100, 0x0100, 0x4000, 0
wave_data:                              @ a wave's header: its rate at +4
        .word   0, 0x10000
