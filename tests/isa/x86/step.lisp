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

(format t "~D checks, ~D failed~%" *checks* *failed*)
(unless (= *failed* 0) (error "~D x86 step checks failed" *failed*))
