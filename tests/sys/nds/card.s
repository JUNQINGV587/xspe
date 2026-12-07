@ SPDX-License-Identifier: GPL-3.0-or-later
@ card.s - nds_arm7_card's card image (mkcard.cmake): a DS card header and the two programs, card9.bin (card9.s,
@ to 02000000h) and card7.bin (card7.s, to 02380000h), each at a 200h boundary; with REC (--defsym) nds_rec's,
@ the two programs rec9.s's and rec7.s's. No secure area, no file tables, no
@ logo; CRC (--defsym) is the header's CRC-16 of 000h-15Dh, worked out by mkcard.cmake.
        .text
header:
        .ifdef  REC
        .ascii  "XSPERECBLOCK"          @ 000h the title: nds_rec's card
        .else
        .ascii  "XSPEARM7TEST"          @ 000h the title
        .endif
        .ascii  "XSPE01"                @ 00Ch the game code, 010h the maker
        .org    0x20
        .word   arm9 - header, 0x02000000, 0x02000000, arm9_end - arm9  @ 020h the ARM9 program: offset, entry,
        .word   arm7 - header, 0x02380000, 0x02380000, arm7_end - arm7  @ address, size; 030h the ARM7 program
        .org    0x80
        .word   end - header            @ 080h the ROM size used
        .word   0x200                   @ 084h the header's size
        .org    0x15E
        .short  CRC                     @ 15Eh the header's CRC-16
        .org    0x200
arm9:   .incbin "card9.bin"
arm9_end:
        .balign 0x200
arm7:   .incbin "card7.bin"
arm7_end:
        .balign 0x200
end:
