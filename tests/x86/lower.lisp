;;;; lower.lisp - the x86-64 emitter and decoder lowered to C: the recompiler's use of them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :lps3.x86)

(defvar *code* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 8) (64)) *code*))
(defvar *insn* (make-x86-insn))
(declaim (type x86-insn *insn*))

(define-entry main "lps3_main" ()
  (let ((p 0))
    ;; add rax, rcx; vpaddd ymm0, ymm1, ymm2; lzcnt rax, rcx; add [r12 + 4*r13 + 0x1000], rcx; mov r8, imm64
    (setq p (x86-emit *code* p (x86-form-index add.r/m64.r64) 1 0 0 0))
    (setq p (x86-emit *code* p (x86-form-index vpaddd.ymm.ymm.ymm/m256) 0 2 1 0))
    (setq p (x86-emit *code* p (x86-form-index lzcnt.r64.r/m64) 0 1 0 0))
    (setq p (x86-emit-mem *code* p (x86-form-index add.r/m64.r64) 1 12 13 4 #x1000 0 0))
    (setq p (x86-emit *code* p (x86-form-index mov.r64.imm64) 0 8 0 #x1122334455667788))
    (dotimes (i p)
      (host-write-hex (aref *code* i) 2)
      (host-write-string " "))
    (host-newline)
    ;; decode them back
    (let ((q 0))
      (loop while (< q p)
            do (let ((form (x86-decode *code* q *insn*)))
                 (host-write-dec form)
                 (host-write-string " len ")
                 (host-write-dec (x86i-len *insn*))
                 (host-newline)
                 (setq q (+ q (x86i-len *insn*))))))))

#-ctil (main)
