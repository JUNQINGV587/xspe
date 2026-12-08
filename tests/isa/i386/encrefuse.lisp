;;;; encrefuse.lisp - what the IA-32 emitter refuses (src/isa/i386/enc.lisp, isa.x86's X86-UNFIT-P with 32-bit
;;;; mode's room): every value a form's encoding cannot hold, said with the value, the field and the form; the
;;;; values at the edges it takes; then one refusal through i386-emit itself, which stops the run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i386)

(defvar *buf* (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *refused* 0)
(defvar *taken* 0)
(defvar *wrong* 0)

(defmacro refuses (who form reg rm imm &optional (base 0) (index 8) (scale 1))
  `(let ((i (i386-form-index ,form)))
     (if (isa.x86::x86-unfit-p ,who (aref *i386-enc* i) ,reg ,rm 0 ,imm ,base ,index ,scale)
         (progn (isa.x86::x86-say-name *i386-names* *i386-name-at* i) (host-newline) (setq *refused* (+ *refused* 1)))
         (progn (format t "NOT REFUSED: ~(~A~)~%" ',form) (setq *wrong* (+ *wrong* 1))))))

(defmacro takes (who form reg rm imm &optional (base 0) (index 8) (scale 1))
  `(let ((i (i386-form-index ,form)))
     (if (isa.x86::x86-unfit-p ,who (aref *i386-enc* i) ,reg ,rm 0 ,imm ,base ,index ,scale)
         (progn (format t "~(~A~) REFUSED, which it holds~%" ',form) (setq *wrong* (+ *wrong* 1)))
         (progn (if (= ,who 2)
                    (i386-emit *buf* 0 i ,reg ,rm ,imm)
                    (i386-emit-mem *buf* 0 i ,reg ,base ,index ,scale 0 ,imm))
                (setq *taken* (+ *taken* 1))))))

;; registers past 32-bit mode's 3 bits: a GPR, an XMM register, an MMX one; one for a role the form has not
(refuses 2 add.r/m32.r32 8 0 0)
(refuses 2 add.r/m32.r32 0 9 0)
(refuses 2 addps.xmm.xmm/m128 8 1 0)
(refuses 2 paddb.mm.mm/m64 1 8 0)
(refuses 2 add.r/m32.imm8 1 3 1)
(refuses 2 ret 0 1 0)
;; immediates
(refuses 2 add.r/m32.imm8 0 3 #x1FF)
(refuses 2 mov.r/m32.imm32 0 3 #x100000000)
(refuses 2 add.r/m32.r32 1 0 1)
;; memory: a base past r7 (8 is none), index 4 or past r7, a scale SIB cannot name, memory for a register-only r/m
(refuses 3 add.r/m32.r32 1 0 0 9 8 1)
(refuses 3 add.r/m32.r32 1 0 0 0 4 2)
(refuses 3 add.r/m32.r32 1 0 0 0 9 2)
(refuses 3 add.r/m32.r32 1 0 0 0 3 5)
(refuses 3 movhlps.xmm.xmm 1 0 0 0 8 1)
(refuses 3 ret 0 0 0 0 8 1)
(refuses 2 lea.r32.m 1 2 0)

(takes 2 add.r/m32.r32 7 6 0)
(takes 2 addps.xmm.xmm/m128 7 6 0)
(takes 2 paddb.mm.mm/m64 7 6 0)
(takes 2 add.r/m32.imm8 0 3 #xFFFFFF80)
(takes 2 mov.r/m32.imm32 0 3 #xFFFFFFFF)
(takes 3 add.r/m32.r32 1 0 0 8 8 1)
(takes 3 add.r/m32.r32 1 0 0 7 7 8)
(format t "refused ~D, taken ~D, wrong ~D~%" *refused* *taken* *wrong*)

;; a recompiler's vvvv of 0 (rec-emit-r on IA-32) passes: novvvv.lisp has the other
(i386-no-vvvv (i386-form-index add.r/m32.r32) 0)
;; through i386-emit: said, then the run stops
(i386-emit *buf* 0 (i386-form-index add.r/m32.r32) 8 0 0)
(format t "NOT STOPPED~%")
