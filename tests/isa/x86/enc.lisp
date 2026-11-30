;;;; enc.lisp - the x86-64 emitter's bytes, and the decoder against it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The expected bytes are the host assembler's (llvm-mc -x86-asm-syntax=intel
;;;; -show-encoding) for the instruction in each comment. Then every form is
;;;; emitted, decoded and emitted again from what the decoder read: the same
;;;; encoding data must take the bytes both ways.

(in-package :lps3.x86)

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

;; (emits "asm" form reg rm vvvv imm bytes...)
(defmacro emits (what form reg rm vvvv imm &rest bytes)
  `(check ,what (bytes-of (x86-emit *buf* 0 (x86-form-index ,form) ,reg ,rm ,vvvv ,imm)) ',bytes))

;; (emits-mem "asm" form reg base index scale disp vvvv imm bytes...)
(defmacro emits-mem (what form reg base index scale disp vvvv imm &rest bytes)
  `(check ,what (bytes-of (x86-emit-mem *buf* 0 (x86-form-index ,form) ,reg ,base ,index ,scale ,disp ,vvvv ,imm))
          ',bytes))

(emits "add rax, rcx" add.r/m64.r64 1 0 0 0 #x48 #x01 #xC8)
(emits "add edx, r9d" add.r/m32.r32 9 2 0 0 #x44 #x01 #xCA)
(emits "add al, sil" add.r/m8.r8 6 0 0 0 #x40 #x00 #xF0)
(emits "add rbx, 0x7f" add.r/m64.imm8 0 3 0 #x7F #x48 #x83 #xC3 #x7F)
(emits "add rbx, 0x12345678" add.r/m64.imm32 0 3 0 #x12345678 #x48 #x81 #xC3 #x78 #x56 #x34 #x12)
(emits "sub ax, cx" sub.r/m16.r16 1 0 0 0 #x66 #x29 #xC8)
(emits "imul rax, rcx, 5" imul.r64.r/m64.imm8 0 1 0 5 #x48 #x6B #xC1 #x05)
(emits "shl rax, cl" shl.r/m64.cl 0 0 0 0 #x48 #xD3 #xE0)
(emits "shl rax, 1" shl.r/m64.1 0 0 0 0 #x48 #xD1 #xE0)
(emits "bswap r12" bswap.r64 0 12 0 0 #x49 #x0F #xCC)
(emits "mov r8, 0x1122334455667788" mov.r64.imm64 0 8 0 #x1122334455667788
       #x49 #xB8 #x88 #x77 #x66 #x55 #x44 #x33 #x22 #x11)
(emits "lzcnt rax, rcx" lzcnt.r64.r/m64 0 1 0 0 #xF3 #x48 #x0F #xBD #xC1)
(emits "popcnt eax, ecx" popcnt.r32.r/m32 0 1 0 0 #xF3 #x0F #xB8 #xC1)
(emits "andn rax, rcx, rdx" andn.r64a.r64b.r/m64 0 2 1 0 #xC4 #xE2 #xF0 #xF2 #xC2)
(emits "pdep r8, r9, r10" pdep.r64a.r64b.r/m64 8 10 9 0 #xC4 #x42 #xB3 #xF5 #xC2)
(emits "rorx eax, ecx, 3" rorx.r32.r/m32.imm8 0 1 0 3 #xC4 #xE3 #x7B #xF0 #xC1 #x03)
(emits "shlx r11, r12, r13" shlx.r64a.r/m64.r64b 11 12 13 0 #xC4 #x42 #x91 #xF7 #xDC)
(emits "paddb xmm1, xmm2" paddb.xmm.xmm/m128 1 2 0 0 #x66 #x0F #xFC #xCA)
(emits "paddb xmm9, xmm10" paddb.xmm.xmm/m128 9 10 0 0 #x66 #x45 #x0F #xFC #xCA)
(emits "vpaddd ymm0, ymm1, ymm2" vpaddd.ymm.ymm.ymm/m256 0 2 1 0 #xC5 #xF5 #xFE #xC2)
(emits "vpaddd xmm8, xmm9, xmm10" vpaddd.xmm.xmm.xmm/m128 8 10 9 0 #xC4 #x41 #x31 #xFE #xC2)
(emits "addps xmm0, xmm1" addps.xmm.xmm/m128 0 1 0 0 #x0F #x58 #xC1)
(emits "pshufhw xmm0, xmm1, 0x1b" pshufhw.xmm.xmm/m128.imm8 0 1 0 #x1B #xF3 #x0F #x70 #xC1 #x1B)
(emits "vpblendvb xmm0, xmm1, xmm2, xmm3" vpblendvb.xmm.xmm.xmm/m128.xmm 0 2 1 #x30
       #xC4 #xE3 #x71 #x4C #xC2 #x30)
(emits "sete al" sete.r/m8 0 0 0 0 #x0F #x94 #xC0)
(emits "cmova rax, rcx" cmova.r64.r/m64 0 1 0 0 #x48 #x0F #x47 #xC1)
(emits "bt rax, 5" bt.r/m64.imm8 0 0 0 5 #x48 #x0F #xBA #xE0 #x05)
(emits "movzx eax, dil" movzx.r32.r/m8 0 7 0 0 #x40 #x0F #xB6 #xC7)
(emits "cdq" cdq 0 0 0 0 #x99)
(emits "cqo" cqo 0 0 0 0 #x48 #x99)
(emits "cbw" cbw 0 0 0 0 #x66 #x98)
(emits "vzeroupper" vzeroupper 0 0 0 0 #xC5 #xF8 #x77)
(emits-mem "add [rax], rcx" add.r/m64.r64 1 0 16 1 0 0 0 #x48 #x01 #x08)
(emits-mem "add [rsp + 8], rcx" add.r/m64.r64 1 4 16 1 8 0 0 #x48 #x01 #x4C #x24 #x08)
(emits-mem "add [rbp], rcx" add.r/m64.r64 1 5 16 1 0 0 0 #x48 #x01 #x4D #x00)
(emits-mem "add [r12 + 4*r13 + 0x1000], rcx" add.r/m64.r64 1 12 13 4 #x1000 0 0
           #x4B #x01 #x8C #xAC #x00 #x10 #x00 #x00)
(emits-mem "add [rip + 0x10], rcx" add.r/m64.r64 1 16 16 1 #x10 0 0 #x48 #x01 #x0D #x10 #x00 #x00 #x00)
(emits-mem "vpaddd ymm0, ymm1, [rax + 8*rbx - 8]" vpaddd.ymm.ymm.ymm/m256 0 0 3 8 -8 1 0
           #xC5 #xF5 #xFE #x44 #xD8 #xF8)
(emits-mem "movbe eax, [rcx]" movbe.r32.m32 0 1 16 1 0 0 0 #x0F #x38 #xF0 #x01)

;;; every form: emitted (registers 9, 10, 3 and an immediate; memory for a
;;; memory-only r/m), decoded, emitted again from the decoder's fields
(let ((insn (make-x86-insn)) (round 0) (bad 0))
  (dolist (f (x86-form-list))
    (let* ((i (x86f-index f))
           (e (aref *x86-enc* i))
           (mem (= (x86e rmmem e) 1))
           (end (if mem
                    (x86-emit-mem *buf* 0 i 9 10 16 1 #x40 3 #x7F)
                    (x86-emit *buf* 0 i 9 10 3 #x7F)))
           (want (bytes-of end))
           (form (x86-decode *buf* 0 insn)))
      (setq round (+ round 1))
      (if (< form 0)
          (progn (setq bad (+ bad 1)) (format t "FAIL decode ~A: ~{~2,'0X~^ ~}~%" (x86f-name f) want))
          (let ((end2 (if (= (x86i-mem insn) 1)
                          (x86-emit-mem *buf* 0 form (x86i-reg insn) (x86i-base insn) (x86i-index insn)
                                        (x86i-scale insn) (x86i-disp insn) (x86i-vvvv insn) (x86i-imm insn))
                          (x86-emit *buf* 0 form (x86i-reg insn) (x86i-rm insn) (x86i-vvvv insn) (x86i-imm insn)))))
            (unless (and (= end2 end) (= (x86i-len insn) end) (equal (bytes-of end2) want))
              (setq bad (+ bad 1))
              (format t "FAIL round trip ~A as ~A: ~{~2,'0X~^ ~} -> ~{~2,'0X~^ ~}~%"
                      (x86f-name f) (x86f-name (nth form (x86-form-list))) want (bytes-of end2)))))))
  (setq *checks* (+ *checks* round) *failed* (+ *failed* bad)))

(format t "~D checks, ~D failed~%" *checks* *failed*)
(unless (= *failed* 0) (error "~D x86 encoding checks failed" *failed*))
