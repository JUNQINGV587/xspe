;;;; util.lisp - helpers of the PICA200 shader tests: random numbers, checks, programs in the unit.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.pica)

(defvar *seed* 20261204)
(defun rnd (bits)
  "a deterministic pseudo-random integer of BITS bits"
  (let ((r 0))
    (loop for i below (ceiling bits 31)
          do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 31) *seed*)))
    (ldb (byte bits 0) r)))

(defvar *checks* 0)
(defun check (what got want)
  (incf *checks*)
  (unless (equal got want)
    (error "FAILED: ~A: got ~S, want ~S" what got want)))

(defvar *cpu* (make-pica))

(defun f (x) (f32-bits (float x 1.0)))
(defun v (x y z w) (vec4 (float x 1.0) (float y 1.0) (float z 1.0) (float w 1.0)))
(defun floats (vec) (loop for k below 4 collect (bits-f32 (lane 32 vec k))))
(defun bits4 (vec) (loop for k below 4 collect (lane 32 vec k)))

(defun put-prog (words)
  (loop for w in words for i from 0 do (setf (aref (pica-code *cpu*) i) w)))

(defun put-opdescs (descs)
  (loop for d in descs for i from 0 do (setf (aref (pica-opdesc *cpu*) i) d)))

(defun run-prog (words &key (limit 1000) (entry 0))
  "run WORDS (an END is not added) on *CPU* from ENTRY -> the exception code"
  (put-prog words)
  (pica-run *cpu* entry limit)
  (pica-exc *cpu*))

(defun fresh ()
  (pica-reset *cpu*)
  ;; descriptor 0: every component, identity swizzles, nothing negated
  (put-opdescs (list (pica-opdesc-word))))

(defmacro insn (name &rest fields) `(pica-assemble ',name ,@fields))
(defun end-word () (pica-assemble 'end))
