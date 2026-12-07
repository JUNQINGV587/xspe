@ SPDX-License-Identifier: GPL-3.0-or-later
@ rec7.s - nds_rec's ARM7 program (mkcard.cmake), at 02380000h: our own code, no game content. The card's ARM7 runs
@ its own program (the card has no SDK's module parameters); this one waits.
        .syntax unified
        .arm
        .text
start:
        b       start
