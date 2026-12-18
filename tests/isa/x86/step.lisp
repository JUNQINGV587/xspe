;;;; step.lisp - the x86 guest role's step (src/isa/x86/guest.lisp), after sem.lisp's checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Only where x86 is a guest (XSPE_GUESTS has x86: the PS4, the PS5), which
;;;; is when guest.lisp and its X86-STEP are loaded. Loaded after sem.lisp,
;;;; whose CPU, FRESH, GPR and CHECK it uses.

(in-package :isa.x86)

;;; AH..BH through the step (guest.lisp's X86-HI-IN/-OUT): an instruction whose destination is the
;;; byte register's own base register keeps what it wrote (MOVZX EAX, AH: 0F B6 C4)
(defun step-bytes (at &rest bytes)
  (let ((a at)) (dolist (b bytes) (mem-write 8 a b :le) (setq a (+ a 1))))
  (setf (x86-rip *cpu*) at)
  (x86-step *cpu*))
(fresh #x0102)
(check "movzx eax, ah steps" (step-bytes #x1000 #x0F #xB6 #xC4) +x86-ok+)
(check "movzx eax, ah" (gpr 0) 1)
(fresh #x0102 #x0304)
(check "xchg al, ch steps" (step-bytes #x1010 #x86 #xE8) +x86-ok+)
(check "xchg al, ch" (list (gpr 0) (gpr 1)) (list #x0103 #x0204))

;;; XCHG EAX, EDX in its one-byte form, 90+rd (92): the register is the opcode's (sdmgen read it as fixed at EAX from
;;; the Op/En row of the other operand order, so 92 ran as XCHG EAX, EAX)
(fresh 1 0 2)
(check "xchg eax, edx (92) steps" (step-bytes #x1018 #x92) +x86-ok+)
(check "xchg eax, edx (92)" (list (gpr 0) (gpr 2)) (list 2 1))

;;; REX.W over 66 (Vol. 2A, 2.2.1.2): the linker's TLS sequence, 66 66 66 64 48 8B 04 25 00 00 00 00, loads
;;; all of RAX from FS:[0]; 66 alone keeps a 16-bit load; 66 REX.W 0F 6F is MOVDQA, its 66 mandatory and W
;;; ignored
(fresh 0)
(setf (x86-fsbase *cpu*) #x5000)
(mem-write 64 #x5000 #x123456789ABCDEF0 :le)
(check "mov rax, fs:[0] behind 66 66 66 steps" (step-bytes #x1100 #x66 #x66 #x66 #x64 #x48 #x8B #x04 #x25 0 0 0 0)
       +x86-ok+)
(check "mov rax, fs:[0] behind 66 66 66: all of RAX" (list (gpr 0) (x86-rip *cpu*)) (list #x123456789ABCDEF0 #x110C))
(fresh #xFFFFFFFFFFFFFFFF)
(setf (x86-fsbase *cpu*) #x5000)
(check "mov ax, fs:[0] steps" (step-bytes #x1200 #x66 #x64 #x8B #x04 #x25 0 0 0 0) +x86-ok+)
(check "mov ax, fs:[0]: 16 bits" (gpr 0) #xFFFFFFFFFFFFDEF0)
(fresh 0)
(mem-write 64 #x6000 #x1111111111111111 :le)
(mem-write 64 #x6008 #x2222222222222222 :le)
(setf (aref (x86-gprs *cpu*) 0) #x6000)
(check "movdqa xmm0, [rax] with REX.W steps" (step-bytes #x1300 #x66 #x48 #x0F #x6F #x00) +x86-ok+)
(check "movdqa xmm0, [rax] with REX.W" (aref (x86-xmm *cpu*) 0) #x22222222222222221111111111111111)
;;; CLFLUSH [RDX] (0F AE 3A) and CLFLUSHOPT [RDX] (66 0F AE 3A): no effect in a model with no caches
;;; (tools/sdmgen/lisp.c); the step goes on to the next instruction and memory keeps its value
(fresh 0 0 #x2000)
(mem-write 8 #x2000 #x5A :le)
(check "clflush steps" (step-bytes #x1020 #x0F #xAE #x3A) +x86-ok+)
(check "clflush: next instruction" (x86-rip *cpu*) #x1023)
(check "clflushopt steps" (step-bytes #x1030 #x66 #x0F #xAE #x3A) +x86-ok+)
(check "clflushopt: next instruction" (x86-rip *cpu*) #x1034)
(check "clflush: memory kept" (mem-read 8 #x2000) #x5A)

;;; CPUID (0F A2) and XGETBV (0F 01 D0): the machine's answers through the hooks (state.lisp's own
;;; here: no leaf, XCR0 = 3); the registers' high halves cleared (CPUID's footnote 1)
(fresh #xFFFFFFFF00000001 #xFFFFFFFF00000000 #xFFFFFFFF00000000 #xFFFFFFFF00000000)
(check "cpuid steps" (step-bytes #x1040 #x0F #xA2) +x86-ok+)
(check "cpuid: the hook's registers" (list (gpr 0) (gpr 3) (gpr 1) (gpr 2)) (list 0 0 0 0))
(fresh #xFFFFFFFF00000000 0 #xFFFFFFFF00000000)
(check "xgetbv steps" (step-bytes #x1050 #x0F #x01 #xD0) +x86-ok+)
(check "xgetbv: XCR0 in EDX:EAX" (list (gpr 0) (gpr 2)) (list 3 0))

;;; AVX2 forms read since L-84 .. L-92, on ymm registers: VPCMPEQD ymm1, ymm1, ymm1 (C5 F5 76 C9: all
;;; ones), VPAND ymm0, ymm1, ymm2 (C5 F5 DB C2), VPSHUFB ymm0, ymm1, ymm2 (C4 E2 75 00 C2: byte 0 of
;;; each lane, the upper lane's from the upper lane)
(fresh)
(check "vpcmpeqd ymm steps" (step-bytes #x1060 #xC5 #xF5 #x76 #xC9) +x86-ok+)
(check "vpcmpeqd ymm: all ones" (x86-vreg *cpu* 1 256) (- (expt 2 256) 1))
(x86-set-vreg *cpu* 2 256 (+ (ash #x0F 128) #xF0F0) t)
(check "vpand ymm steps" (step-bytes #x1070 #xC5 #xF5 #xDB #xC2) +x86-ok+)
(check "vpand ymm" (x86-vreg *cpu* 0 256) (+ (ash #x0F 128) #xF0F0))
(x86-set-vreg *cpu* 1 256 (+ (ash #x99 128) #x11) t)
(x86-set-vreg *cpu* 2 256 (ash #x80 8) t)
(check "vpshufb ymm steps" (step-bytes #x1080 #xC4 #xE2 #x75 #x00 #xC2) +x86-ok+)
(check "vpshufb ymm: lane bytes, a set top bit zero"
       (x86-vreg *cpu* 0 256)
       (+ (* #x99 (loop for i from 16 below 32 sum (ash 1 (* 8 i))))
          (* #x11 (loop for i from 0 below 16 unless (= i 1) sum (ash 1 (* 8 i))))))

;;; VMOVLHPS and VMOVHLPS (MOVLHPS.sdm, MOVHLPS.sdm, erratum L-93): xmm1 from VEX.vvvv, xmm2 from the r/m.
;;; vmovlhps xmm0, xmm1, xmm2 (C5 F0 16 C2): xmm1's low quadword low, xmm2's high; vmovhlps xmm0, xmm1, xmm2
;;; (C5 F0 12 C2): xmm2's high quadword low, xmm1's high
(fresh 0)
(setf (aref (x86-xmm *cpu*) 0) #xAAAAAAAAAAAAAAAA9999999999999999
      (aref (x86-xmm *cpu*) 1) #x22222222222222221111111111111111
      (aref (x86-xmm *cpu*) 2) #x44444444444444443333333333333333)
(check "vmovlhps xmm0, xmm1, xmm2 steps" (step-bytes #x1400 #xC5 #xF0 #x16 #xC2) +x86-ok+)
(check "vmovlhps xmm0, xmm1, xmm2" (aref (x86-xmm *cpu*) 0) #x33333333333333331111111111111111)
(check "vmovhlps xmm0, xmm1, xmm2 steps" (step-bytes #x1410 #xC5 #xF0 #x12 #xC2) +x86-ok+)
(check "vmovhlps xmm0, xmm1, xmm2" (aref (x86-xmm *cpu*) 0) #x22222222222222224444444444444444)

;;; Two written operands naming one register: the one the operation sets last is kept. MULX rsi, rsi, rsi
;;; (C4 E2 CB F6 F6): the high half ([SDM] Vol. 2B, MULX), as a Unity game's string growth reads
;;; 0x2F * 0xAAAAAAAAAAAAAAAB's (31: it divides by 1.5); XADD rax, rax (48 0F C1 C0): the sum
(fresh 0)
(setf (aref (x86-gprs *cpu*) 2) #x2F (aref (x86-gprs *cpu*) 6) #xAAAAAAAAAAAAAAAB)
(check "mulx rsi, rsi, rsi steps" (step-bytes #x1420 #xC4 #xE2 #xCB #xF6 #xF6) +x86-ok+)
(check "mulx rsi, rsi, rsi: the high half" (gpr 6) #x1F)
(setf (aref (x86-gprs *cpu*) 0) 5)
(check "xadd rax, rax steps" (step-bytes #x1430 #x48 #x0F #xC1 #xC0) +x86-ok+)
(check "xadd rax, rax: the sum" (gpr 0) 10)

;;; SSE4a (sse4a.lisp): insertq xmm0, xmm2, 16, 16 (F2 0F 78 C2 10 10), as a Unity game's; extrq xmm0, 8, 4
;;; (66 0F 78 C0 08 04); insertq xmm0, xmm2 (F2 0F 79 C2: length [69:64], index [77:72]); extrq xmm0, xmm1
;;; (66 0F 79 C1: length [5:0], index [13:8]); length 0 is 64
(fresh 0)
(setf (aref (x86-xmm *cpu*) 0) #xAAAAAAAAAAAAAAAA1111111111111111
      (aref (x86-xmm *cpu*) 2) #x00000000000000000000000000005678)
(check "insertq xmm0, xmm2, 16, 16 steps" (step-bytes #x1440 #xF2 #x0F #x78 #xC2 #x10 #x10) +x86-ok+)
(check "insertq xmm0, xmm2, 16, 16" (aref (x86-xmm *cpu*) 0) #xAAAAAAAAAAAAAAAA1111111156781111)
(check "extrq xmm0, 8, 4 steps" (step-bytes #x1450 #x66 #x0F #x78 #xC0 #x08 #x04) +x86-ok+)
(check "extrq xmm0, 8, 4" (aref (x86-xmm *cpu*) 0) #xAAAAAAAAAAAAAAAA0000000000000011)
(setf (aref (x86-xmm *cpu*) 0) #x0000000000000000FFFFFFFFFFFFFFFF
      (aref (x86-xmm *cpu*) 2) #x00000000000038040000000000000000)
(check "insertq xmm0, xmm2 steps" (step-bytes #x1460 #xF2 #x0F #x79 #xC2) +x86-ok+)
(check "insertq xmm0, xmm2: 4 bits at 56" (aref (x86-xmm *cpu*) 0) #xF0FFFFFFFFFFFFFF)
(setf (aref (x86-xmm *cpu*) 0) #x123456789ABCDEF0
      (aref (x86-xmm *cpu*) 1) #x0000000000000000)
(check "extrq xmm0, xmm1 steps" (step-bytes #x1470 #x66 #x0F #x79 #xC1) +x86-ok+)
(check "extrq xmm0, xmm1: length 0 is 64" (aref (x86-xmm *cpu*) 0) #x123456789ABCDEF0)

;;; SSE4.2's string compares (pcmpstr.lisp). libc's strnlen: vpcmpistri xmm2, xmm2, #x38 (C4 E3 79 63 D2
;;; 38: unsigned bytes, equal each, masked negative) -> ECX the first zero byte's index; no zero: 16.
;;; pcmpistri xmm1, xmm2, 0 (66 0F 3A 63 CA 00: equal any): the first byte of xmm2's "hello" in xmm1's
;;; set "lo". pcmpestri xmm1, xmm2, #x0C (equal ordered) with EAX 2, EDX 5: "lo" found at 3.
;;; pcmpistrm xmm1, xmm2, #x40 (equal any, the mask expanded) -> XMM0.
;;; pcmpistri xmm1, xmm2, #x04 (ranges "az"): the first letter of "12b4" at 2
(fresh 0)
(setf (aref (x86-xmm *cpu*) 2) #x000000000000000000006F6C6C6568)             ; "hello"
(check "vpcmpistri xmm2, xmm2, #x38 steps" (step-bytes #x1500 #xC4 #xE3 #x79 #x63 #xD2 #x38) +x86-ok+)
(check "vpcmpistri xmm2, xmm2, #x38: strlen" (list (gpr 1) (flags)) (list 5 "C--ZS-"))
(setf (aref (x86-xmm *cpu*) 2) #x41414141414141414141414141414141)
(check "vpcmpistri, no zero byte steps" (step-bytes #x1510 #xC4 #xE3 #x79 #x63 #xD2 #x38) +x86-ok+)
(check "vpcmpistri, no zero byte: 16" (list (gpr 1) (flags)) (list 16 "------"))
(setf (aref (x86-xmm *cpu*) 1) #x6F6C                                       ; "lo"
      (aref (x86-xmm *cpu*) 2) #x6F6C6C6568)                                ; "hello"
(check "pcmpistri equal any steps" (step-bytes #x1520 #x66 #x0F #x3A #x63 #xCA #x00) +x86-ok+)
(check "pcmpistri equal any: l at 2" (list (gpr 1) (flags)) (list 2 "C--ZS-"))
(setf (aref (x86-gprs *cpu*) 0) 2 (aref (x86-gprs *cpu*) 2) 5)
(check "pcmpestri equal ordered steps" (step-bytes #x1530 #x66 #x0F #x3A #x61 #xCA #x0C) +x86-ok+)
(check "pcmpestri equal ordered: lo at 3" (list (gpr 1) (flags)) (list 3 "C--ZS-"))
(check "pcmpistrm equal any, expanded steps" (step-bytes #x1540 #x66 #x0F #x3A #x62 #xCA #x40) +x86-ok+)
(check "pcmpistrm equal any, expanded" (aref (x86-xmm *cpu*) 0) #xFFFFFF0000)
(setf (aref (x86-xmm *cpu*) 1) #x7A61                                       ; "az"
      (aref (x86-xmm *cpu*) 2) #x34623231)                                  ; "12b4"
(check "pcmpistri ranges steps" (step-bytes #x1550 #x66 #x0F #x3A #x63 #xCA #x04) +x86-ok+)
(check "pcmpistri ranges: b at 2" (list (gpr 1) (flags)) (list 2 "C--ZS-"))

;;; PCMPESTRI/M's lengths, the absolute value of the length register saturated to 16 (8) elements; EAX
;;; and EDX, RAX and RDX with REX.W (the "Effective Operand Size" tables) or VEX.W1 (verified on x86-64).
;;; "lo" (xmm1) in "hello" (xmm2), equal ordered (#x0C): at 3 for the lengths 2 and 5; xmm1's length 16
;;; ("lo" and 14 zeros): none, ECX 16, SF clear
(setf (aref (x86-xmm *cpu*) 1) #x6F6C (aref (x86-xmm *cpu*) 2) #x6F6C6C6568)
(setf (aref (x86-gprs *cpu*) 0) #x100000002 (aref (x86-gprs *cpu*) 2) 5)
(check "pcmpestri, RAX 2^32 + 2, no REX.W steps" (step-bytes #x1560 #x66 #x0F #x3A #x61 #xCA #x0C) +x86-ok+)
(check "pcmpestri, RAX 2^32 + 2, no REX.W: EAX 2" (list (gpr 1) (flags)) (list 3 "C--ZS-"))
(check "pcmpestri REX.W, RAX 2^32 + 2 steps" (step-bytes #x1570 #x66 #x48 #x0F #x3A #x61 #xCA #x0C) +x86-ok+)
(check "pcmpestri REX.W, RAX 2^32 + 2: 16" (list (gpr 1) (flags)) (list 16 "---Z--"))
(setf (aref (x86-gprs *cpu*) 0) #xFFFFFFFFFFFFFFFE (aref (x86-gprs *cpu*) 2) #xFFFFFFFFFFFFFFFB)
(check "pcmpestri REX.W, RAX -2, RDX -5 steps" (step-bytes #x1580 #x66 #x48 #x0F #x3A #x61 #xCA #x0C) +x86-ok+)
(check "pcmpestri REX.W, RAX -2, RDX -5: 2 and 5" (list (gpr 1) (flags)) (list 3 "C--ZS-"))
(setf (aref (x86-gprs *cpu*) 0) #xFFFFFFFE (aref (x86-gprs *cpu*) 2) 5)
(check "pcmpestri REX.W, RAX 2^32 - 2 steps" (step-bytes #x1590 #x66 #x48 #x0F #x3A #x61 #xCA #x0C) +x86-ok+)
(check "pcmpestri REX.W, RAX 2^32 - 2 (not -2): 16" (list (gpr 1) (flags)) (list 16 "---Z--"))
(setf (aref (x86-gprs *cpu*) 0) #x8000000000000000)
(check "pcmpestri REX.W, RAX -2^63 steps" (step-bytes #x15A0 #x66 #x48 #x0F #x3A #x61 #xCA #x0C) +x86-ok+)
(check "pcmpestri REX.W, RAX -2^63: 16" (list (gpr 1) (flags)) (list 16 "---Z--"))
(setf (aref (x86-gprs *cpu*) 0) #x100000002)
(check "vpcmpestri VEX.W1 steps" (step-bytes #x15B0 #xC4 #xE3 #xF9 #x61 #xCA #x0C) +x86-ok+)
(check "vpcmpestri VEX.W1, RAX 2^32 + 2: 16" (list (gpr 1) (flags)) (list 16 "---Z--"))
(check "vpcmpestri VEX.W0 steps" (step-bytes #x15C0 #xC4 #xE3 #x79 #x61 #xCA #x0C) +x86-ok+)
(check "vpcmpestri VEX.W0, EAX 2" (list (gpr 1) (flags)) (list 3 "C--ZS-"))
(check "vpcmpestrm VEX.W1, RAX 2^32 + 2 steps" (step-bytes #x15E0 #xC4 #xE3 #xF9 #x60 #xCA #x0C) +x86-ok+)
(check "vpcmpestrm VEX.W1, RAX 2^32 + 2: 16" (list (aref (x86-xmm *cpu*) 0) (flags)) (list 0 "---Z--"))
(check "vpcmpestrm VEX.W0, RAX 2^32 + 2 steps" (step-bytes #x15F0 #xC4 #xE3 #x79 #x60 #xCA #x0C) +x86-ok+)
(check "vpcmpestrm VEX.W0, EAX 2: mask #x8" (list (aref (x86-xmm *cpu*) 0) (flags)) (list #x8 "C--ZS-"))
(setf (aref (x86-gprs *cpu*) 0) 2 (aref (x86-gprs *cpu*) 2) #x100000005)
(check "vpcmpestri VEX.W1, RDX 2^32 + 5 steps" (step-bytes #x1600 #xC4 #xE3 #xF9 #x61 #xCA #x0C) +x86-ok+)
(check "vpcmpestri VEX.W1, RDX 2^32 + 5: 16 (ZF clear)" (list (gpr 1) (flags)) (list 3 "C---S-"))
(check "vpcmpestri VEX.W0, RDX 2^32 + 5 steps" (step-bytes #x1610 #xC4 #xE3 #x79 #x61 #xCA #x0C) +x86-ok+)
(check "vpcmpestri VEX.W0, EDX 5 (ZF set)" (list (gpr 1) (flags)) (list 3 "C--ZS-"))
(check "vpcmpestrm VEX.W1, RDX 2^32 + 5 steps" (step-bytes #x1620 #xC4 #xE3 #xF9 #x60 #xCA #x0C) +x86-ok+)
(check "vpcmpestrm VEX.W1, RDX 2^32 + 5: mask #x8, ZF clear" (list (aref (x86-xmm *cpu*) 0) (flags)) (list #x8 "C---S-"))
(check "vpcmpestrm VEX.W0, RDX 2^32 + 5 steps" (step-bytes #x1630 #xC4 #xE3 #x79 #x60 #xCA #x0C) +x86-ok+)
(check "vpcmpestrm VEX.W0, EDX 5: mask #x8, ZF set" (list (aref (x86-xmm *cpu*) 0) (flags)) (list #x8 "C--ZS-"))
;;; unsigned words, equal each, the mask's bits (#x09): RAX -9 and RDX 2^63 - 1
;;; saturate to 8, all equal
(setf (aref (x86-xmm *cpu*) 1) #x00010002000300040005000600070008
      (aref (x86-xmm *cpu*) 2) #x00010002000300040005000600070008
      (aref (x86-gprs *cpu*) 0) #xFFFFFFFFFFFFFFF7 (aref (x86-gprs *cpu*) 2) #x7FFFFFFFFFFFFFFF)
(check "pcmpestrm REX.W, words, RAX -9 steps" (step-bytes #x15D0 #x66 #x48 #x0F #x3A #x60 #xCA #x09) +x86-ok+)
(check "pcmpestrm REX.W, words, RAX -9, RDX 2^63 - 1: 8 and 8" (list (aref (x86-xmm *cpu*) 0) (flags))
       (list #xFF "C----O"))

;;; A byte register AH..BH and an operand of its stand-in's number (guest.lisp's X86-HI-CLASH-P): MOVZX EDI, BH
;;; (0F B6 FF) as a Unity game's, with R15 in BH's place and put back; MOVSX ESP, AH (0F BE E4)
(fresh 0)
(setf (aref (x86-gprs *cpu*) 3) #x9A00 (aref (x86-gprs *cpu*) 7) #xFFFFFFFFFFFFFFFF
      (aref (x86-gprs *cpu*) 15) #x1515151515151515)
(check "movzx edi, bh steps" (step-bytes #x1480 #x0F #xB6 #xFF) +x86-ok+)
(check "movzx edi, bh" (list (gpr 7) (gpr 3) (gpr 15)) (list #x9A #x9A00 #x1515151515151515))
(setf (aref (x86-gprs *cpu*) 0) #x8000 (aref (x86-gprs *cpu*) 4) #x123456789)
(check "movsx esp, ah steps" (step-bytes #x1490 #x0F #xBE #xE4) +x86-ok+)
(check "movsx esp, ah" (list (gpr 4) (gpr 0) (gpr 15)) (list #xFFFFFF80 #x8000 #x1515151515151515))

;;; misc user-mode forms through x86-step (misc.lisp): RDTSCP (0F 01 F9), RDPID RAX (F3 0F C7 F8),
;;; RDRAND RAX (48 0F C7 F0), XTEST (0F 01 D6), PSHUFW MM0, MM1, 0x1B (0F 70 C1 1B),
;;; XSAVE [RAX] (0F AE 20) / XRSTOR [RAX] (0F AE 28)
(fresh #xFFFFFFFF11111111 #xFFFFFFFF22222222 #xFFFFFFFF33333333)
(check "rdtscp steps" (step-bytes #x1700 #x0F #x01 #xF9) +x86-ok+)
(check "rdtscp step regs" (list (gpr 0) (gpr 1) (gpr 2)) (list 0 0 0))
(fresh #xFFFFFFFF12345678)
(check "rdpid rax steps" (step-bytes #x1710 #xF3 #x0F #xC7 #xF8) +x86-ok+)
(check "rdpid rax step" (gpr 0) 0)
(fresh 0)
(check "rdrand rax steps" (step-bytes #x1720 #x48 #x0F #xC7 #xF0) +x86-ok+)
(check "rdrand rax step" (list (/= (gpr 0) 0) (flags)) (list t "C-----"))
(fresh)
(check "xtest steps" (step-bytes #x1730 #x0F #x01 #xD6) +x86-ok+)
(check "xtest step flags" (flags) "---Z--")
(fresh)
(x86-set-mmreg *cpu* 1 #x4444333322221111)
(check "pshufw mm0, mm1, 0x1b steps" (step-bytes #x1740 #x0F #x70 #xC1 #x1B) +x86-ok+)
(check "pshufw mm0, mm1, 0x1b step" (x86-mmreg *cpu* 0) #x1111222233334444)
(fresh 3 0 0 #x5200) ; EAX=3, EDX=0, RBX=#x5200
(setf (x86-mxcsr *cpu*) #x3F80 (aref (x86-xmm *cpu*) 3) #xDEADBEEFCAFEBABE0102030405060708)
(mem-write 64 (+ #x5200 512) 0 :le)
(mem-write 64 (+ #x5200 520) 0 :le)
(dotimes (k 6) (mem-write 64 (+ #x5200 528 (* 8 k)) 0 :le))
(check "xsave [rbx] steps" (step-bytes #x1750 #x0F #xAE #x23) +x86-ok+)
(setf (x86-mxcsr *cpu*) #x1F80 (aref (x86-xmm *cpu*) 3) 0)
(check "xrstor [rbx] steps" (step-bytes #x1760 #x0F #xAE #x2B) +x86-ok+)
(check "xsave/xrstor step round-trip" (list (x86-mxcsr *cpu*) (aref (x86-xmm *cpu*) 3))
       (list #x3F80 #xDEADBEEFCAFEBABE0102030405060708))

;;; A branch of 64-bit mode to a non-canonical target (bits 63:47 not all equal, [SDM] Vol. 1, 3.3.7.1) raises #GP(0)
;;; at the branch ([SDM] Vol. 2A, JMP, CALL; Vol. 2B, RET): RIP stays the branch's, RSP is not changed. The step
;;; went on at the target, so a jump through a bad pointer ran on in garbage with no fault.
(fresh #x0000800000000000 0 0 0 #x8000)
(check "jmp rax, non-canonical: faults" (step-bytes #x1A00 #xFF #xE0) +x86-fault+)
(check "jmp rax, non-canonical: #GP, RIP the jump's" (list (x86-fault *cpu*) (x86-rip *cpu*)) (list 14 #x1A00))
(fresh #x7D8184847D808285 0 0 0 #x8000)
(check "call rax, non-canonical: faults" (step-bytes #x1A10 #xFF #xD0) +x86-fault+)
(check "call rax, non-canonical: RSP kept" (list (x86-fault *cpu*) (gpr 4) (x86-rip *cpu*)) (list 14 #x8000 #x1A10))
(fresh 0 0 0 0 #x8000)
(mem-write 64 #x8000 #x81817F81BFFF022F :le)
(check "ret to a non-canonical address: faults" (step-bytes #x1A20 #xC3) +x86-fault+)
(check "ret to a non-canonical address: RSP kept" (list (x86-fault *cpu*) (gpr 4) (x86-rip *cpu*)) (list 14 #x8000 #x1A20))
(fresh #xFFFF800000001000 0 0 0 #x8000)
(check "jmp rax, canonical high half: steps" (step-bytes #x1A30 #xFF #xE0) +x86-ok+)
(check "jmp rax, canonical high half: RIP" (x86-rip *cpu*) #xFFFF800000001000)
(fresh 0 0 0 0 #x8000)
(mem-write 64 #x8000 #x1500 :le)
(check "ret to a canonical address: steps" (list (step-bytes #x1A40 #xC3) (x86-rip *cpu*) (gpr 4)) (list +x86-ok+ #x1500 #x8008))

(format t "~D checks, ~D failed~%" *checks* *failed*)
(unless (= *failed* 0) (error "~D x86 step checks failed" *failed*))
