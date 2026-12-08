;;;; step.lisp - the IA-32 guest role's step (src/isa/i386/guest.lisp) on small programs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The bytes are llvm-mc's (-triple=i386 -x86-asm-syntax=intel -show-encoding), the instruction in each
;;;; comment. Each program runs until it reaches its END address; the registers and memory it leaves
;;;; are compared with what the instructions do ([SDM] Vol. 2, each page's Operation).

(in-package :isa.i386)

(defvar *cpu* (make-i386))
(defvar *checks* 0)
(defvar *failed* 0)

(defun check (what got want)
  (setq *checks* (+ *checks* 1))
  (unless (equal got want)
    (setq *failed* (+ *failed* 1))
    (format t "FAIL ~A: got ~S, want ~S~%" what got want)))

(defun gpr (n) (aref (i386-gprs *cpu*) n))

(defun load-bytes (at bytes)
  (let ((a at)) (dolist (b bytes) (mem-write 8 a b :le) (setq a (+ a 1)))))

(defun fresh (&rest regs)
  (setq *cpu* (make-i386))
  (i386-cache-flush)
  (let ((n 0)) (dolist (v regs) (setf (aref (i386-gprs *cpu*) n) v) (setq n (+ n 1)))))

(defun run-to (at end bytes &optional (limit 1000))
  "load BYTES at AT, run from AT until EIP is END -> the last stop code"
  (load-bytes at bytes)
  (setf (i386-eip *cpu*) at)
  (let ((st +i386-ok+) (n 0))
    (loop while (and (= st +i386-ok+) (/= (i386-eip *cpu*) end) (< n limit))
          do (setq st (i386-step *cpu*) n (+ n 1)))
    (unless (= st +i386-ok+)
      (format t "  stopped ~D at ~X on " st (i386-eip *cpu*)) (i386-say-form *i386-last-form*) (terpri))
    st))

;; sum 1..10:   xor eax, eax (31 C0); mov ecx, 10 (B9 0A 00 00 00);
;;   l: add eax, ecx (01 C8); dec ecx (49); jne l (75 FB)
(fresh)
(check "sum runs" (run-to #x1000 #x100C '(#x31 #xC0 #xB9 #x0A 0 0 0 #x01 #xC8 #x49 #x75 #xFB)) +i386-ok+)
(check "sum 1..10" (list (gpr 0) (gpr 1)) '(55 0))

;; the stack: mov esp, 0x8000 (BC 00 80 00 00); push 0x12345678 (68 78 56 34 12); call f (E8 02 00 00 00);
;;   jmp end (EB 03); f: pop ebx (5B); push ebx (53); ret (C3); end:
(fresh)
(check "call runs" (run-to #x2000 #x2015 '(#xBC 0 #x80 0 0 #x68 #x78 #x56 #x34 #x12 #xE8 2 0 0 0 #xEB 3 #x5B #x53 #xC3))
       +i386-ok+)
(check "call: the return address" (gpr 3) #x200F)
(check "call: esp" (gpr 4) #x7FFC)
(check "call: the pushed value" (mem-read 32 #x7FFC :le) #x12345678)

;; rep movsb: mov esi, 0x3100 (BE 00 31 00 00); mov edi, 0x3200 (BF 00 32 00 00); mov ecx, 5 (B9 05 00 00 00);
;;   cld (FC); rep movsb (F3 A4)
(fresh)
(load-bytes #x3100 '(1 2 3 4 5 6))
(check "rep movsb runs" (run-to #x3000 #x3013 '(#xBE 0 #x31 0 0 #xBF 0 #x32 0 0 #xB9 5 0 0 0 #xFC #xF3 #xA4)) +i386-ok+)
(check "rep movsb: the bytes" (list (mem-read 32 #x3200 :le) (mem-read 8 #x3204 :le) (mem-read 8 #x3205 :le))
       (list #x04030201 5 0))
(check "rep movsb: esi edi ecx" (list (gpr 6) (gpr 7) (gpr 1)) (list #x3105 #x3205 0))

;; AH..BH: mov eax, 0x1234 (B8 34 12 00 00); mov ch, ah (88 E5); movzx edx, ch (0F B6 D5); add ah, 1 (80 C4 01)
(fresh)
(check "ah runs" (run-to #x4000 #x400D '(#xB8 #x34 #x12 0 0 #x88 #xE5 #x0F #xB6 #xD5 #x80 #xC4 1)) +i386-ok+)
(check "ah: eax ecx edx" (list (gpr 0) (gpr 1) (gpr 2)) (list #x1334 #x1200 #x12))

;; the memory operands: mov ebx, 0x5000 (BB 00 50 00 00); mov ecx, 2 (B9 02 00 00 00);
;;   mov dword ptr [ebx + 4*ecx + 8], 0xCAFE (C7 44 8B 08 FE CA 00 00); mov eax, dword ptr [0x5010] (8B 05 10 50 00 00)
(fresh)
(check "mem runs" (run-to #x4100 #x4118 '(#xBB 0 #x50 0 0 #xB9 2 0 0 0 #xC7 #x44 #x8B 8 #xFE #xCA 0 0 #x8B 5 #x10 #x50 0 0))
       +i386-ok+)
(check "mem: [0x5010]" (gpr 0) #xCAFE)

;; a form of the model or #UD: cmove eax, ecx (0F 44 C1) is a P6 form; bswap ecx (0F C9) an i486 one
(fresh 0 #x11223344)
(let ((st (run-to #x4200 #x4203 '(#x0F #x44 #xC1))))
  (if (member :cmov (i386-model-features))
      (check "cmove on a P6" st +i386-ok+)
      (progn (check "cmove before the P6: a fault" st +i386-fault+)
             (check "cmove before the P6: #UD" (i386-fault *cpu*) 7))))
(fresh 0 #x11223344)
(check "bswap runs" (run-to #x4300 #x4302 '(#x0F #xC9)) +i386-ok+)
(check "bswap" (gpr 1) #x44332211)

;; a memory offset (MOV A0-A3, every model): mov eax, [0x10108] (A1 08 01 01 00); mov [0x6000], eax
;;   (A3 00 60 00 00); mov al, [0x6001] (A0 01 60 00 00); mov [0x6010], al (A2 10 60 00 00)
(fresh 0 0 0 0)
(mem-write 32 #x10108 #x11223344 :le)
(check "moffs runs" (run-to #x4400 #x4414 '(#xA1 8 1 1 0 #xA3 0 #x60 0 0 #xA0 1 #x60 0 0 #xA2 #x10 #x60 0 0))
       +i386-ok+)
(check "moffs: eax" (gpr 0) #x11223333)
(check "moffs: [0x6000]" (mem-read 32 #x6000 :le) #x11223344)
(check "moffs: [0x6010]" (mem-read 8 #x6010 :le) #x33)
;; a moffs under FS is an offset from FS's base: FS base 6000h; mov eax, fs:[4] (64 A1 04 00 00 00) reads
;;   [6004h]; mov fs:[20h], eax (64 A3 20 00 00 00) writes [6020h]
(mem-write 32 #x6004 #x5566AABB :le)
(setf (i386-fsbase *cpu*) #x6000)
(check "fs moffs runs" (run-to #x4480 #x448C '(#x64 #xA1 4 0 0 0 #x64 #xA3 #x20 0 0 0)) +i386-ok+)
(setf (i386-fsbase *cpu*) 0)
(check "fs moffs: eax" (gpr 0) #x5566AABB)
(check "fs moffs: [0x6020]" (mem-read 32 #x6020 :le) #x5566AABB)
;; the flags through AH (LAHF, SAHF, every model): xor eax, eax (31 C0); stc (F9); lahf (9F); mov ebx, eax (89 C3);
;;   mov ah, 0x80 (B4 80); sahf (9E); lahf (9F). XOR sets ZF and PF; LAHF gives SF:ZF:0:AF:0:PF:1:CF
(fresh 0 0 0 0)
(check "lahf runs" (run-to #x4500 #x450A '(#x31 #xC0 #xF9 #x9F #x89 #xC3 #xB4 #x80 #x9E #x9F)) +i386-ok+)
(check "lahf: ZF PF 1 CF" (gpr 3) #x4700)
(check "sahf then lahf: SF 1" (gpr 0) #x8200)
;; the I/O ports (IN, OUT, every model). With no machine the port is refused by name: in al, 0x60 (E4 60)
;;   stops with +i386-port+ and notes port 60h, 8 bits, a read
(fresh)
(check "in refused" (run-to #x4600 #x4602 '(#xE4 #x60)) +i386-port+)
(check "in refused: the port" *i386-port-refused* (+ 1 #x60 (ash 8 16)))
(setq *i386-port-refused* 0)
;; a machine's ports: OUT keeps what it wrote, IN reads the port number plus the width.
;;   mov dx, 0x80c0 (66 BA C0 80); mov al, 0x5a (B0 5A); out dx, al (EE); mov eax, 0x11223344
;;   (B8 44 33 22 11); out 0x20, eax (E7 20); in ax, dx (66 ED); mov ebx, eax (89 C3); in eax, 0xc0 (E5 C0)
(defvar *port-out* nil)
(defun i386-port-in (cpu w port)
  (declare (ignore cpu))
  (+ port w))
(defun i386-port-out (cpu w port v)
  (declare (ignore cpu))
  (push (list port w v) *port-out*)
  nil)
(fresh)
(check "ports run" (run-to #x4700 #x4717 '(#x66 #xBA #xC0 #x80 #xB0 #x5A #xEE #xB8 #x44 #x33 #x22 #x11 #xE7 #x20
                                           #x66 #xED #x89 #xC3 #xE5 #xC0))
       +i386-ok+)
(check "out: port, width, value" (reverse *port-out*) (list (list #x80C0 8 #x5A) (list #x20 32 #x11223344)))
(check "in ax, dx: the low half" (gpr 3) #x112280D0)
(check "in eax, 0xc0" (gpr 0) #xE0)
;; WBINVD (every model from the i486): no caches, so the store before it is in memory and stays:
;;   mov dword ptr [0x6100], 0x12345678 (C7 05 00 61 00 00 78 56 34 12); wbinvd (0F 09)
(fresh)
(check "wbinvd runs" (run-to #x4800 #x480C '(#xC7 5 0 #x61 0 0 #x78 #x56 #x34 #x12 #x0F 9)) +i386-ok+)
(check "wbinvd: [0x6100]" (mem-read 32 #x6100 :le) #x12345678)
;; SFENCE (0F AE F8, the SSE models) is not CLFLUSH (0F AE /7, a memory operand only): sfence; nop
(fresh)
(let ((st (run-to #x4900 #x4904 '(#x0F #xAE #xF8 #x90))))
  (if (member :sse (i386-model-features))
      (check "sfence runs" st +i386-ok+)
      (check "sfence before SSE: #UD" (list st (i386-fault *cpu*)) (list +i386-fault+ 7))))
;; FNSTSW AX (DF E0, no operand-size prefix): mov eax, 0xffffffff (B8 FF FF FF FF); fnstsw ax (DF E0): AX is
;;   the status word, the high half stays
(fresh)
(check "fnstsw ax runs" (run-to #x4A00 #x4A07 '(#xB8 #xFF #xFF #xFF #xFF #xDF #xE0)) +i386-ok+)
(check "fnstsw ax" (gpr 0) (logior #xFFFF0000 (i386-fsw *cpu*)))
;; IDIV r/m8 and r/m16 (IDIV.sdm, E-2, read since its byte and word forms): mov eax, 0xFFF9 (B8 F9 FF 00 00,
;;   AX -7); mov ecx, 2 (B9 02 00 00 00); idiv cl (F6 F9): AL -3, AH -1. Then mov edx, 0xFFFF (BA FF FF 00 00:
;;   DX:AX -7); idiv cx (66 F7 F9): AX -3, DX -1, the high halves kept
(fresh)
(check "idiv r/m8 runs" (run-to #x4B00 #x4B0C '(#xB8 #xF9 #xFF 0 0 #xB9 2 0 0 0 #xF6 #xF9)) +i386-ok+)
(check "idiv r/m8: AX" (ldb (byte 16 0) (gpr 0)) #xFFFD)
(fresh)
(check "idiv r/m16 runs" (run-to #x4C00 #x4C12 '(#xB8 #xF9 #xFF 0 0 #xBA #xFF #xFF 0 0 #xB9 2 0 0 0 #x66 #xF7 #xF9))
       +i386-ok+)
(check "idiv r/m16: AX and DX" (list (gpr 0) (gpr 2)) '(#xFFFD #xFFFF))
;; XCHG EAX, EDX in its one-byte form, 90+rd (92): the register is the opcode's (sdmgen read it as fixed at EAX
;;   from the Op/En row of the other operand order, so 92 ran as XCHG EAX, EAX)
(fresh 1 0 2)
(check "xchg eax, edx (92) runs" (run-to #x4D00 #x4D01 '(#x92)) +i386-ok+)
(check "xchg eax, edx (92)" (list (gpr 0) (gpr 2)) '(2 1))
(format t "model ~(~A~): ~D checks, ~D failed~%" (i386-model) *checks* *failed*)
(unless (= *failed* 0) (error "~D i386 step checks failed" *failed*))
