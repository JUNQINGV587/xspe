@ udstest.s - ctr_uds's program: nwm::UDS with no other console near, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ A command before Initialize, Initialize with a block of the wrong size and the right one, a scan that waits
@ 300 ms and finds nothing, hosting refused and done, the connection status and the event it signals, node 1,
@ the channel, binds, an empty PullPacket, SendTo, the application data, the refusals of a host that
@ disconnects, Unbind, DestroyNetwork, a connection that times out after 5 s, EjectClient, DecryptBeaconData,
@ the scan channels and Shutdown (src/sys/ctr/service/uds.lisp, after Azahar's nwm_uds.cpp). Then a second
@ thread's connection whose wait a Shutdown cuts: refused when it comes again, and its next connection waits its
@ own 5 s. REPORT says "uds: <what> R0 R1 R2".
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
        ldr     r0, [r10, #0x84]
        ldr     r1, [r10, #0x88]
        ldr     r2, [r10, #0x8C]
        .endm
        @ r0 the result alone
        .macro  only cmd
        word    0, \cmd
        request
        mov     r1, #0
        mov     r2, #0
        .endm
        @ InitializeWithVersion(\size, the node, 400h; the block in r8)
        .macro  initialize size
        word    0, 0x001B0302
        word    1, \size
        word    2, 0x55667788           @ the node: its friend code seed, its user name "X"
        word    3, 0x11223344
        word    4, 0x58
        mov     r0, #0                  @ the rest of the node zeros
        ldr     r1, =0x80+4*5
        add     r1, r10, r1
        str     r0, [r1]
        str     r0, [r1, #4]
        str     r0, [r1, #8]
        str     r0, [r1, #12]
        str     r0, [r1, #16]
        str     r0, [r1, #20]
        str     r0, [r1, #24]
        word    12, 0x400
        word    13, 0
        wordr   14, r8
        request
        .endm
        @ BeginHostingNetwork(8; the NetworkInfo at r9 + 1000h, the passphrase at r9 + 1200h)
        .macro  host
        word    0, 0x001D0044
        word    1, 8
        word    2, (0x108<<14)|(1<<10)|2
        add     r0, r9, #0x1000
        wordr   3, r0
        word    4, (8<<14)|2
        add     r0, r9, #0x1200
        wordr   5, r0
        request
        .endm
        @ Bind(\id, \size, channel \channel, node FFFFh)
        .macro  bind id, size, channel
        word    0, 0x00120100
        word    1, \id
        word    2, \size
        word    3, \channel
        word    4, 0xFFFF
        request
        .endm
        @ SendTo(node \node, channel 1, \size bytes at r9 + 1300h)
        .macro  sendto node, size
        word    0, 0x00170182
        word    1, 0
        word    2, \node
        word    3, 1
        word    4, 0
        word    5, \size
        word    6, 0
        word    7, (4<<14)|(5<<10)|2
        add     r0, r9, #0x1300
        wordr   8, r0
        request
        .endm
        @ ConnectToNetwork(1, 8; the NetworkInfo at r9 + 1000h, the passphrase at r9 + 1200h)
        .macro  connect
        word    0, 0x001E0084
        word    1, 1
        word    2, 8
        word    3, (0x108<<14)|(1<<10)|2
        add     r0, r9, #0x1000
        wordr   4, r0
        word    5, (8<<14)|2
        add     r0, r9, #0x1200
        wordr   6, r0
        mov     r0, r11
        svc     0x32
        .endm
        @ REG the tick now (its low word)
        .macro  tick reg
        svc     0x28
        mov     \reg, r0
        .endm

code:   sub     sp, sp, #0x4000
        add     r9, sp, #0xFF0          @ 3000h bytes, page-aligned, in the stack's own pages
        bic     r9, r9, #0xFF0
        bic     r9, r9, #0xF
        mrc     p15, 0, r10, c13, c0, 3
        mov     r0, #0                  @ the NetworkInfo and the rest zeros
        mov     r1, #0
2:      str     r0, [r9, r1]
        add     r1, r1, #4
        cmp     r1, #0x3000
        bne     2b
        addr    r3, udsname
        ldr     r1, [r3]
        ldr     r2, [r3, #4]
        mov     r3, #8
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "nwm::UDS from srv:, a session"

        only    0x000B0000
        report  "GetConnectionStatus before Initialize"
        mov     r0, #3                  @ CreateMemoryBlock(others rw, r9, 1000h, own rw)
        mov     r1, r9
        mov     r2, #0x1000
        mov     r3, #3
        svc     0x1E
        mov     r8, r1
        initialize 0x2000
        mov     r1, #0
        mov     r2, #0
        report  "Initialize, a block of 1000h said to be 2000h"
        initialize 0x1000
        ldr     r7, [r10, #0x8C]        @ the connection status event
        cmp     r2, #0
        movne   r2, #1
        report  "Initialize: the result, the copy descriptor, an event"
        only    0x000B0000
        ldr     r1, [r10, #0x88]
        ldr     r2, [r10, #0xB4]
        report  "GetConnectionStatus: the status, word 13"
        b       4f                      @ a literal pool within reach
        .ltorg
4:

        tick    r5                      @ RecvBeaconBroadcastData(100h, a scan of every sender; an event, the buffer)
        word    0, 0x000F0404
        word    1, 0x100
        mov     r0, #0
        mov     r1, #2
3:      add     r2, r10, r1, lsl #2
        str     r0, [r2, #0x80]
        add     r1, r1, #1
        cmp     r1, #17
        bne     3b
        mvn     r0, #0
        wordr   4, r0
        mov     r0, r0, lsr #16
        wordr   5, r0
        word    17, 0
        wordr   18, r7
        word    19, (0x100<<4)|0xC
        add     r0, r9, #0x2000
        wordr   20, r0
        mov     r0, r11
        svc     0x32
        tick    r6
        ldr     r0, [r10, #0x84]
        add     r3, r9, #0x2000
        ldr     r1, [r3, #4]
        ldr     r2, [r3, #8]
        report  "RecvBeaconBroadcastData: the result, the total size, the entries"
        sub     r0, r6, r5
        ldr     r1, =80433556           @ 300 ms of ticks
        cmp     r0, r1
        movhs   r0, #1
        movlo   r0, #0
        mov     r1, #0
        mov     r2, #0
        report  "the scan took 300 ms or more"
        b       4f                      @ a literal pool within reach
        .ltorg
4:

        mov     r0, #1                  @ a network of one node: refused
        add     r1, r9, #0x1000
        strb    r0, [r1, #29]
        host
        mov     r1, #0
        mov     r2, #0
        report  "BeginHostingNetwork of one node"
        mov     r0, #4                  @ of four
        add     r1, r9, #0x1000
        strb    r0, [r1, #29]
        host
        mov     r1, #0
        mov     r2, #0
        report  "BeginHostingNetwork of four"
        mov     r0, r7                  @ the status event, signalled
        mov     r2, #0
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "the connection status event, a wait of 0"
        only    0x000B0000
        ldr     r1, [r10, #0x88]
        ldr     r2, [r10, #0x90]
        report  "GetConnectionStatus: the status, the node and the nodes changed"
        only    0x000B0000
        ldr     r1, [r10, #0x90]
        ldr     r2, [r10, #0xB4]
        report  "GetConnectionStatus again: the node and the nodes changed, word 13"
        word    0, 0x000D0040           @ GetNodeInformation(1), (2)
        word    1, 1
        request
        report  "GetNodeInformation 1: the seed"
        word    0, 0x000D0040
        word    1, 2
        request
        mov     r1, #0
        mov     r2, #0
        report  "GetNodeInformation 2"
        only    0x001A0000
        ldr     r1, [r10, #0x88]
        report  "GetChannel"
        b       4f                      @ a literal pool within reach
        .ltorg
4:

        bind    1, 0x5F4, 1
        ldr     r6, [r10, #0x8C]        @ the bind's event
        cmp     r2, #0
        movne   r2, #1
        report  "Bind 1 on channel 1: the result, the copy descriptor, an event"
        bind    2, 0x5F4, 1
        mov     r1, #0
        mov     r2, #0
        report  "Bind 2 on channel 1 too"
        bind    3, 0x100, 2
        mov     r1, #0
        mov     r2, #0
        report  "Bind 3 with 100h bytes"
        ldr     r0, =(0x40<<14)|2       @ PullPacket(1, 10h words, 40h bytes) into a static buffer of 40h
        str     r0, [r10, #0x180]
        add     r0, r9, #0x1400
        str     r0, [r10, #0x184]
        word    0, 0x001400C0
        word    1, 1
        word    2, 0x10
        word    3, 0x40
        request
        ldr     r2, [r10, #0x90]
        report  "PullPacket: the result, the size, the buffer's descriptor"
        word    0, 0x001400C0
        word    1, 9
        word    2, 0x10
        word    3, 0x40
        request
        mov     r1, #0
        mov     r2, #0
        report  "PullPacket of a bind not made"
        sendto  0xFFFF, 4
        mov     r1, #0
        mov     r2, #0
        report  "SendTo everyone"
        sendto  2, 4
        mov     r1, #0
        mov     r2, #0
        report  "SendTo node 2"
        sendto  0xFFFF, 0x5C7
        mov     r1, #0
        mov     r2, #0
        report  "SendTo of 5C7h bytes"
        b       4f                      @ a literal pool within reach
        .ltorg
4:

        ldr     r0, =0x44434241         @ SetApplicationData(4; "ABCD"), GetApplicationData(10h), (2)
        add     r1, r9, #0x1300
        str     r0, [r1]
        word    0, 0x00100042
        word    1, 4
        word    2, (4<<14)|(4<<10)|2
        add     r0, r9, #0x1300
        wordr   3, r0
        request
        mov     r1, #0
        mov     r2, #0
        report  "SetApplicationData"
        ldr     r0, =(0x10<<14)|2
        str     r0, [r10, #0x180]
        add     r0, r9, #0x1500
        str     r0, [r10, #0x184]
        word    0, 0x00110040
        word    1, 0x10
        request
        add     r2, r9, #0x1500
        ldr     r2, [r2]
        report  "GetApplicationData: the result, the size, the data"
        word    0, 0x00110040
        word    1, 2
        request
        mov     r2, #0
        report  "GetApplicationData with room for 2"

        only    0x000A0000
        report  "DisconnectNetwork of the host"
        word    0, 0x00130040           @ Unbind(1): its event signalled
        word    1, 1
        request
        report  "Unbind 1: the result, the id"
        mov     r0, r6
        mov     r2, #0
        mov     r3, #0
        svc     0x24
        mov     r1, #0
        mov     r2, #0
        report  "the bind's event, a wait of 0"
        word    0, 0x00130040
        word    1, 0
        request
        mov     r1, #0
        mov     r2, #0
        report  "Unbind 0"
        only    0x00080000
        report  "DestroyNetwork"
        only    0x00080000
        report  "DestroyNetwork again"
        only    0x000B0000
        ldr     r1, [r10, #0x88]
        ldr     r2, [r10, #0xB4]
        report  "GetConnectionStatus: the status, word 13"
        b       4f                      @ a literal pool within reach
        .ltorg
4:

        tick    r5
        connect
        tick    r6
        ldr     r0, [r10, #0x84]
        sub     r1, r6, r5
        ldr     r2, =1340559280         @ 5 s of ticks
        cmp     r1, r2
        movhs   r1, #1
        movlo   r1, #0
        mov     r2, #0
        report  "ConnectToNetwork: the result, 5 s or more"
        only    0x000B0000
        ldr     r1, [r10, #0x88]
        report  "GetConnectionStatus: the status"
        word    0, 0x00050040           @ EjectClient(2), (1)
        word    1, 2
        request
        mov     r1, #0
        mov     r2, #0
        report  "EjectClient 2, not hosting"
        word    0, 0x00050040
        word    1, 1
        request
        mov     r1, #0
        mov     r2, #0
        report  "EjectClient 1"
        only    0x001F0000
        report  "DecryptBeaconData"
        only    0x00230000
        ldr     r1, [r10, #0x88]
        report  "command 23h, the scan channels"
        only    0x00030000
        report  "Shutdown"
        only    0x001A0000
        report  "GetChannel after Shutdown"

        @ a second thread connects; this one shuts the service down 100 ms into its wait and initializes it again
        @ 5.5 s in; the second thread's connection comes again at 5 s, refused, and its next one, 1 s later, waits
        @ its own 5 s
        initialize 0x1000
        mov     r1, #0
        mov     r2, #0
        report  "Initialize again"
        add     r6, r9, #0x1600         @ the second thread's words: its results, the session
        str     r11, [r6, #12]
        ldr     r0, =0x31               @ CreateThread(priority 31h, below this thread's 30h)
        addr    r1, second
        mov     r2, r9
        add     r3, r9, #0x3000
        ldr     r4, =0xFFFFFFFE
        svc     0x08
        mov     r7, r1
        ldr     r0, =100000000          @ 100 ms
        mov     r1, #0
        svc     0x0A
        only    0x00030000
        report  "Shutdown during the second thread's connection"
        ldr     r0, =1205032704         @ 5.5 s
        mov     r1, #1
        svc     0x0A
        initialize 0x1000
        mov     r1, #0
        mov     r2, #0
        report  "Initialize after its connection came again"
        mov     r0, r7                  @ the second thread's end
        mvn     r2, #0
        mvn     r3, #0
        svc     0x24
        add     r3, r9, #0x1600
        ldr     r0, [r3]
        ldr     r1, [r3, #4]
        ldr     r2, [r3, #8]
        report  "the second thread: its connection cut, its next one, 5 s or more"
        only    0x00030000
        report  "Shutdown"
        svc     0x03

@ the second thread: r0 the 3000h bytes
second: mrc     p15, 0, r10, c13, c0, 3
        mov     r9, r0
        add     r7, r9, #0x1600
        ldr     r11, [r7, #12]
        connect
        ldr     r0, [r10, #0x84]
        str     r0, [r7]
        ldr     r0, =1000000000         @ 1 s
        mov     r1, #0
        svc     0x0A
        tick    r5
        connect
        tick    r6
        ldr     r0, [r10, #0x84]
        str     r0, [r7, #4]
        sub     r1, r6, r5
        ldr     r2, =1340559280         @ 5 s of ticks
        cmp     r1, r2
        movhs   r1, #1
        movlo   r1, #0
        str     r1, [r7, #8]
        svc     0x09

        .balign 4
udsname: .ascii "nwm::UDS"

        ctr_service_routines
        ctr_report_routines uds
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:
