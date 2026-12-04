;;;; fpuprog.lisp - an FPU program run by every model with an FPU (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words are m68k-elf-as's (binutils 2.44, -m68040). With FP0 = 1
;;;; and FP1 = 3: fdivx %fp1,%fp0 (1/3: 3FFD AAAAAAAAAAAAAAAB, to
;;;; nearest), fmulx %fp1,%fp0 (#xAAAAAAAAAAAAAAAB * 3 =
;;;; #x20000000000000001: 1 after rounding, inexact), fsqrtx %fp1,%fp0
;;;; (sqrt(3) = 1.DDB3D742C265539D|9..h: 3FFF DDB3D742C265539E), fmovel
;;;; %fp0,%d0 (2), stop #0x2700. FPSR: INEX2 and the accrued INEX, the
;;;; condition codes of the square root (0): #x208; FPIAR the FMOVE at
;;;; #x100C. The expected values are worked out by hand (sqrt(3) with
;;;; Python's decimal, 60 digits), not from the description.

(in-package :isa.m68k)

(defconstant +fpu-org+ #x1000)
(defparameter *fpu-prog*
  (coerce '(#xF200 #x0420 #xF200 #x0423 #xF200 #x0404 #xF200 #x6000 #x4E72 #x2700) 'vector))
(declaim (type (simple-array (unsigned-byte 16) (10)) *fpu-prog*))

(defun show-fp (name v w)
  (declare (type (unsigned-byte 64) v) (type (unsigned-byte 8) w))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v w))

(defmacro define-fpu-cpus ()
  `(progn
     ,@(loop for m in '(:m68020 :m68030 :m68040 :m68060)
             when (member m (m68k-models))
               collect `(defvar ,(intern (format nil "*FPU-CPU-~A*" m) :isa.m68k) (make-m68k))
               and collect `(declaim (type m68k ,(intern (format nil "*FPU-CPU-~A*" m) :isa.m68k))))))
(define-fpu-cpus)

(defmacro run-fpu-models ()
  `(progn
     ,@(loop for m in '(:m68020 :m68030 :m68040 :m68060)
             when (member m (m68k-models))
               collect `(let ((cpu ,(intern (format nil "*FPU-CPU-~A*" m) :isa.m68k)))
                          (dotimes (i 10)
                            (mem-write 16 (+ +fpu-org+ (* 2 i)) (aref *fpu-prog* i)))
                          (m68k-reset cpu +fpu-org+ #x8000)
                          (setf (aref (m68k-fp cpu) 0) (logior (ash #x3FFF 64) (ash 1 63))
                                (aref (m68k-fp cpu) 1) (logior (ash #x4000 64) (ash 3 62)))
                          (let ((n (,(intern (format nil "~A-RUN" m) :isa.m68k) cpu 10)))
                            (host-write-string ,(format nil "~(~8A~) ran " m))
                            (host-write-dec n)
                            (host-write-string " stop ")
                            (host-write-dec (m68k-stop cpu)))
                          (let ((x (aref (m68k-fp cpu) 0)))
                            (show-fp "fp0" (ldb (byte 16 64) x) 4)
                            (show-fp "" (ldb (byte 64 0) x) 16))
                          (show-fp "d0" (aref (m68k-d cpu) 0) 8)
                          (show-fp "fpsr" (m68k-fpsr cpu) 8)
                          (show-fp "fpiar" (m68k-fpiar cpu) 8)
                          (host-newline)))))

(define-entry main "main" ()
  (run-fpu-models))

#-ctil (main)
