# SPDX-License-Identifier: GPL-3.0-or-later
# gc_rec's DOL (mkdol.cmake): our own code, no game content, which the recompiler runs a block at a time
# (src/rec/ppcx86.lisp, src/sys/gc/loop.lisp). A DOL header of one text section at 80003100h, its entry there,
# assembled with the code. What it saw at 80200000h, which the test reads with --peek 0x00200000:
#   00h  a function in MEM1 (80100000h) run: 1, li r3, 1
#   04h  after a store of li r3, 2 over it (and dcbst, icbi): 2
#   08h  a loop of 100 addi of 3 run as blocks: 300 (12Ch)
#   0Ch  the time base's ticks across a loop of 120 instructions (mftb, an interpreted instruction that reads the
#        machine's time): what the interpreter reads (gc_rec_same)
#   10h  a load in the middle of a block, then native instructions on it: 0102 0304h + 1
#   14h  600D600Dh at the end
# gc_rec_same runs it interpreted and recompiled: the same lines.
        .text
header:
        .long   code - header           # text section 0's offset in the file
        .fill   6, 4, 0
        .fill   11, 4, 0                # the data sections' offsets
        .long   0x80003100              # text section 0's address
        .fill   6, 4, 0
        .fill   11, 4, 0
        .long   end - code              # text section 0's size
        .fill   6, 4, 0
        .fill   11, 4, 0
        .long   0, 0                    # the BSS: none
        .long   0x80003100              # the entry
        .org    0x100
code:
        lis     31, 0x8020              # what it saw
        # a function in MEM1, run, then changed by a store and run again
        lis     4, 0x8010
        lis     5, 0x3860
        ori     5, 5, 1                 # li r3, 1
        stw     5, 0(4)
        lis     5, 0x4E80
        ori     5, 5, 0x0020            # blr
        stw     5, 4(4)
        dcbst   0, 4
        sync
        icbi    0, 4
        isync
        mtctr   4
        bctrl
        stw     3, 0(31)
        lis     5, 0x3860
        ori     5, 5, 2                 # li r3, 2
        stw     5, 0(4)
        dcbst   0, 4
        sync
        icbi    0, 4
        isync
        mtctr   4
        bctrl
        stw     3, 4(31)
        # a loop of native instructions
        li      3, 0
        li      6, 100
        mtctr   6
1:      addi    3, 3, 3
        bdnz    1b
        stw     3, 8(31)
        # the time base's ticks across 120 instructions
        mftb    7
        li      6, 60
        mtctr   6
2:      addi    3, 3, 1
        bdnz    2b
        mftb    8
        subf    9, 7, 8
        stw     9, 12(31)
        # a load in the middle of a block
        lis     5, 0x0102
        ori     5, 5, 0x0304
        stw     5, 0x20(31)
        li      3, 0
        lwz     3, 0x20(31)
        addi    3, 3, 1
        stw     3, 16(31)
        lis     5, 0x600D
        ori     5, 5, 0x600D
        stw     5, 20(31)
3:      b       3b
end:
