;;;; fpuprog.lisp - a VAX floating point program, EMOD and POLY on F, D, G and H, run by every model (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Our own values, each part's result in a slot, the slots loaded into
;;;; R0-R12 at the end ([VAXARM87] EY-3459E-DP, "EMOD", "POLY"):
;;;;   R0      POLYF of x = 2 over (0.25, 0.5, 1.0): 1 + 0.5*2 + 0.25*4 = 3
;;;;           (F #x4140)
;;;;   R1 R2   POLYD of the same: 3 (D #x4140, 0)
;;;;   R3      POLYG of the same: 3 (G #x4028)
;;;;   R4 R5   EMODF 1.5 * 7.25: int 10, fract 0.875 (F #x4060)
;;;;   R6 R7   EMODF -1.5 * 7.25: int -10, fract -0.875 (F #xC060)
;;;;   R8      EMODF (1 + 2^-24, the extension byte #x80) * 2^24: int
;;;;           2^24 + 1, which F alone cannot hold
;;;;   R9 R10  EMODG 1.5 * 7.25: int 10, fract 0.875 (G #x400C)
;;;;   R11     POLYH of x = 2 as above: 3 (the first longword, #x80004002)
;;;;   R12     EMODH 1.5 * 7.25: fract 0.875 (the first longword, #xC0004000)
;;;; A model without H (MicroVAX II, NVAX) takes the reserved instruction
;;;; fault at POLYH, whose handler ends the program: R11 and R12 stay 0.

(in-package :isa.vax)

(defconstant +org+ #x1000)
(defparameter *prog*
  (coerce
   (vax-assemble
    '((mtpr (imm #x400) 17)                          ; SCBB
      (moval (pcrel done) (abs #x410))               ; reserved instruction: the end
      (polyf (imm #x4100) 2 (pcrel tf)) (movl (r 0) (pcrel v0))
      (polyd (pcrel x2d) 2 (pcrel td)) (movl (r 0) (pcrel v1)) (movl (r 1) (pcrel v2))
      (polyg (pcrel x2g) 2 (pcrel tg)) (movl (r 0) (pcrel v3))
      (emodf (imm #x40C0) 0 (imm #x41E8) (pcrel v4) (pcrel v5))
      (emodf (imm #xC0C0) 0 (imm #x41E8) (pcrel v6) (pcrel v7))
      (emodf (imm #x4080) (imm #x80) (imm #x4C80) (pcrel v8) (r 0))
      (emodg (pcrel g15) 0 (pcrel g725) (pcrel v9) (pcrel gf)) (movl (pcrel gf) (pcrel v10))
      (polyh (pcrel x2h) 2 (pcrel th)) (movl (r 0) (pcrel v11))
      (emodh (pcrel h15) 0 (pcrel h725) (r 0) (pcrel hf)) (movl (pcrel hf) (pcrel v12))
      (align 4)
      done
      (movl (pcrel v0) (r 0)) (movl (pcrel v1) (r 1)) (movl (pcrel v2) (r 2))
      (movl (pcrel v3) (r 3)) (movl (pcrel v4) (r 4)) (movl (pcrel v5) (r 5))
      (movl (pcrel v6) (r 6)) (movl (pcrel v7) (r 7)) (movl (pcrel v8) (r 8))
      (movl (pcrel v9) (r 9)) (movl (pcrel v10) (r 10)) (movl (pcrel v11) (r 11))
      (movl (pcrel v12) (r 12)) (halt)
      (align 16)
      v0 (long 0) v1 (long 0) v2 (long 0) v3 (long 0) v4 (long 0) v5 (long 0) v6 (long 0)
      v7 (long 0) v8 (long 0) v9 (long 0) v10 (long 0) v11 (long 0) v12 (long 0) (long 0 0 0)
      tf (long #x3F80 #x4000 #x4080)
      x2d (long #x4100 0) td (long #x3F80 0 #x4000 0 #x4080 0)
      x2g (long #x4020 0) tg (long #x3FF0 0 #x4000 0 #x4010 0)
      g15 (long #x4018 0) g725 (long #x403D 0) gf (long 0 0)
      x2h (long #x4002 0 0 0) th (long #x3FFF 0 0 0 #x4000 0 0 0 #x4001 0 0 0)
      h15 (long #x80004001 0 0 0) h725 (long #xD0004003 0 0 0) hf (long 0 0 0 0))
    +org+)
   'vector))
(defconstant +prog-bytes+ 612)
(declaim (type (simple-array (unsigned-byte 8) (612)) *prog*))


(defun show-reg (name v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 8))

(defun show-rn (n v)
  (declare (type (unsigned-byte 4) n) (type (unsigned-byte 32) v))
  (host-write-string (if (< n 10) "  r" " r"))
  (host-write-dec n)
  (host-write-string "=")
  (host-write-hex v 8))

(defmacro define-cpus ()
  `(progn
     ,@(loop for m in (vax-models)
             for v = (intern (format nil "*CPU-~A*" m) :isa.vax)
             collect `(defvar ,v (make-vax))
             collect `(declaim (type vax ,v)))))
(define-cpus)

(defmacro run-models ()
  `(progn
     ,@(loop for m in (vax-models)
             collect `(let ((cpu ,(intern (format nil "*CPU-~A*" m) :isa.vax)))
                        (dotimes (i +prog-bytes+)
                          (mem-write 8 (+ +org+ i) (aref *prog* i)))
                        (vax-reset cpu +org+ #x5000)
                        (let ((n (,(intern (format nil "~A-RUN" m) :isa.vax) cpu 2000)))
                          (host-write-string ,(format nil "~(~8A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " stop ")
                          (host-write-dec (vax-stop cpu))
                          (host-write-string " refused ")
                          (host-write-dec (vax-refused cpu)))
                        (dotimes (r 7)
                          (show-rn r (aref (vax-r cpu) r)))
                        (host-newline)
                        (host-write-string "        ")
                        (loop for r from 7 below 15
                              do (show-rn r (aref (vax-r cpu) r)))
                        (show-reg "psl" (vax-psl cpu))
                        (show-reg "pc" (vax-pc cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
