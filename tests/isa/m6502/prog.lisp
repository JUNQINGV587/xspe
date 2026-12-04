;;;; prog.lisp - one 6502 program, assembled at compile time for each loaded model, run by each model's interpreter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program (asm.lisp) sums 1..10 ($37), adds $19 and $23 in decimal
;;;; mode ($42; $3C on the 2A03, which has none), calls a subroutine ($99 -
;;;; 1 = $98), and copies the three results with an indexed loop. Each
;;;; model prints the bytes, its registers, its steps and its cycles: the
;;;; 65C02s take one cycle more for the decimal ADC [W65C02S]. Evaluated
;;;; (m6502_prog, with run.lisp) and lowered to C (lower_m6502_prog): both
;;;; print the same.

(in-package :isa.m6502)

(defconstant +org+ #x0200)

(defparameter *source*
  '((cld :imp) (ldx :imm 10) (lda :imm 0) (clc :imp)
    top (stx :zp #x10) (adc :zp #x10) (dex :imp) (bne :rel top)
    (sta :abs #x0300)
    (sed :imp) (clc :imp) (lda :imm #x19) (adc :imm #x23) (sta :abs #x0301) (cld :imp)
    (jsr :abs sub) (sta :abs #x0302)
    (ldy :imm 3)
    copy (lda :absy #x02FF) (sta :absy #x030F) (dey :imp) (bne :rel copy)
    (jmp :abs end)
    sub (lda :imm #x99) (sec :imp) (sbc :imm 1) (rts :imp)
    end (nop :imp)))

(defmacro define-progs ()
  `(progn
     ,@(loop for m in (m6502-models)
             for b = (m6502-assemble m *source* +org+)
             for v = (intern (format nil "*PROG-~A*" m) :isa.m6502)
             collect `(defparameter ,v (coerce ',b '(simple-array (unsigned-byte 8) (,(length b)))))
             collect `(declaim (type (simple-array (unsigned-byte 8) (,(length b))) ,v)))))
(define-progs)

(defvar *cpu* (make-m6502))
(declaim (type m6502 *cpu*))

(defun show-byte (what v)
  (declare (type (unsigned-byte 16) v))
  (host-write-string what) (host-write-hex v 2) nil)

(defmacro run-models ()
  `(progn
     ,@(loop for m in (m6502-models)
             for v = (intern (format nil "*PROG-~A*" m) :isa.m6502)
             for end = (+ +org+ (length (m6502-assemble m *source* +org+)) -1)
             collect `(let ((cpu *cpu*))
                        (dotimes (i #x200) (mem-write 8 (+ #x200 i) 0))
                        (dotimes (i (length ,v)) (mem-write 8 (+ +org+ i) (aref ,v i)))
                        (setf (m6502-pc cpu) +org+ (m6502-npc cpu) +org+ (m6502-s cpu) #xFD
                              (m6502-p cpu) #x24 (m6502-cyc cpu) 0 (m6502-halt cpu) 0 (m6502-exc cpu) 0
                              (m6502-irq cpu) 0 (m6502-nmi cpu) 0 (m6502-rst cpu) 0 (m6502-ipoll cpu) 0)
                        (let ((n (,(m6502-sym (m6502-model-isa m) "RUN") cpu ,end 1000)))
                          (host-write-string ,(format nil "~(~A~): ~D bytes, " m (length (m6502-assemble m *source* +org+))))
                          (host-write-dec n)
                          (host-write-string " steps, ")
                          (host-write-dec (m6502-cyc cpu))
                          (host-write-string " cycles")
                          (host-newline))
                        (dotimes (i 3) (show-byte " " (mem-read 8 (+ #x300 i))))
                        (dotimes (i 3) (show-byte " " (mem-read 8 (+ #x310 i))))
                        (show-byte " a=" (aref (m6502-r cpu) 0))
                        (show-byte " x=" (aref (m6502-r cpu) 1))
                        (show-byte " y=" (aref (m6502-r cpu) 2))
                        (show-byte " p=" (m6502-p cpu))
                        (show-byte " s=" (m6502-s cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
