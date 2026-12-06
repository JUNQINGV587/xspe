@ frdtest.s - ctr_frd's program: frd:u, the friends module of a console that is offline, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ Login and a game's server login, each event signalled at once with the module logged out; the account's
@ answers (src/sys/ctr/service/frd.lisp, after Azahar's frd.cpp). REPORT says "frd: <what> R0 R1 R2": the
@ SVC's result, the reply's result and its word 2, or the words named.
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .macro  word i, value
        ldr     r0, =\value
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        .macro  wordr i, reg
        str     \reg, [r10, #(0x80+4*\i)]
        .endm
        .macro  request
        mov     r0, r11
        svc     0x32
        ldr     r1, [r10, #0x84]
        ldr     r2, [r10, #0x88]
        .endm
        @ the static receive buffer 0: SIZE bytes at r9 + 0x100
        .macro  rbuf0 size
        ldr     r0, =(\size<<14)|2
        str     r0, [r10, #0x180]
        add     r0, r9, #0x100
        str     r0, [r10, #0x184]
        .endm

code:   sub     sp, sp, #0x400
        mov     r9, sp
        mrc     p15, 0, r10, c13, c0, 3
        ldr     r1, frdname
        ldr     r2, frdname+4
        mov     r3, #5
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "frd:u from srv:, a session"

        mov     r1, #0                  @ an event for Login
        svc     0x17
        mov     r8, r1
        word    0, 0x00030002           @ Login(the event)
        word    1, 0
        wordr   2, r8
        request
        report  "Login"
        mov     r0, r8                  @ the event signalled: a wait of 0 ns passes
        mov     r2, #0
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "the login's event, a wait of 0"
        word    0, 0x00010000           @ HasLoggedIn
        request
        report  "HasLoggedIn"
        word    0, 0x00020000           @ IsOnline
        request
        report  "IsOnline"
        word    0, 0x00050000           @ GetMyFriendKey
        request
        ldr     r0, [r10, #0x8C]
        report  "GetMyFriendKey, word 3"
        word    0, 0x00060000           @ GetMyPreference
        request
        ldr     r0, [r10, #0x8C]
        report  "GetMyPreference, word 3"
        word    0, 0x00070000           @ GetMyProfile
        request
        ldr     r0, [r10, #0x8C]
        report  "GetMyProfile, word 3"
        word    0, 0x00080000           @ GetMyPresence
        rbuf0   0x12C
        request
        ldr     r0, [r10, #0x8C]
        sub     r0, r0, r9
        report  "GetMyPresence, its buffer at r9 + 100h"
        word    0, 0x00090000           @ GetMyScreenName
        request
        ldr     r0, [r10, #0x8C]
        report  "GetMyScreenName, word 3"
        word    0, 0x000C0000           @ GetMyPlayingGame
        request
        ldr     r0, [r10, #0x8C]
        report  "GetMyPlayingGame, word 3"
        word    0, 0x000F0000           @ GetMyComment
        request
        ldr     r0, [r10, #0x8C]
        report  "GetMyComment, word 3"
        word    0, 0x00110080           @ GetFriendKeyList(0, 100)
        word    1, 0
        word    2, 100
        rbuf0   0x640
        request
        ldr     r0, [r10, #0x8C]
        report  "GetFriendKeyList, its buffer's descriptor"

        mov     r1, #0                  @ a game's server login
        svc     0x17
        mov     r8, r1
        word    0, 0x00280244           @ RequestGameAuthentication(server, name, SDK..., the event)
        word    1, 0x00012345
        word    2, 0
        word    3, 0
        word    4, 0
        word    5, 0
        word    6, 0
        word    7, 0
        word    8, 11
        word    9, 4
        word    10, 0x20
        word    11, 0
        word    12, 0
        wordr   13, r8
        request
        report  "RequestGameAuthentication"
        mov     r0, r8
        mov     r2, #0
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "its event, a wait of 0"
        word    0, 0x00290000           @ GetGameAuthenticationData
        rbuf0   0x138
        request
        ldr     r0, [r10, #0x8C]
        sub     r0, r0, r9
        report  "GetGameAuthenticationData, its buffer at r9 + 100h"
        word    0, 0x00320042           @ SetClientSdkVersion(version)
        word    1, 0x70000C8
        word    2, 0x20
        word    3, 0
        request
        report  "SetClientSdkVersion"
        svc     0x03

        .balign 4
frdname: .ascii "frd:u\0\0\0"
        ctr_service_routines
        ctr_report_routines frd
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
