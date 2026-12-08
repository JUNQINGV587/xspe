;;;; enc.lisp - the IA-32 emitter's bytes against an independent assembler, and the decoder against the emitter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The expected bytes are LLVM's (llvm-mc 19 -triple=i386 -x86-asm-syntax=intel -show-encoding) for the
;;;; instruction in each comment; the displacement-only forms are checked by disassembling them with
;;;; llvm-mc -disassemble -triple=i386 (LLVM assembles 'mov [4096], eax' as the moffs form A3, a form of
;;;; its own). The model is the i686 with MMX, FXSR and SSE (the Pentium III's, featsse.lisp). Then every
;;;; form of the model is emitted, decoded and emitted again from
;;;; what the decoder read: the same encoding word takes the bytes both ways, with 32-bit mode's rules
;;;; (no REX: 40H-4FH are INC and DEC; mod 00 r/m 101 a displacement alone).

(in-package :isa.i386)

(defvar *buf* (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *checks* 0)
(defvar *failed* 0)

(defun bytes-of (end)
  (let ((l nil))
    (dotimes (i end) (push (aref *buf* i) l))
    (nreverse l)))

(defun check (what got want)
  (setq *checks* (+ *checks* 1))
  (unless (equal got want)
    (setq *failed* (+ *failed* 1))
    (format t "FAIL ~A: got ~{~2,'0X~^ ~}, want ~{~2,'0X~^ ~}~%" what got want)))

(defmacro emits (what form reg rm imm &rest bytes)
  `(check ,what (bytes-of (i386-emit *buf* 0 (i386-form-index ,form) ,reg ,rm ,imm)) ',bytes))

(defmacro emits-mem (what form reg base index scale disp imm &rest bytes)
  `(check ,what (bytes-of (i386-emit-mem *buf* 0 (i386-form-index ,form) ,reg ,base ,index ,scale ,disp ,imm))
          ',bytes))

(emits "add eax, ecx" add.r/m32.r32 1 0 0 #x01 #xC8)
(emits "add dl, bh" add.r/m8.r8 7 2 0 #x00 #xFA)
(emits "inc esi" inc.r32 0 6 0 #x46)
(emits "dec edi" dec.r32 0 7 0 #x4F)
(emits "add ebx, 127" add.r/m32.imm8 0 3 #x7F #x83 #xC3 #x7F)
(emits "add ebx, 0x12345678" add.r/m32.imm32 0 3 #x12345678 #x81 #xC3 #x78 #x56 #x34 #x12)
(emits "sub ax, cx" sub.r/m16.r16 1 0 0 #x66 #x29 #xC8)
(emits "imul eax, ecx, 5" imul.r32.r/m32.imm8 0 1 5 #x6B #xC1 #x05)
(emits "shl eax, cl" shl.r/m32.cl 0 0 0 #xD3 #xE0)
(emits "bswap esp" bswap.r32 0 4 0 #x0F #xCC)
(emits "mov edi, 0x11223344" mov.r32.imm32 0 7 #x11223344 #xBF #x44 #x33 #x22 #x11)
(emits "cmove eax, ecx" cmove.r32.r/m32 0 1 0 #x0F #x44 #xC1)
(emits "xadd ecx, edx" xadd.r/m32.r32 2 1 0 #x0F #xC1 #xD1)
(emits "rdtsc" rdtsc 0 0 0 #x0F #x31)
(emits "cpuid" cpuid 0 0 0 #x0F #xA2)
(emits "push ebp" push.r32 0 5 0 #x55)
(emits "pop ebx" pop.r32 0 3 0 #x5B)
(emits "ud2" ud2 0 0 0 #x0F #x0B)
(emits "movzx eax, ah" movzx.r32.r/m8 0 4 0 #x0F #xB6 #xC4)
(emits-mem "cmpxchg8b qword ptr [esi]" cmpxchg8b.m64 0 6 8 1 0 0 #x0F #xC7 #x0E)
(emits-mem "mov eax, dword ptr [ebx + 4*ecx + 16]" mov.r32.r/m32 0 3 1 4 16 0 #x8B #x44 #x8B #x10)
(emits-mem "mov eax, dword ptr [esp]" mov.r32.r/m32 0 4 8 1 0 0 #x8B #x04 #x24)
(emits-mem "mov eax, dword ptr [ebp]" mov.r32.r/m32 0 5 8 1 0 0 #x8B #x45 #x00)
(emits-mem "lea ecx, [eax + 2*eax]" lea.r32.m 1 0 0 2 0 0 #x8D #x0C #x40)
(emits-mem "mov byte ptr [ecx + 128], dl" mov.r/m8.r8 2 1 8 1 128 0 #x88 #x91 #x80 #x00 #x00 #x00)
;; (llvm-mc -disassemble) 'mov dword ptr [4096], eax', 'mov eax, dword ptr [4*ecx + 4096]'
(emits-mem "mov dword ptr [4096], eax" mov.r/m32.r32 0 8 8 1 4096 0 #x89 #x05 #x00 #x10 #x00 #x00)
(emits-mem "mov eax, dword ptr [4*ecx + 4096]" mov.r32.r/m32 0 8 1 4 4096 0 #x8B #x04 #x8D #x00 #x10 #x00 #x00)
;; MOV with a memory offset (A0-A3): the address an immediate of 32 bits, no ModRM (llvm-mc19)
(emits "mov eax, dword ptr [0x10108]" mov.eax.moffs32 0 0 #x10108 #xA1 #x08 #x01 #x01 #x00)
(emits "mov al, byte ptr [0x12345678]" mov.al.moffs8 0 0 #x12345678 #xA0 #x78 #x56 #x34 #x12)
(emits "mov ax, word ptr [0x80]" mov.ax.moffs16 0 0 #x80 #x66 #xA1 #x80 #x00 #x00 #x00)
(emits "mov dword ptr [0xFD000000], eax" mov.moffs32.eax 0 0 #xFD000000 #xA3 #x00 #x00 #x00 #xFD)
(emits "mov byte ptr [0x10], al" mov.moffs8.al 0 0 #x10 #xA2 #x10 #x00 #x00 #x00)
(emits "mov word ptr [0x1234], ax" mov.moffs16.ax 0 0 #x1234 #x66 #xA3 #x34 #x12 #x00 #x00)
;; MMX forms (mmx.lisp): llvm-mc19
(emits "paddusb mm1, mm2" paddusb.mm.mm/m64 1 2 0 #x0F #xDC #xCA)
(emits "psrlq mm5, 3" psrlq.mm.imm8 0 5 3 #x0F #x73 #xD5 #x03)
(emits "movd mm1, ecx" movd.mm.r/m32 1 1 0 #x0F #x6E #xC9)
(emits "pshufw mm1, mm2, 0x1b" rmi 1 2 #x1B #x0F #x70 #xCA #x1B)
(emits "pextrw ecx, mm2, 6" pextrw.r32.mm.imm8 1 2 6 #x0F #xC5 #xCA #x06)
(emits "maskmovq mm1, mm2" rm~6 1 2 0 #x0F #xF7 #xCA)
(emits "emms" emms 0 0 0 #x0F #x77)
;; the x87 forms (src/isa/x86/x87forms.lisp): ST(i) in the second byte, the memory operands' widths (llvm-mc19, Intel
;; syntax; its AT&T listing swaps FSUB/FSUBR and FDIV/FDIVR of ST(i), ST(0), the Intel input does not)
(emits "fadd st, st(3)" fadd.st0.sti 0 3 0 #xD8 #xC3)
(emits "fadd st(3), st" fadd.sti.st0 0 3 0 #xDC #xC3)
(emits "faddp st(2), st" faddp.sti.st0 0 2 0 #xDE #xC2)
(emits "fsub st(2), st" fsub.sti.st0 0 2 0 #xDC #xEA)
(emits "fsubr st(2), st" fsubr.sti.st0 0 2 0 #xDC #xE2)
(emits "fsubrp st(5), st" fsubrp.sti.st0 0 5 0 #xDE #xE5)
(emits "fdivr st, st(1)" fdivr.st0.sti 0 1 0 #xD8 #xF9)
(emits "fdivp st(4), st" fdivp.sti.st0 0 4 0 #xDE #xFC)
(emits "fld st(6)" fld.sti 0 6 0 #xD9 #xC6)
(emits "fstp st(1)" fstp.sti 0 1 0 #xDD #xD9)
(emits "fxch st(3)" fxch.sti 0 3 0 #xD9 #xCB)
(emits "fucomi st, st(2)" fucomi.st.sti 0 2 0 #xDB #xEA)
(emits "fcomip st, st(7)" fcomip.st.sti 0 7 0 #xDF #xF7)
(emits "fcmovnbe st, st(4)" fcmovnbe.st0.sti 0 4 0 #xDB #xD4)
(emits "ffree st(5)" ffree.sti 0 5 0 #xDD #xC5)
(emits "fxtract" fxtract 0 0 0 #xD9 #xF4)
(emits "fucompp" fucompp 0 0 0 #xDA #xE9)
(emits-mem "fld dword ptr [esi]" fld.m32fp 0 6 8 1 0 0 #xD9 #x06)
(emits-mem "fld tbyte ptr [esi]" fld.m80fp 0 6 8 1 0 0 #xDB #x2E)
(emits-mem "fistp qword ptr [esi]" fistp.m64int 0 6 8 1 0 0 #xDF #x3E)
(emits-mem "fidivr word ptr [esi]" fidivr.m16int 0 6 8 1 0 0 #xDE #x3E)
(emits-mem "fcomp qword ptr [esi]" fcomp.m64fp 0 6 8 1 0 0 #xDC #x1E)
(emits-mem "fstp tbyte ptr [esi]" fstp.m80fp 0 6 8 1 0 0 #xDB #x3E)
(emits-mem "fild dword ptr [esi]" fild.m32int 0 6 8 1 0 0 #xDB #x06)
#+(or)
(emits "addps xmm1, xmm2" addps.xmm.xmm/m128 1 2 0 #x0F #x58 #xCA)

;; every form of the model, register and memory, through the decoder and back
(defvar *insn* (make-i386-insn))
(defvar *round* 0)
(defvar *round-failed* 0)

(defun bytes-at (start end)
  (let ((l nil))
    (loop for i from start below end do (push (aref *buf* i) l))
    (nreverse l)))

(defun role-op (f role)
  "F's operand of ROLE (:reg or :rm; a +r opcode's register is the :rm), or nil"
  (or (find-if (lambda (o) (eq (second o) role)) (x86f-operands f))
      (and (eq role :rm) (find-if (lambda (o) (eq (second o) :opreg)) (x86f-operands f)))))

(defun reg-for (f role n)
  "register N for F's ROLE when it has a register there, else 0"
  (let ((o (role-op f role)))
    (if (and o (member (third o) '(gpr vec mm fpr sreg))) n 0)))

(defun imm-for (e)
  "the bytes of #x1122334455667788 the immediates of encoding word E hold (its second one from bit 32)"
  (let ((v #x1122334455667788) (n1 (ldb (byte 4 24) e)) (n2 (ldb (byte 4 28) e)))
    (if (> n2 0)
        (logior (ldb (byte (* 8 n1) 0) v) (ash (ldb (byte (* 8 n2) 0) v) 32))
        (ldb (byte (* 8 n1) 0) v))))

(defun round-trip (f memp)
  (let* ((e (x86f-enc f))
         (i (x86f-index f))
         (imm (imm-for e))
         (end (if memp
                  (i386-emit-mem *buf* 0 i (reg-for f :reg 3) 6 1 4 -100 imm)
                  (i386-emit *buf* 0 i (reg-for f :reg 3) (reg-for f :rm 2) imm)))
         (want (bytes-of end)))
    (setq *round* (+ *round* 1))
    (let ((g (i386-decode *buf* 0 *insn*)))
      (if (< g 0)
          (progn (setq *round-failed* (+ *round-failed* 1))
                 (format t "FAIL round trip ~(~A~)~:[~; (memory)~]: no form decodes ~{~2,'0X~^ ~}~%" (x86f-name f) memp want))
          ;; the decoded fields of the roles the decoded form has (the decoder gives a /digit form's digit as its reg)
          (let* ((gf (nth g (i386-form-list)))
                 (again (if (= (i386i-mem *insn*) 1)
                            (i386-emit-mem *buf* 16 g (if (role-op gf :reg) (i386i-reg *insn*) 0) (i386i-base *insn*)
                                           (i386i-index *insn*) (i386i-scale *insn*) (i386i-disp *insn*) (i386i-imm *insn*))
                            (i386-emit *buf* 16 g (if (role-op gf :reg) (i386i-reg *insn*) 0)
                                       (if (role-op gf :rm) (i386i-rm *insn*) 0) (i386i-imm *insn*))))
                 (got (bytes-at 16 again)))
            (unless (and (equal got want) (= (i386i-len *insn*) end))
              (setq *round-failed* (+ *round-failed* 1))
              (format t "FAIL round trip ~(~A~)~:[~; (memory)~]: ~{~2,'0X~^ ~} decodes as ~(~A~), emits ~{~2,'0X~^ ~}~%"
                      (x86f-name f) memp want (x86f-name (nth g (i386-form-list))) got)))))))

(dolist (f (i386-form-list))
  (when (i386-form-in-model-p f)
    (let ((e (x86f-enc f)) (m (isa.x86:x86-mem-operand (x86f-operands f))))
      ;; a register r/m (or none), unless the r/m is memory only; a memory r/m when it may be one
      (unless (= (ldb (byte 1 42) e) 1) (round-trip f nil))
      (when m (round-trip f t)))))

(format t "~D of ~D checks against LLVM failed~%" *failed* *checks*)
(format t "~D of ~D round trips failed~%" *round-failed* *round*)
(format t "the model ~(~A~): ~D of ~D forms~%" (i386-model) (count-if #'i386-form-in-model-p (i386-form-list))
        (length (i386-form-list)))
