@ SPDX-License-Identifier: GPL-3.0-or-later
@ sys.s - a fixed-address Vita program that calls the HLE's system functions from a table (vita_sys).
@ Its module_start walks `calls`: each entry is the stub to call (or 1: read the word at r0's value), the four
@ register arguments (r0 0xFFFFFFFF: the result of the call before), four stack arguments and a label (or 2: print
@ the string at r0's value, between brackets; or 3: keep the result of the call before at r0's value); it prints "vita_sys label result" with sceClibPrintf for each,
@ then returns 0, the program's exit status. A fiber's entry (fiber_entry) is the other code. Our own code: no game
@ content. The expected lines are tests/sys/vita/sys.txt; tests/sys/vita/sys.pad is the pad script the test runs
@ with. The NIDs are vita-headers' db/360 [VITAHEADERS].
        .syntax unified
        .arch armv7-a

@ imp STUB, NID: an import stub (12 bytes of A32 that the loader fills), its NID and its address in the import's
@ lists
        .macro imp stub, nid
        .arm
\stub:  .word 0, 0, 0
        .pushsection .rodata.nids, "a"
        .word \nid
        .popsection
        .pushsection .rodata.ents, "a"
        .word \stub
        .popsection
        .endm

@ t LABEL, STUB, R0, R1, R2, R3, S0, S1, S2, S3: an entry of `calls`
        .macro t name, stub, a0=0, a1=0, a2=0, a3=0, s0=0, s1=0, s2=0, s3=0
        .pushsection .rodata.labels, "a"
.Llabel\@: .asciz "\name"
        .popsection
        .word \stub, \a0, \a1, \a2, \a3, \s0, \s1, \s2, \s3, .Llabel\@
        .endm

        .text
        .globl seg0
seg0:
        .pushsection .rodata.nids, "a"
        .align 2
nids:
        .popsection
        .pushsection .rodata.ents, "a"
        .align 2
ents:
        .popsection
        .align 2
        imp s_printf, 0xFA26BC62        @ sceClibPrintf
        imp s_mballoc, 0xB9D5EBDE       @ sceKernelAllocMemBlock
        imp s_mbbase, 0xB8EF5818        @ sceKernelGetMemBlockBase
        imp s_mbfind, 0xA33B99D1        @ sceKernelFindMemBlockByAddr
        imp s_mbfree, 0xA91E15EE        @ sceKernelFreeMemBlock
        imp s_finit, 0xF24A298C         @ _sceFiberInitializeImpl
        imp s_frun, 0x7DF23243          @ sceFiberRun
        imp s_fret, 0x3B42921F          @ sceFiberReturnToThread
        imp s_fself, 0x414D8CA5         @ sceFiberGetSelf
        imp s_ffin, 0xE160F844          @ sceFiberFinalize
        imp s_tstate, 0x1B9C5D14        @ sceTouchSetSamplingState
        imp s_tpeek, 0xFF082DF0         @ sceTouchPeek
        imp s_tinfo, 0x10A2CA25         @ sceTouchGetPanelInfo
        imp s_mstate, 0xBDB32767        @ sceMotionGetState
        imp s_mstart, 0x28034AC9        @ sceMotionStartSampling
        imp s_cneg, 0x104ED1A7          @ sceCtrlPeekBufferNegative
        imp s_cports, 0x324F1B66        @ sceCtrlGetControllerPortInfo
        imp s_cext2, 0x860BF292         @ sceCtrlPeekBufferPositiveExt2
        imp s_trinit, 0x34516838        @ sceNpTrophyInit
        imp s_trctx, 0xC49FD33F         @ sceNpTrophyCreateContext
        imp s_trhandle, 0x4EBC6977      @ sceNpTrophyCreateHandle
        imp s_trunlock, 0xB397AA24      @ sceNpTrophyUnlockTrophy
        imp s_trstate, 0xC8D2A4DE       @ sceNpTrophyGetTrophyUnlockState
        imp s_slotnew, 0x7E8FE96A       @ sceAppUtilSaveDataSlotCreate
        imp s_slotget, 0x93F0D89F       @ sceAppUtilSaveDataSlotGetParam
        imp s_datasave, 0x607647BA      @ sceAppUtilSaveDataDataSave
        imp s_safesave, 0x9D8AC677      @ sceAppUtilSaveSafeMemory
        imp s_safeload, 0x3424D772      @ sceAppUtilLoadSafeMemory
        imp s_ioopen, 0x6C60AC61        @ sceIoOpen
        imp s_ioread, 0xFDB32293        @ sceIoRead
        imp s_iowrite, 0x34EFD876       @ sceIoWrite
        imp s_ioclose, 0xC70B8886       @ sceIoClose
        imp s_iofstat, 0x57F8CD25       @ sceIoGetstatByFd
        imp s_ioseek32, 0x49252B9B      @ sceIoLseek32
        imp s_drmopen, 0x2DB7BE3B       @ sceAppUtilDrmOpen
        imp s_smload, 0x79A0160A        @ sceSysmoduleLoadModule
        imp s_smis, 0x53099B7A          @ sceSysmoduleIsLoaded
        imp s_msginit, 0x755FF270       @ sceMsgDialogInit
        imp s_msgstat, 0x4107019E       @ sceMsgDialogGetStatus
        imp s_msgres, 0xBB3BFC89        @ sceMsgDialogGetResult
        imp s_msgterm, 0x81ACF695       @ sceMsgDialogTerm
        imp s_ncinit, 0xA38A4A0D        @ sceNetCheckDialogInit
        imp s_ncres, 0xB05FCE9E         @ sceNetCheckDialogGetResult
        imp s_ncterm, 0x8BE51C15        @ sceNetCheckDialogTerm
        imp s_htonl, 0x4C30B03C         @ sceNetHtonl
        imp s_socket, 0xF084FCE3        @ sceNetSocket
        imp s_bind, 0x1296A94B          @ sceNetBind
        imp s_sendto, 0x52DB31D5        @ sceNetSendto
        imp s_recvfrom, 0xB226138B      @ sceNetRecvfrom
        imp s_recv, 0x023643B7          @ sceNetRecv
        imp s_send, 0xE3DD8CD9          @ sceNetSend
        imp s_listen, 0x7A8DA094        @ sceNetListen
        imp s_connect, 0x11E5B6F6       @ sceNetConnect
        imp s_accept, 0x1ADF9BB1        @ sceNetAccept
        imp s_ctlstate, 0x6D26AC68      @ sceNetCtlInetGetState
        imp s_ctlreg, 0xEAEE6185        @ sceNetCtlInetRegisterCallback
        imp s_ctlcheck, 0xDFFC3ED4      @ sceNetCtlCheckCallback
        imp s_npid, 0x3C94B4B4          @ sceNpManagerGetNpId
        imp s_httptpl, 0x62241DAB       @ sceHttpCreateTemplate
        imp s_pton, 0xD5EEB048          @ sceNetInetPton
        imp s_ntop, 0x98839B74          @ sceNetInetNtop
        imp s_libctime, 0x0039BE45      @ sceKernelLibcTime
        imp s_camopen, 0xA462F801       @ sceCameraOpen
        imp s_rmdir, 0xE9F91EC8         @ sceIoRmdir
        imp s_snpf, 0x8CBA03D5          @ sceClibSnprintf
        imp s_aopen, 0x5BC341E4         @ sceAudioOutOpenPort
        imp s_aout, 0x02DB3F5F          @ sceAudioOutOutput
        imp s_arest, 0x9A5370C4         @ sceAudioOutGetRestSample
        imp s_aiopen, 0x39B50DC1        @ sceAudioInOpenPort
        imp s_aiin, 0x638ADD2D          @ sceAudioInInput
        imp s_ngsdefm, 0x79A121D1       @ sceNgsVoiceDefGetMasterBuss
        imp s_ngsdefs, 0x0D5399CF       @ sceNgsVoiceDefGetSimpleVoice
        imp s_ngsinit, 0xED14CF4A       @ sceNgsSystemInit
        imp s_ngsrack, 0x0A92E4EC       @ sceNgsRackInit
        imp s_ngspatch, 0xD668B49C      @ sceNgsPatchCreateRouting
        imp s_ngsvol, 0xA0F5402D        @ sceNgsVoicePatchSetVolumesMatrix
        imp s_ngsparams, 0xFB8174B1     @ sceNgsVoiceSetParamsBlock
        imp s_ngsplay, 0xFA0A0F34       @ sceNgsVoicePlay
        imp s_ngsupdate, 0x684F080C     @ sceNgsSystemUpdate
        imp s_ngsstate, 0xC9B8C0B4      @ sceNgsVoiceGetStateData
        imp s_ngsinfo, 0x5551410D       @ sceNgsVoiceGetInfo
        imp s_adcreate, 0x4DFD3AAA      @ sceAudiodecCreateDecoder
        imp s_tmnew, 0x2255B2A5         @ sceKernelCreateTimer
        imp s_tmstart, 0x48091E0C       @ sceKernelStartTimer
        imp s_dopen, 0xA9283DD0         @ sceIoDopen
        imp s_dread, 0x9C8B6624         @ sceIoDread
        imp s_ldstart, 0x2DCC4AFA       @ sceKernelLoadStartModule
        imp s_stopunld, 0x2415F8A4      @ sceKernelStopUnloadModule
        .arm
s_modval:   .word 0, 0, 0       @ TestMod's mod_value (mod.s): unknown until mod.suprx is loaded
        .pushsection .rodata.nids, "a"
nids_end:
        .popsection

        .thumb
        .thumb_func
main_start:
        push {r3-r7, lr}            @ six words: the stack stays 8-aligned (AAPCS32)
        ldr r4, =calls
1:      ldr r5, [r4]
        cmp r5, #0
        beq 9f
        cmp r5, #3
        bne 8f
        ldr r0, [r4, #4]
        str r6, [r0]
        b 7f
8:      cmp r5, #2
        bne 6f
        ldr r2, [r4, #4]
        ldr r1, [r4, #36]
        ldr r0, =fmt_str
        blx s_printf
        b 7f
6:      cmp r5, #1
        bne 2f
        ldr r0, [r4, #4]
        ldr r0, [r0]
        b 5f
2:      sub sp, sp, #16
        ldr r0, [r4, #20]
        str r0, [sp]
        ldr r0, [r4, #24]
        str r0, [sp, #4]
        ldr r0, [r4, #28]
        str r0, [sp, #8]
        ldr r0, [r4, #32]
        str r0, [sp, #12]
        ldr r0, [r4, #4]
        adds r1, r0, #1
        bne 4f
        mov r0, r6
4:      ldr r1, [r4, #8]
        ldr r2, [r4, #12]
        ldr r3, [r4, #16]
        blx r5
        add sp, sp, #16
3:      mov r6, r0
5:      mov r2, r0
        ldr r1, [r4, #36]
        ldr r0, =fmt_line
        blx s_printf
7:      adds r4, r4, #40
        b 1b
9:      movs r0, #0
        pop {r3-r7, pc}

@ fiber_entry(argOnInitialize, argOnRunTo): returns their sum to the thread, then, run again, keeps what that run
@ gave in fiber_got and ends
        .thumb_func
fiber_entry:
        push {r4, lr}
        add r0, r0, r1
        ldr r1, =fiber_in
        blx s_fret
        ldr r0, =fiber_in
        ldr r0, [r0]
        ldr r1, =fiber_got
        str r0, [r1]
        pop {r4, pc}

@ netctl_cb(event, argument): keeps event | argument << 8 in cb_got, returns 0
        .thumb_func
netctl_cb:
        lsls r1, r1, #8
        orrs r0, r0, r1
        ldr r1, =cb_got
        str r0, [r1]
        movs r0, #0
        bx lr
        .ltorg

fmt_line:   .asciz "vita_sys %s %x\n"
fmt_str:    .asciz "vita_sys %s [%s]\n"
fname:      .asciz "testfiber"
ttyname:    .asciz "tty0:"
ttytext:    .ascii "vita_sys tty out\n"
commid:     .asciz "NPWR00000"
            .byte 0, 0
path_data:  .asciz "savedata0:data.bin"
path_rel:   .asciz "data.bin"
addcont_id: .asciz "ABCDEFGHIJKLMNOP"
msgtext:    .asciz "sys.s asks"
ip_text:    .asciz "10.1.2.3"
path_nodir: .asciz "ux0:data/none"
path_mod:   .asciz "app0:sce_module/mod.suprx"
path_app0:  .asciz "app0:"
fmt_f0:     .asciz "%.17g"
fmt_f1:     .asciz "%e"
fmt_f2:     .asciz "%010.3f"
fmt_f3:     .asciz "%a"
fmt_f4:     .asciz "%g"
fmt_f5:     .asciz "%.0f %.0f"
fmt_f6:     .asciz "%f %G"
fmt_f7:     .asciz "%#.3g"
fmt_f8:     .asciz "%g"
fmt_f9:     .asciz "%.3a"
fmt_f10:     .asciz "%.30f"
fmt_f11:     .asciz "%g"
fmt_f12:     .asciz "%-8.1e|"
path_vs0:   .asciz "vs0:sys/external/libpgf.suprx"
sockname:   .asciz "sys.s"
        .align 2
@ SceNetSockaddrIn: 127.0.0.1:5000, 10.0.0.1:5000
sa_local:   .byte 16, 2, 0x13, 0x88, 127, 0, 0, 1
            .space 8
sa_far:     .byte 16, 2, 0x13, 0x88, 10, 0, 0, 1
            .space 8
@ P2P: 127.0.0.1:5001, the virtual ports 7 and 8
sa_p2p7:    .byte 16, 2, 0x13, 0x89, 127, 0, 0, 1, 0, 7
            .space 6
sa_p2p8:    .byte 16, 2, 0x13, 0x89, 127, 0, 0, 1, 0, 8
            .space 6
        .align 2
@ the calls: stub (1: read r0's word), r0-r3, the four stack words, the label
calls:
        @ SceSysmem, first: this image's .bss (big_bss) takes it past 0x82000000, so user memory starts on the next
        @ MiB past it, and the first memory block is there, not over the .bss; found by its address and freed, so
        @ that its UID is the next object's again
        t mem.block, s_mballoc, fname, 0x0C20D060, 0x100000
        t mem.base, s_mbbase, -1, mb_base
        t mem.base.at, 1, mb_base
        t mem.find, s_mbfind, 0x82100000
        t mem.free, s_mbfree, -1
        @ SceIofilemgr's ttys: tty0: opens, as the C libraries open it for their standard streams; a write goes to
        @ the host's output (the line "vita_sys tty out"), a read gives 0, its stat is a character device's (mode
        @ 0x31B6, attribute 0x36), a seek fails EINVAL
        t tty.open, s_ioopen, ttyname, 2, 0
        t tty.write, s_iowrite, 3, ttytext, 17
        t tty.read, s_ioread, 3, buf, 16
        t tty.stat, s_iofstat, 3, buf
        t tty.mode, 1, buf
        t tty.attr, 1, buf + 4
        t tty.seek, s_ioseek32, 3, 0, 0
        t tty.close, s_ioclose, 3
        @ SceFiber
        t fiber.init, s_finit, fiber, fname, fiber_entry, 0x10, fiber_ctx, 0x1000
        t fiber.run, s_frun, fiber, 0x20, fiber_out
        t fiber.out, 1, fiber_out
        t fiber.run2, s_frun, fiber, 0x5, fiber_out
        t fiber.got, 1, fiber_got
        t fiber.self, s_fself, fiber_out
        t fiber.finalize, s_ffin, fiber
        t fiber.run3, s_frun, fiber, 0, fiber_out
        @ SceTouch (sys.pad touches the front panel at .5 .25), SceMotion, SceCtrl
        t touch.state, s_tstate, 0, 1
        t touch.peek, s_tpeek, 0, buf, 1
        t touch.reports, 1, buf + 12
        t touch.report, 1, buf + 16
        t touch.y, 1, buf + 20
        t touch.rear, s_tpeek, 1, buf, 1
        t touch.rear.reports, 1, buf + 12
        t touch.info, s_tinfo, 1, buf
        t touch.info.max, 1, buf + 4
        t touch.port2, s_tpeek, 2, buf, 1
        t motion.state, s_mstate, buf
        t motion.accel.z, 1, buf + 12
        t motion.start, s_mstart
        t motion.start2, s_mstart
        t ctrl.negative, s_cneg, 0, buf, 1
        t ctrl.negative.buttons, 1, buf + 8
        t ctrl.ports, s_cports, buf
        t ctrl.port0, 1, buf
        t ctrl.ext2.port2, s_cext2, 2, buf, 1
        @ SceNpTrophy (the pack is tropconf.sfm's: 0 platinum, 1 gold, 2 bronze)
        t trophy.init, s_trinit
        t trophy.init2, s_trinit
        t trophy.context, s_trctx, word0, commid
        t trophy.context.id, 1, word0
        t trophy.handle, s_trhandle, word1
        t trophy.unlock1, s_trunlock, 1, 1, 1, word2
        t trophy.platinum1, 1, word2
        t trophy.unlock1.again, s_trunlock, 1, 1, 1, word2
        t trophy.unlock0, s_trunlock, 1, 1, 0, word2
        t trophy.unlock2, s_trunlock, 1, 1, 2, word2
        t trophy.platinum2, 1, word2
        t trophy.state, s_trstate, 1, 1, buf, word0
        t trophy.flags, 1, buf
        t trophy.count, 1, word0
        @ SceAppUtil: a slot, a file, the safe memory, add-on content; SceSysmodule
        t save.slot.get, s_slotget, 3, slotp
        t save.slot.create, s_slotnew, 3, slotp
        t save.slot.create2, s_slotnew, 3, slotp
        t save.slot.get2, s_slotget, 3, buf
        t save.slot.title, 1, buf + 4
        t save.data, s_datasave, slotfile, savefile, 1, 0, word0
        t save.open, s_ioopen, path_data, 1, 0
        t save.read, s_ioread, -1, buf, 16
        t save.bytes, 1, buf
        t safe.save, s_safesave, word3, 4, 8, 0
        t safe.load, s_safeload, buf, 16, 0, 0
        t safe.word, 1, buf + 8
        t drm.open, s_drmopen, addcont_id
        t sysmodule.is, s_smis, 0x22
        t sysmodule.load, s_smload, 0x22
        t sysmodule.is2, s_smis, 0x22
        @ SceCommonDialog
        t netcheck.init, s_ncinit, buf
        t msg.busy, s_msginit, msgparam
        t netcheck.result, s_ncres, buf
        t netcheck.result.word, 1, buf
        t netcheck.term, s_ncterm
        t msg.init, s_msginit, msgparam
        t msg.status, s_msgstat
        t msg.result, s_msgres, buf
        t msg.button, 1, buf + 8
        t msg.term, s_msgterm
        t msg.term2, s_msgterm
        @ the network: byte order, addresses, the console's own datagrams, SceNetCtl's callback, NP, HTTP
        t net.htonl, s_htonl, 0x7F000001
        t net.pton, s_pton, 2, ip_text, word0
        t net.pton.addr, 1, word0
        t net.ntop, s_ntop, 2, word0, buf, 16
        t net.ntop.text, 1, buf
        t net.socket1, s_socket, sockname, 2, 2, 0
        t net.socket2, s_socket, sockname, 2, 2, 0
        t net.bind, s_bind, 1, sa_local, 16
        t net.sendto, s_sendto, 2, word3, 4, 0, sa_local, 16
        t net.recvfrom, s_recvfrom, 1, buf, 16, 0, sa_from, word1
        t net.recvfrom.bytes, 1, buf
        t net.recvfrom.port, 1, sa_from
        t net.recv.empty, s_recv, 1, buf, 16, 0x80
        t net.sendto.far, s_sendto, 2, word3, 4, 0, sa_far, 16
        @ a stream on the loopback: listen at 5000, connect, accept, send, receive
        t net.stream.s, s_socket, sockname, 2, 1, 0
        t net.stream.c, s_socket, sockname, 2, 1, 0
        t net.stream.bind, s_bind, 3, sa_local, 16
        t net.listen, s_listen, 3, 4
        t net.connect, s_connect, 4, sa_local, 16
        t net.accept, s_accept, 3, sa_from, word1
        t net.accept.from, 1, sa_from
        t net.send, s_send, 4, word3, 4, 0
        t net.recv.stream, s_recv, 5, buf, 16, 0
        t net.recv.stream.bytes, 1, buf
        @ P2P datagrams: two sockets at one port, told apart by their virtual ports; the sender's comes along
        t net.p2p7, s_socket, sockname, 2, 6, 0
        t net.p2p8, s_socket, sockname, 2, 6, 0
        t net.p2p7.bind, s_bind, 6, sa_p2p7, 16
        t net.p2p8.bind, s_bind, 7, sa_p2p8, 16
        t net.p2p.sendto, s_sendto, 7, word3, 4, 0, sa_p2p7, 16
        t net.p2p8.empty, s_recv, 7, buf, 16, 0x80
        t net.p2p.recvfrom, s_recvfrom, 6, buf, 16, 0, sa_from, word1
        t net.p2p.from.port, 1, sa_from
        t net.p2p.from.vport, 1, sa_from+8
        t netctl.state, s_ctlstate, word0
        t netctl.state.word, 1, word0
        t netctl.register, s_ctlreg, netctl_cb, 0x55, word0
        t netctl.check, s_ctlcheck
        t netctl.told, 1, cb_got
        t netctl.check2, s_ctlcheck
        t np.id, s_npid, buf
        t np.id.platform, 1, buf + 0x18
        t http.template, s_httptpl, 0, 2, 1
        @ libc's time (the RTC's 2013-01-01), the camera, a directory that is not there
        t libc.time, s_libctime, word0
        t camera.open, s_camopen, 0
        t io.rmdir, s_rmdir, path_nodir
        @ a module of the game's, loaded and started (its status args + 0x40), its export bound, stopped
        t mod.before, s_modval
        t mod.loadstart, s_ldstart, path_mod, 8, 0, 0, 0, word1
        t mod.status, 1, word1
        t mod.stopunload, s_stopunld, -1, 0, 0, 0, 0, word1
        t mod.value, s_modval
        t mod.sysmodule, s_ldstart, path_vs0, 0, 0, 0, 0, word1
        @ SceAudio: a port of 256 stereo samples; the second buffer waits for the first to play; SceAudioIn
        t audio.open, s_aopen, 0, 256, 48000, 1
        t audio.open.bad, s_aopen, 0, 100, 48000, 1
        t audio.out1, s_aout, 1, buf
        t audio.rest1, s_arest, 1
        t audio.out2, s_aout, 1, buf
        t audio.rest2, s_arest, 1
        t audioin.open, s_aiopen, 0, 256, 16000
        t audioin.input, s_aiin, -1, buf
        @ SceNgs: a simple voice (64 mono samples of 0x1000) patched to a master buss, one granule of 64 frames:
        @ the master's output lags the player's resampler by a frame; at the second granule the voice runs out
        t ngs.defm, s_ngsdefm
        t ngs.keepm, 3, ngs_desc_m
        t ngs.defs, s_ngsdefs
        t ngs.keeps, 3, ngs_desc_s
        t ngs.init, s_ngsinit, ngs_sys, 0x1000, ngs_sysparams, word0
        t ngs.rack.m, s_ngsrack, 0, ngs_buf_m, ngs_desc_m, word1
        t ngs.rack.s, s_ngsrack, 0, ngs_buf_s, ngs_desc_s, word1
        t ngs.patch, s_ngspatch, ngs_patchinfo, word1
        t ngs.patch.handle, 1, word1
        t ngs.volumes, s_ngsvol, ngs_rack_s + 0x40 + 0x300, ngs_matrix
        t ngs.params, s_ngsparams, ngs_rack_s + 0x40, ngs_block, ngs_block_end - ngs_block, word2
        t ngs.play.s, s_ngsplay, ngs_rack_s + 0x40
        t ngs.play.m, s_ngsplay, ngs_rack_m + 0x40
        t ngs.update, s_ngsupdate, ngs_sys
        t ngs.state, s_ngsstate, ngs_rack_m + 0x40, 1, buf, 256
        t ngs.out0, 1, buf
        t ngs.out1, 1, buf + 4
        t ngs.info, s_ngsinfo, ngs_rack_s + 0x40, buf
        t ngs.info.state, 1, buf
        t ngs.update2, s_ngsupdate, ngs_sys
        t ngs.info2, s_ngsinfo, ngs_rack_s + 0x40, buf
        t ngs.info2.state, 1, buf
        @ SceAudiodec: an MP3 decoder (made by the media layer; without FFmpeg, API_FAIL)
        t audiodec.mp3, s_adcreate, ad_ctrl, 0x1004
        @ a timer: made, started
        t timer.new, s_tmnew, sockname
        t timer.start, s_tmstart, -1
        @ app0:'s listing: eboot.bin, sce_module, sce_sys, then the end
        t dir.open, s_dopen, path_app0
        t dir.read1, s_dread, -1, buf
        t dir.name1, 2, buf + 0x58
        t dir.mode1, 1, buf
        t dir.read2, s_dread, 4, buf
        t dir.name2, 2, buf + 0x58
        t dir.read3, s_dread, 4, buf
        t dir.name3, 2, buf + 0x58
        t dir.read4, s_dread, 4, buf
        @ the printf family's doubles (the expected text is the C library's of the host)
        t printf.0, s_snpf, buf, 64, fmt_f0, 0, 0x9999999a, 0x3fb99999
        t printf.0.text, 2, buf
        t printf.1, s_snpf, buf, 64, fmt_f1, 0, 0x9fbe76c9, 0x40fe240c
        t printf.1.text, 2, buf
        t printf.2, s_snpf, buf, 64, fmt_f2, 0, 0, 0xc0040000
        t printf.2.text, 2, buf
        t printf.3, s_snpf, buf, 64, fmt_f3, 0, 0, 0x3ff00000
        t printf.3.text, 2, buf
        t printf.4, s_snpf, buf, 64, fmt_f4, 0, 0x88e368f1, 0x3ee4f8b5
        t printf.4.text, 2, buf
        t printf.5, s_snpf, buf, 64, fmt_f5, 0, 0, 0x40040000, 0, 0x400c0000
        t printf.5.text, 2, buf
        t printf.6, s_snpf, buf, 64, fmt_f6, 0, 0, 0x7ff00000, 0, 0x7ff80000
        t printf.6.text, 2, buf
        t printf.7, s_snpf, buf, 64, fmt_f7, 0, 0, 0x3ff00000
        t printf.7.text, 2, buf
        t printf.8, s_snpf, buf, 64, fmt_f8, 0, 0x54000000, 0x419d6f34
        t printf.8.text, 2, buf
        t printf.9, s_snpf, buf, 64, fmt_f9, 0, 0x55555555, 0x3fd55555
        t printf.9.text, 2, buf
        t printf.10, s_snpf, buf, 64, fmt_f10, 0, 0x0c924223, 0x3bc79ca1
        t printf.10.text, 2, buf
        t printf.11, s_snpf, buf, 64, fmt_f11, 0, 0xeb1c432d, 0x3f1a36e2
        t printf.11.text, 2, buf
        t printf.12, s_snpf, buf, 64, fmt_f12, 0, 0x1eb851ec, 0x4023eb85
        t printf.12.text, 2, buf
        .word 0

name_test:  .asciz "SceTest"
name_mod:   .asciz "TestMod"
        .align 2
nids_mod:   .word 0xCCCC0001
ents_mod:   .word s_modval
@ the import table: one 0x34-byte entry for every function
imp_top:
        .short 0x34, 1, 0, (nids_end - nids) / 4, 0, 0
        .word 0, 0x22222222, name_test, 0, nids, ents, 0, 0, 0, 0
        .short 0x34, 1, 0, 1, 0, 0
        .word 0, 0x33333333, name_mod, 0, nids_mod, ents_mod, 0, 0, 0, 0
imp_end:
own_nids:   .word 0x935CD196
own_ents:   .word main_start
exp_top:
        .short 0x20, 1, 0x8000, 1
        .word 0, 0, 0, 0, own_nids, own_ents
exp_end:
        .align 2
        .globl __sce_modinfo
__sce_modinfo:
        .short 0, 0x101
        .ascii "TestSys"
        .space 20
        .byte 0
        .word 0, exp_top - seg0, exp_end - seg0, imp_top - seg0, imp_end - seg0
        .word 0x87654322, 0, 0, 0
        .word 0xFFFFFFFF, 0xFFFFFFFF, 0, 0, 0, 0

        .data
        .globl seg1
seg1:
        .align 3
fiber:      .space 128
fiber_out:  .word 0
fiber_in:   .word 0
fiber_got:  .word 0
word0:      .word 0
word1:      .word 0
word2:      .word 0
word3:      .word 0x12345678
cb_got:     .word 0
@ SceNgs: the system's parameters (racks, voices, 64 frames, 48 kHz), the racks' descriptions (the definition, kept
@ here by the harness; 1 voice; 2 channels), their memory (SceNgsBufferInfo), a patch (the simple voice's output 0, the
@ first free index, to the master's input 0), its matrix (1.0 to both channels), the player's parameters as a block
ngs_sysparams: .word 4, 8, 64, 48000
ngs_desc_m: .word 0, 1, 2, 0, 0, 0, 0, 0
ngs_desc_s: .word 0, 1, 1, 0, 0, 0, 0, 0
ngs_buf_m:  .word ngs_rack_m, 0x1000
ngs_buf_s:  .word ngs_rack_s, 0x1000
ngs_patchinfo: .word ngs_rack_s + 0x40, 0, 0xFFFFFFFF, ngs_rack_m + 0x40, 0
ngs_matrix: .word 0x3F800000, 0x3F800000, 0, 0
ngs_block:  .word 0, 0xFFFFFFFF                     @ SceNgsModuleParamHeader: module 0, every channel
            .word 0x01015CE6, 0x54                  @ SceNgsPlayerParams' descriptor
            .word ngs_pcm, 128                      @ buffer 0: 64 samples, no loop, no next
            .short 0, 0xFFFF
            .space 36
            .word 0x473B8000, 0x3F800000            @ 48000.0 Hz, pitch 1.0
            .space 8
            .word 0                                 @ the start byte
            .byte 1, 0, 0, 0                        @ mono, PCM
            .byte 0, 0, 0, 0                        @ the start buffer 0
ngs_block_end:
ad_ctrl:    .word 0x28, 0, 0, 0, 0, 0, 0, 0, 0, ad_info
ad_info:    .word 12, 2, 0
sa_from:    .space 16
@ a save data slot's parameters (0x34C bytes: the status, then the title)
slotp:      .word 0
            .ascii "Slot three"
            .space 0x34C - 14
@ SceAppUtilSaveDataFileSlot (slot 3, its parameters: none given) and one SceAppUtilSaveDataFile (truncate)
slotfile:   .word 3, 0, 0, 0
savefile:   .word path_rel, word3, 4, 0, 0, 0, 1, 0
            .space 0x40 - 32
@ SceMsgDialogParam: the mode (1, a user message) at 0x50, its SceMsgDialogUserMessageParam at 0x54 (button OK)
msgparam:   .space 0x50
            .word 1, msguser
            .space 0x88 - 0x58
msguser:    .word 0, msgtext, 0
            .space 28
        .align 3
buf:        .space 0x400
ngs_sys:    .space 0x1000
ngs_rack_m: .space 0x1000
ngs_rack_s: .space 0x1000
ngs_pcm:    .rept 64
            .short 0x1000
            .endr
        .align 3
fiber_ctx:  .space 0x1000
mb_base:    .word 0

        .bss
        .align 12
@ 16 MiB of .bss: the image runs past 0x82000000, where user memory starts when the image ends below it
big_bss:    .space 0x1000000
