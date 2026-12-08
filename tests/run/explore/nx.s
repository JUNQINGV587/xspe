// SPDX-License-Identifier: GPL-3.0-or-later
// kit --explore on nx (tests/run/explore.cmake): A64 has no assembler in
// xspe, so the words are given; each one checked with llvm-mc 19.1.7
// (-triple=aarch64 -show-encoding, docs/refs.md [LLVMMC-EXPLORE]), its
// source in the comment
	.org 0x10000
loop:
	.word 0x91048c41	// add x1, x2, #291
	.word 0x8b030041	// add x1, x2, x3
	.word 0xf9400424	// ldr x4, [x1, #8]
	.word 0x9b020c25	// madd x5, x1, x2, x3
	.word 0xd1000400	// sub x0, x0, #1
	.word 0xb5ffff60	// cbnz x0, loop
	.word 0xd65f03c0	// ret
