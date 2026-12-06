@ socket.s - ctr_socket's program: soc:U on the loopback of a console that is offline, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ srv: gives soc:U; then a datagram each way on 127.0.0.1, a stream's connect, accept and bytes, a receive
@ that waits until a second thread sends, a poll that waits to its timeout, a connect refused, and the
@ calls before InitializeSockets and on a descriptor not held. Each request is written as libctru writes
@ it (its static receive buffers too: RecvFrom's second one carries index 0). After each, REPORT says
@ "socket: <what> R0 R1 R2": the SVC's result, the reply's result and its word 2 (the call's own answer,
@ the console's negative error), or the words named. tests.cmake holds the lines to soc:U's answers
@ (src/sys/ctr/service/soc.lisp).
@
@ r9 is the program's own memory, on the stack; r10 the main thread's TLS, its command buffer at +80h.
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .equ    SRV, 0x00               @ the handles and descriptors kept at r9
        .equ    SOC, 0x04
        .equ    UDP_A, 0x08
        .equ    UDP_B, 0x0C
        .equ    TCP_S, 0x14
        .equ    TCP_C, 0x18
        .equ    TCP_E, 0x1C
        .equ    THREAD_H, 0x24
        .equ    TO, 0x40                @ a sockaddr to send to (28 bytes)
        .equ    FROM, 0x60              @ a sockaddr given back (28 bytes)
        .equ    DATA, 0x80              @ bytes received (64)
        .equ    POLLFD, 0x110           @ one pollfd (12 bytes)
        .equ    STACK_TOP, 0x1200       @ the second thread's stack, below r9 + 1200h

        @ word I of the command buffer: a value, or a register
        .macro  word i, value
        ldr     r0, =\value
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        .macro  wordr i, reg
        str     \reg, [r10, #(0x80+4*\i)]
        .endm
        @ the static receive buffer I: its descriptor and r9 + OFF
        .macro  rbuf i, desc, off
        ldr     r0, =\desc
        str     r0, [r10, #(0x180+8*\i)]
        add     r0, r9, #\off
        str     r0, [r10, #(0x184+8*\i)]
        .endm
        @ the request to the session kept at r9 + H; R1 and R2 the reply's words 1 and 2
        .macro  request h
        ldr     r0, [r9, #\h]
        svc     0x32
        ldr     r1, [r10, #0x84]
        ldr     r2, [r10, #0x88]
        .endm

code:   sub     sp, sp, #STACK_TOP
        mov     r9, sp
        mrc     p15, 0, r10, c13, c0, 3

        @ srv:, then soc:U from it
        addr    r1, srvname
        svc     0x2D
        str     r1, [r9, #SRV]
        report  "ConnectToPort srv:"
        word    0, 0x00010002           @ RegisterClient
        word    1, 0x20
        word    2, 0
        request SRV
        report  "RegisterClient"
        word    0, 0x00050100           @ GetServiceHandle("soc:U", 5, 0)
        ldr     r0, socname
        wordr   1, r0
        ldr     r0, socname+4
        wordr   2, r0
        word    3, 5
        word    4, 0
        request SRV
        ldr     r0, [r10, #0x8C]
        str     r0, [r9, #SOC]
        mov     r2, #0
        report  "GetServiceHandle soc:U"

        @ a call before InitializeSockets
        word    0, 0x000200C2
        word    1, 2
        word    2, 2
        word    3, 0
        word    4, 0x20
        word    5, 0
        request SOC
        report  "Socket before InitializeSockets"
        word    0, 0x00010044           @ InitializeSockets(0x1000, its memory block: none here)
        word    1, 0x1000
        word    2, 0x20
        word    3, 0
        word    4, 0
        word    5, 0
        request SOC
        report  "InitializeSockets"

        @ datagrams: A bound at 127.0.0.1 and a port soc:U picks, B sends to it, A answers
        mov     r5, #2
        mov     lr, pc
        b       open
        str     r2, [r9, #UDP_A]
        report  "Socket datagrams A"
        mov     r5, #2
        mov     lr, pc
        b       open
        str     r2, [r9, #UDP_B]
        report  "Socket datagrams B"
        ldr     r0, loopback
        str     r0, [r9, #TO]
        ldr     r0, loopback+4
        str     r0, [r9, #TO+4]
        ldr     r5, [r9, #UDP_A]
        mov     r6, #TO
        mov     lr, pc
        b       bind
        report  "Bind A to 127.0.0.1:0"
        ldr     r5, [r9, #UDP_A]
        mov     lr, pc
        b       getsockname
        ldr     r0, [r9, #TO]
        ldr     r1, [r9, #TO+4]
        mov     r2, #0
        report  "GetSockName A, its sockaddr"
        ldr     r5, [r9, #UDP_B]
        addr    r6, probe
        mov     r7, #5
        mov     r8, #8
        mov     lr, pc
        b       sendto
        report  "SendTo from B to A, 5 bytes"
        ldr     r5, [r9, #UDP_A]
        mov     lr, pc
        b       recvfrom
        report  "RecvFrom on A"
        ldr     r0, [r9, #DATA]
        ldr     r1, [r9, #FROM]
        ldr     r2, [r9, #FROM+4]
        report  "the bytes, the sender's sockaddr"
        ldr     r0, [r9, #FROM]         @ A answers to where it came from
        str     r0, [r9, #TO]
        ldr     r5, [r9, #UDP_A]
        add     r6, r9, #DATA
        mov     r7, #5
        mov     r8, #8
        mov     lr, pc
        b       sendto
        report  "SendTo from A back to B"
        ldr     r5, [r9, #UDP_B]
        mov     lr, pc
        b       recvfrom
        report  "RecvFrom on B"
        ldr     r0, [r9, #DATA]
        mov     r1, #0
        mov     r2, #0
        report  "the bytes back"

        @ a stream: S listens, C connects, S accepts E; C sends, E reads
        mov     r5, #1
        mov     lr, pc
        b       open
        str     r2, [r9, #TCP_S]
        report  "Socket stream S"
        mov     r5, #1
        mov     lr, pc
        b       open
        str     r2, [r9, #TCP_C]
        report  "Socket stream C"
        ldr     r0, loopback
        str     r0, [r9, #TO]
        ldr     r5, [r9, #TCP_S]
        mov     r6, #TO
        mov     lr, pc
        b       bind
        report  "Bind S"
        ldr     r5, [r9, #TCP_S]
        mov     lr, pc
        b       getsockname
        word    0, 0x00030082           @ Listen(S, 1)
        ldr     r0, [r9, #TCP_S]
        wordr   1, r0
        word    2, 1
        word    3, 0x20
        word    4, 0
        request SOC
        report  "Listen S"
        word    0, 0x00060084           @ Connect(C, S's sockaddr)
        ldr     r0, [r9, #TCP_C]
        wordr   1, r0
        word    2, 8
        word    3, 0x20
        word    4, 0
        word    5, (8<<14)|2
        add     r0, r9, #TO
        wordr   6, r0
        request SOC
        report  "Connect C to S"
        word    0, 0x00040082           @ Accept(S, 28)
        ldr     r0, [r9, #TCP_S]
        wordr   1, r0
        word    2, 0x1C
        word    3, 0x20
        word    4, 0
        rbuf    0, (0x1C<<14)|2, FROM
        request SOC
        str     r2, [r9, #TCP_E]
        report  "Accept on S"
        ldr     r5, [r9, #TCP_C]
        addr    r6, probe
        mov     r7, #5
        mov     r8, #0
        mov     lr, pc
        b       sendto
        report  "Send from C, 5 bytes"
        ldr     r5, [r9, #TCP_E]
        mov     lr, pc
        b       recvfrom
        report  "Recv on E"

        @ a receive with nothing to read waits; a second thread sends, and it ends
        ldr     r0, =0x31               @ CreateThread(priority 31h, below this thread's 30h)
        addr    r1, sender
        mov     r2, r9
        add     r3, r9, #STACK_TOP
        ldr     r4, =0xFFFFFFFE
        svc     0x08
        str     r1, [r9, #THREAD_H]
        mov     r2, #0
        report  "CreateThread"
        ldr     r5, [r9, #TCP_E]
        mov     lr, pc
        b       recvfrom
        report  "Recv on E, waiting for the second thread"
        ldr     r0, [r9, #DATA]
        mov     r1, #0
        mov     r2, #0
        report  "the bytes it sent"

        @ a poll with nothing to read waits to its timeout, 5 ms
        ldr     r0, [r9, #TCP_E]
        str     r0, [r9, #POLLFD]
        mov     r0, #1
        str     r0, [r9, #POLLFD+4]
        mov     r0, #0
        str     r0, [r9, #POLLFD+8]
        svc     0x28                    @ GetSystemTick
        mov     r11, r0
        word    0, 0x00140084           @ Poll(1 pollfd, 5 ms)
        word    1, 1
        word    2, 5
        word    3, 0x20
        word    4, 0
        word    5, (12<<14)|(10<<10)|2
        add     r0, r9, #POLLFD
        wordr   6, r0
        rbuf    0, (12<<14)|2, POLLFD
        request SOC
        report  "Poll E for 5 ms"
        svc     0x28
        sub     r0, r0, r11
        ldr     r1, =1340559            @ 5 ms of ticks (268111856 a second)
        cmp     r0, r1
        movhs   r0, #1
        movlo   r0, #0
        ldr     r1, [r9, #POLLFD+8]
        mov     r2, #0
        report  "5 ms passed, the revents"

        @ the connect to a port nothing holds is refused; a descriptor not held is refused
        ldr     r5, [r9, #TCP_S]
        mov     lr, pc
        b       close
        report  "Close S"
        mov     r5, #1
        mov     lr, pc
        b       open
        mov     r6, r2
        report  "Socket stream D"
        word    0, 0x00060084           @ Connect(D, S's sockaddr), S closed
        wordr   1, r6
        word    2, 8
        word    3, 0x20
        word    4, 0
        word    5, (8<<14)|2
        add     r0, r9, #TO
        wordr   6, r0
        request SOC
        report  "Connect D to S, closed"
        mov     r5, #30
        mov     lr, pc
        b       close
        report  "Close 30, not held"
        word    0, 0x00190000           @ ShutdownSockets
        request SOC
        report  "ShutdownSockets"
        svc     0x03

@ Socket(2, r5, 0): R2 the descriptor
open:   push    {lr}
        word    0, 0x000200C2
        word    1, 2
        wordr   2, r5
        word    3, 0
        word    4, 0x20
        word    5, 0
        request SOC
        pop     {pc}

@ Bind(r5, the 8-byte sockaddr at r9 + r6)
bind:   push    {lr}
        word    0, 0x00050084
        wordr   1, r5
        word    2, 8
        word    3, 0x20
        word    4, 0
        word    5, (8<<14)|2
        add     r0, r9, r6
        wordr   6, r0
        request SOC
        pop     {pc}

@ GetSockName(r5, 28): the sockaddr into r9 + TO
getsockname:
        push    {lr}
        word    0, 0x00170082
        wordr   1, r5
        word    2, 0x1C
        word    3, 0x20
        word    4, 0
        rbuf    0, (0x1C<<14)|2, TO
        request SOC
        pop     {pc}

@ SendTo(r5, r7 bytes at r6, flags 0, the r8-byte sockaddr at r9 + TO)
sendto: push    {lr}
        word    0, 0x000A0106
        wordr   1, r5
        wordr   2, r7
        word    3, 0
        wordr   4, r8
        word    5, 0x20
        word    6, 0
        mov     r0, r7, lsl #14
        orr     r0, r0, #0x800          @ static buffer 2
        orr     r0, r0, #2
        wordr   7, r0
        wordr   8, r6
        mov     r0, r8, lsl #14
        orr     r0, r0, #0x400          @ static buffer 1
        orr     r0, r0, #2
        wordr   9, r0
        add     r0, r9, #TO
        wordr   10, r0
        request SOC
        pop     {pc}

@ RecvFrom(r5, 64, flags 0, 28): the bytes into r9 + DATA, the sender into r9 + FROM, its static buffer's
@ descriptor with index 0 as libctru writes it
recvfrom:
        push    {lr}
        word    0, 0x00080102
        wordr   1, r5
        word    2, 64
        word    3, 0
        word    4, 0x1C
        word    5, 0x20
        word    6, 0
        rbuf    0, (64<<14)|2, DATA
        rbuf    1, (0x1C<<14)|2, FROM
        request SOC
        pop     {pc}

@ Close(r5)
close:  push    {lr}
        word    0, 0x000B0042
        wordr   1, r5
        word    2, 0x20
        word    3, 0
        request SOC
        pop     {pc}

@ the second thread (r0 the program's memory): "late" from C, then its end
sender: mov     r9, r0
        mrc     p15, 0, r10, c13, c0, 3
        ldr     r5, [r9, #TCP_C]
        adr     r6, late
        mov     r7, #4
        mov     r8, #0
        mov     lr, pc
        b       sendto
        svc     0x09

        .balign 4
srvname: .asciz "srv:"
        .balign 4
socname: .ascii "soc:U\0\0\0"
loopback: .byte 8, 2, 0, 0, 127, 0, 0, 1
probe:  .ascii  "probe\0\0\0"
late:   .ascii  "late"

        ctr_report_routines socket
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
