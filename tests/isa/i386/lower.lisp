;;;; lower.lisp - the IA-32 emitter, decoder and guest step lowered to C.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Emits a few forms (the bytes of tests/isa/i386/enc.lisp, from llvm-mc), decodes them back, and runs a
;;;; guest program with the step: sum 1..10 (tests/isa/i386/step.lisp).

(in-package :isa.i386)

(defvar *code* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 8) (64)) *code*))
(defvar *insn* (make-i386-insn))
(declaim (type i386-insn *insn*))
(defvar *cpu* (make-i386))
(declaim (type i386 *cpu*))
(defvar *prog* (make-array 12 :element-type '(unsigned-byte 8)
                              :initial-contents '(#x31 #xC0 #xB9 #x0A 0 0 0 #x01 #xC8 #x49 #x75 #xFB)))
(declaim (type (simple-array (unsigned-byte 8) (12)) *prog*))

(define-entry main "main" ()
  (let ((p 0))
    ;; add eax, ecx; inc esi; mov eax, [ebx + 4*ecx + 16]; mov edi, 0x11223344
    (setq p (i386-emit *code* p (i386-form-index add.r/m32.r32) 1 0 0))
    (setq p (i386-emit *code* p (i386-form-index inc.r32) 0 6 0))
    (setq p (i386-emit-mem *code* p (i386-form-index mov.r32.r/m32) 0 3 1 4 16 0))
    (setq p (i386-emit *code* p (i386-form-index mov.r32.imm32) 0 7 #x11223344))
    (dotimes (i p)
      (host-write-hex (aref *code* i) 2)
      (host-write-string " "))
    (host-newline)
    (let ((q 0))
      (loop while (< q p)
            do (let ((form (i386-decode *code* q *insn*)))
                 (i386-say-form form)
                 (host-write-string " len ")
                 (host-write-dec (i386i-len *insn*))
                 (host-newline)
                 (setq q (+ q (i386i-len *insn*)))))))
  ;; xor eax, eax; mov ecx, 10; l: add eax, ecx; dec ecx; jne l
  (let ((a #x1000) (st 0))
    (dotimes (i 12)
      (mem-write 8 a (aref *prog* i) :le)
      (setq a (+ a 1)))
    (setf (i386-eip *cpu*) #x1000)
    (loop while (and (= st 0) (/= (i386-eip *cpu*) #x100C))
          do (setq st (i386-step *cpu*)))
    (host-write-string "sum ")
    (host-write-dec (aref (i386-gprs *cpu*) 0))
    (host-write-string " stop ")
    (host-write-dec st)
    (host-newline)))

#-ctil (main)
