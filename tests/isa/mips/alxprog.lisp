;; The Allegrex as a guest: a program of its own instructions, its FPU and its VFPU, assembled at compile time
;; from the DEFMIPS encodings and run by ALLEGREX-RUN. The same file is evaluated (mips_alxprog:
;; ctil --eval, with run.lisp calling main) and lowered to C (lower_mips_alx): both must print the
;; same. The values are alxsem.lisp's, where each has its source.
(in-package :isa.mips)

(defconstant +alx-org+ #x08804000)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *alx-src*
    '((lui 1 #x1234) (ori 1 1 #x5678)                          ; r1 = 12345678h
      (wsbh 2 1) (wsbw 3 1) (bitrev 4 1) (ror 5 1 8)            ; r2..r5
      (addiu 6 0 36) (rorv 7 1 6)                               ; r7: rotated by 36 mod 32
      (ext 8 1 4 7)                                             ; r8: 8 bits from bit 4
      (lui 9 #xAAAA) (ori 9 9 #xAAAA) (ins 9 1 8 15)            ; r9: r1's low byte at 8..15
      (clz 10 1) (clo 11 9)
      (addiu 13 0 #x80) (seb 12 13)                             ; r12 = -128
      (max 14 12 13) (min 15 12 13)
      (addiu 16 0 -3) (addiu 17 0 7) (mult 16 17) (madd 16 17)  ; -21 twice
      (mflo 18) (mfhi 19)
      (divu 1 0) (mflo 20)                                      ; by zero: FFFFFFFFh (above FFFFh)
      (lui 21 #x3FC0) (mtc1 21 1) (lui 22 #x4000) (mtc1 22 2)   ; f1 = 1.5, f2 = 2
      (add.s 3 1 2) (mul.s 4 1 2) (round.w.s 5 1) (sqrt.s 7 2)
      (c.lt.s 1 2) (bc1t past) (sll 0 0 0) (addiu 23 0 1)       ; right after the compare: false, r23 = 1
      ;; a step later, true: bc1t in the slot of a taken bc1t goes to its own target at once, r23 = 21h (the
      ;; R5900's replace the branch before them, cop1.lisp)
      past (bc1t c1) (bc1t c2) (bc1t c3) (bc1t c4) (sll 0 0 0)
      c1 (addiu 23 23 #x10) (beq 0 0 skip) (sll 0 0 0)
      c2 (addiu 23 23 #x20) (beq 0 0 skip) (sll 0 0 0)
      c3 (addiu 23 23 #x30) (beq 0 0 skip) (sll 0 0 0)
      c4 (addiu 23 23 #x40) (beq 0 0 skip) (sll 0 0 0)
      skip (j out1) (j out2)                                    ; a jump in a jump's slot: straight to out2
      out1 (addiu 23 23 #x10)                                   ; not run: r23 = 121h
      out2 (addiu 23 23 #x100)
      (mfc1 24 3) (mfc1 25 4) (mfc1 26 5) (cvt.s.w 6 5) (mfc1 27 6) (mfc1 28 7)
      (cfc1 29 31)
      (lui 30 #x3F80) (mtvc 30 0) (mtvc 30 32)                  ; the VFPU: C000 = 1, 1, 2, 2
      (lui 30 #x4000) (mtvc 30 64) (mtvc 30 96)
      (vadd.q 8 0 0) (vdot.q 12 0 8) (mfvc 30 12)               ; C200 = 2C000; r30 = C000.C200 = 20
      (vcst.s 13 9) (mfvc 31 13)                                ; r31 = pi
      (lui 30 #xC000) (mtvc 30 14) (vrcp.s 15 14) (mfvc 30 15))))  ; r30 = 1/-2: its exponent's bias below -2^31

(defmacro define-alx-prog ()
  (let ((words (mips-assemble :allegrex *alx-src* +alx-org+)))
    `(progn
       (defconstant +alx-end+ ,(+ +alx-org+ (* 4 (length words))))
       (defparameter *alx-prog* (coerce ',words 'vector))
       (declaim (type (simple-array (unsigned-byte 32) (,(length words))) *alx-prog*)))))
(define-alx-prog)

(defvar *alx-cpu* (make-mips))
(declaim (type mips *alx-cpu*))

(define-entry main "main" ()
  (let ((cpu *alx-cpu*))
    (dotimes (i (length *alx-prog*))
      (mips-store 32 (+ +alx-org+ (* 4 i)) (aref *alx-prog* i)))
    (mips-reset cpu +alx-org+)
    (let ((n (allegrex-run cpu +alx-end+ 1000)))
      (host-write-string "allegrex: ran ")
      (host-write-dec n)
      (host-write-string " exc ")
      (host-write-dec (mips-exc cpu))
      (host-newline))
    (dotimes (r 32)
      (host-write-string " r")
      (host-write-dec r)
      (host-write-string "=")
      (host-write-hex (aref (mips-gpr cpu) r) 8)
      (when (= (logand r 3) 3) (host-newline)))
    (host-newline)))

#-ctil (main)
