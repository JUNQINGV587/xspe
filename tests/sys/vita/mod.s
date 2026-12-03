@ SPDX-License-Identifier: GPL-3.0-or-later
@ mod.s - a relocatable Vita module that sys.s loads with sceKernelLoadStartModule (vita_sys), as
@ app0:sce_module/mod.suprx: its module_start(args, argp) returns args + 0x40 (its status), its module_stop 0, and
@ it exports TestMod (NID 0x33333333) mod_value (NID 0xCCCC0001), which returns 0x77. lib.s's layout. Our own code:
@ no game content.
        .syntax unified
        .arch armv7-a
        .thumb
        .text
        .globl seg0
seg0:
        .thumb_func
mod_start:
        adds r0, r0, #0x40
        bx lr
        .thumb_func
mod_stop:
        movs r0, #0
        bx lr
        .thumb_func
mod_value:
        movs r0, #0x77
        bx lr
        .align 2
mod_name:
        .asciz "TestMod"
        .align 2
exp_nids:
        .word 0xCCCC0001
exp_ents:
        .word 0                 @ relocated: mod_value+1
own_nids:
        .word 0x935CD196, 0x79F8E492    @ module_start, module_stop
own_ents:
        .word 0, 0              @ relocated: mod_start+1, mod_stop+1
        .align 2
exp_top:
        .short 0x20, 1, 1, 1
        .word 0, 0, 0x33333333
mod_name_p:
        .word 0
exp_nids_p:
        .word 0
exp_ents_p:
        .word 0
        .short 0x20, 1, 0x8000, 2
        .word 0, 0, 0, 0
own_nids_p:
        .word 0
own_ents_p:
        .word 0
exp_end:
        .align 2
        .globl __sce_modinfo
__sce_modinfo:
        .short 0, 0x101
        .ascii "TestMod"
        .space 20
        .byte 0
        .word 0, exp_top - seg0, exp_end - seg0, exp_end - seg0, exp_end - seg0
        .word 0x12345679, 0, 0, 0
        .word 0xFFFFFFFF, 0xFFFFFFFF, 0, 0, 0, 0
        .macro abs32 at, seg, to
        .word (2 << 8) | (\seg << 4)
        .word \to
        .word \at - seg0
        .endm
        .globl __sce_rela_start
__sce_rela_start:
        abs32 exp_ents, 0, mod_value-seg0
        abs32 own_ents, 0, mod_start-seg0
        abs32 own_ents+4, 0, mod_stop-seg0
        abs32 mod_name_p, 0, mod_name-seg0
        abs32 exp_nids_p, 0, exp_nids-seg0
        abs32 exp_ents_p, 0, exp_ents-seg0
        abs32 own_nids_p, 0, own_nids-seg0
        abs32 own_ents_p, 0, own_ents-seg0
        .globl __sce_rela_end
__sce_rela_end:

        .data
        .globl seg1
seg1:
        .word 0
