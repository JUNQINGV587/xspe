@ SPDX-License-Identifier: GPL-3.0-or-later
@ sys.s - a fixed-address Vita program that calls the HLE's system functions from a table (vita_sys).
@ Its module_start walks `calls`: each entry is the stub to call (or 1: read the word at r0's value), the four
@ register arguments (r0 0xFFFFFFFF: the result of the call before), four stack arguments and a label; it prints "vita_sys label result" with sceClibPrintf for each,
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
        push {r4-r7, lr}
        ldr r4, =calls
1:      ldr r5, [r4]
        cmp r5, #0
        beq 9f
        cmp r5, #1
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
        adds r4, r4, #40
        b 1b
9:      movs r0, #0
        pop {r4-r7, pc}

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
fname:      .asciz "testfiber"
commid:     .asciz "NPWR00000"
            .byte 0, 0
path_data:  .asciz "savedata0:data.bin"
path_rel:   .asciz "data.bin"
addcont_id: .asciz "ABCDEFGHIJKLMNOP"
msgtext:    .asciz "sys.s asks"
ip_text:    .asciz "10.1.2.3"
path_nodir: .asciz "ux0:data/none"
path_mod:   .asciz "app0:sce_module/mod.suprx"
path_vs0:   .asciz "vs0:sys/external/libpgf.suprx"
sockname:   .asciz "sys.s"
        .align 2
@ SceNetSockaddrIn: 127.0.0.1:5000, 10.0.0.1:5000
sa_local:   .byte 16, 2, 0x13, 0x88, 127, 0, 0, 1
            .space 8
sa_far:     .byte 16, 2, 0x13, 0x88, 10, 0, 0, 1
            .space 8
        .align 2
@ the calls: stub (1: read r0's word), r0-r3, the four stack words, the label
calls:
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
        .align 3
fiber_ctx:  .space 0x1000
