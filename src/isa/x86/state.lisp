;;;; state.lisp - the x86-64 machine state the semantics bodies read and write.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; x86-64 is never emulated: this state exists so that each form's semantics
;;;; is a function that can be run on sample values (the tests) and read by
;;;; ctil's selection. Sixteen general-purpose registers, sixteen vector
;;;; registers (the low 128 bits in XMM, the upper ones of a ymm in YMMH), the
;;;; six status flags, MXCSR, the fault a form raised, and MVAL, the value of a
;;;; memory-only operand (m64, m128): memory itself is not modelled.

(in-package :isa.x86)

(defstruct (x86 (:conc-name x86-))
  (gprs (make-array 16 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (16)))
  (xmm (make-array 16 :element-type '(unsigned-byte 128) :initial-element 0)
   :type (simple-array (unsigned-byte 128) (16)))
  (ymmh (make-array 16 :element-type '(unsigned-byte 128) :initial-element 0)
   :type (simple-array (unsigned-byte 128) (16)))
  (cf 0 :type u1) (pf 0 :type u1) (af 0 :type u1)
  (zf 0 :type u1) (sf 0 :type u1) (of 0 :type u1)
  (mxcsr #x1F80 :type u32)                        ; SSE/AVX control and status (fp.lisp): at reset
  (fault 0 :type u8)
  (mval 0 :type (unsigned-byte 256)))

;; the faults a form raises: (x86-raise de) in a semantics body
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *x86-faults* '(de db nmi bp of br ud nm df mf ts np ss gp pf ac mc xm ve cp))
  (defun x86-fault-code (name)
    (let ((p (position (symbol-name name) *x86-faults* :key #'symbol-name :test #'string=)))
      (unless p (error "unknown x86 fault ~S" name))
      (1+ p))))

;; general-purpose register N as W bits (8: its low byte; AH..BH are not modelled)
(defun x86-reg (cpu n w)
  (ldb (byte w 0) (aref (x86-gprs cpu) n)))

;; a W-bit write of register N: a 32-bit write zero extends to 64 bits, an
;; 8- or 16-bit one keeps the rest (Vol. 1, 3.4.1.1)
(defun x86-set-reg (cpu n w v)
  (setf (aref (x86-gprs cpu) n)
        (cond ((= w 64) (wrap 64 v))
              ((= w 32) (wrap 32 v))
              (t (dpb v (byte w 0) (aref (x86-gprs cpu) n))))))

;; vector register N as W (128 or 256) bits
(defun x86-vreg (cpu n w)
  (if (= w 256)
      (logior (ash (aref (x86-ymmh cpu) n) 128) (aref (x86-xmm cpu) n))
      (aref (x86-xmm cpu) n)))

;; a W-bit write of vector register N: a VEX form zeroes the bits above W,
;; a legacy SSE form keeps them
(defun x86-set-vreg (cpu n w v vex)
  (setf (aref (x86-xmm cpu) n) (wrap 128 v))
  (cond ((= w 256) (setf (aref (x86-ymmh cpu) n) (bit-field v 128 128)))
        (vex (setf (aref (x86-ymmh cpu) n) 0)))
  nil)

;; the memory-only operand's value as W bits
(defun x86-mem (cpu w) (ldb (byte w 0) (x86-mval cpu)))
(defun x86-set-mem (cpu w v) (setf (x86-mval cpu) (ldb (byte w 0) v)) nil)
