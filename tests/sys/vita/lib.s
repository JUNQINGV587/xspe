@ SPDX-License-Identifier: GPL-3.0-or-later
@ lib.s - a relocatable Vita module for the loader's tests (ET_SCE_RELEXEC once vitapack wraps it), linked at 0:
@ its exports (library TestLib, NID 0x11111111: lib_add, lib_value_ptr and the variable counter; the module's
@ own module_start), and its SCE relocations, written here as format 0 entries between __sce_rela_start and
@ __sce_rela_end (the patched segment, the symbol's segment, the code; the addend and the offset from the
@ segments' starts). Our own code: no game content.
        .syntax unified
        .arch armv7-a
        .thumb
        .text
        .globl seg0
seg0:
        .thumb_func
lib_start:                      @ module_start: success
        movs r0, #0
        bx lr
        .thumb_func
lib_add:                        @ r0 + r1
        adds r0, r0, r1
        bx lr
        .thumb_func
lib_value_ptr:                  @ the address of value (a MOVW/MOVT pair the loader relocates to the data segment)
movw_at:
        movw r0, #0
        movt r0, #0
        bx lr
        .align 2
lib_name:
        .asciz "TestLib"
        .align 2
exp_nids:
        .word 0xAAAA0001, 0xAAAA0002, 0xBBBB0001
exp_ents:
        .word 0, 0, 0           @ relocated: lib_add+1, lib_value_ptr+1, counter
own_nids:
        .word 0x935CD196        @ module_start
own_ents:
        .word 0                 @ relocated: lib_start+1
        .align 2
exp_top:
        .short 0x20, 1, 1, 2    @ size, version, attributes, functions
        .word 1, 0, 0x11111111  @ variables, TLS variables, the library's NID
lib_name_p:
        .word 0                 @ relocated: lib_name
exp_nids_p:
        .word 0                 @ relocated: exp_nids
exp_ents_p:
        .word 0                 @ relocated: exp_ents
        .short 0x20, 1, 0x8000, 1
        .word 0, 0, 0, 0
own_nids_p:
        .word 0                 @ relocated: own_nids
own_ents_p:
        .word 0                 @ relocated: own_ents
exp_end:
        .align 2
        .globl __sce_modinfo
__sce_modinfo:
        .short 0, 0x101
        .ascii "TestLib"
        .space 20
        .byte 0
        .word 0, exp_top - seg0, exp_end - seg0, exp_end - seg0, exp_end - seg0
        .word 0x12345678, 0, 0, 0
        .word 0xFFFFFFFF, 0xFFFFFFFF, 0, 0, 0, 0
@ the relocations: format 0, 12 bytes: (code2 << 20 | dist2 << 28) | patchseg << 16 | code << 8 | symseg << 4,
@ the addend, the offset
        .macro abs32 at, seg, to
        .word (2 << 8) | (\seg << 4)
        .word \to
        .word \at - seg0
        .endm
        .globl __sce_rela_start
__sce_rela_start:
        abs32 exp_ents, 0, lib_add-seg0
        abs32 exp_ents+4, 0, lib_value_ptr-seg0
        abs32 exp_ents+8, 1, counter-seg1
        abs32 own_ents, 0, lib_start-seg0
        abs32 lib_name_p, 0, lib_name-seg0
        abs32 exp_nids_p, 0, exp_nids-seg0
        abs32 exp_ents_p, 0, exp_ents-seg0
        abs32 own_nids_p, 0, own_nids-seg0
        abs32 own_ents_p, 0, own_ents-seg0
        @ THM_MOVW_ABS_NC (47) and THM_MOVT_ABS (48) 4 bytes on (dist2 2 halfwords), to value in segment 1
        .word (48 << 20) | (2 << 28) | (47 << 8) | (1 << 4)
        .word value - seg1
        .word movw_at - seg0
        @ an ABS32 in the data segment (patched segment 1) to lib_add
        .word (1 << 16) | (2 << 8) | (0 << 4)
        .word lib_add - seg0
        .word fnptr - seg1
        .globl __sce_rela_end
__sce_rela_end:

        .data
        .globl seg1
seg1:
value:
        .word 0x1234
counter:
        .word 7
fnptr:
        .word 0
