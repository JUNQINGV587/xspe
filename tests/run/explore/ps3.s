# SPDX-License-Identifier: GPL-3.0-or-later
# kit --explore on ps3 (tests/run/explore.cmake): a PPU loop that sums N
# words, in the kit's assembler (src/isa/ppc/asm.lisp); its words checked
# with llvm-mc 19.1.7 (-triple=powerpc64 -show-encoding, docs/refs.md
# [LLVMMC-EXPLORE])
	.org 0x10000
	li r3, 0		; 38 60 00 00
loop:
	lwz r4, 0(r5)		; 80 85 00 00
	add r3, r3, r4		; 7c 63 22 14
	addi r5, r5, 4		; 38 a5 00 04
	addic. r6, r6, -1	; 34 c6 ff ff
	bne loop		; 40 82 ff f0
	blr			; 4e 80 00 20
