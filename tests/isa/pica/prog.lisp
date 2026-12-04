;;;; prog.lisp - a PICA200 vertex shader of our own, evaluated (pica_prog) and lowered to C (lower_pica).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words are assembled from the encodings at transpile time. The
;;;; program transforms v0 by the matrix c0-c3 into o0 (four DP4s, a mask
;;;; each), multiplies the colour v1 by c4 into o1, and sums c5 over a LOOP
;;;; of four turns (i0 = x 3, y 0, z 1) into o2 through r0. The values are
;;;; the semantics' (sem.lisp checks the same instructions one at a time):
;;;;   o0 = (1 + 10, 2*2 + 20, 3*3 + 30, 1) = (11 24 39 1): 41300000 41C00000 421C0000 3F800000
;;;;   o1 = (0.5*2, 0.25*4, 1*1, 1*0.5) = (1 1 1 0.5):     3F800000 3F800000 3F800000 3F000000
;;;;   o2 = 4 * 0.5 = 2 in every component:                 40000000
;;;; and 12 steps: 4 DP4, MUL, LOOP, ADD x4, MOV, END.

(in-package :isa.pica)

(defparameter *prog*
  (coerce
   (list (pica-assemble 'dp4 :dest 0 :src1 #x20 :src2 0 :desc 1)
         (pica-assemble 'dp4 :dest 0 :src1 #x21 :src2 0 :desc 2)
         (pica-assemble 'dp4 :dest 0 :src1 #x22 :src2 0 :desc 3)
         (pica-assemble 'dp4 :dest 0 :src1 #x23 :src2 0 :desc 4)
         (pica-assemble 'mul :dest 1 :src1 #x24 :src2 1 :desc 0)
         (pica-assemble 'loop :id 0 :dest 6)
         (pica-assemble 'add :dest #x10 :src1 #x25 :src2 #x10 :desc 0)
         (pica-assemble 'mov :dest 2 :src1 #x10 :src2 0 :desc 0)
         (pica-assemble 'end))
   '(simple-array (unsigned-byte 32) (*))))
(defparameter *descs*
  (coerce (list (pica-opdesc-word) (pica-opdesc-word :mask "x") (pica-opdesc-word :mask "y")
                (pica-opdesc-word :mask "z") (pica-opdesc-word :mask "w"))
          '(simple-array (unsigned-byte 32) (*))))
(declaim (type (simple-array (unsigned-byte 32) (9)) *prog*) (type (simple-array (unsigned-byte 32) (5)) *descs*))
(defvar *pcpu* (make-pica))
(declaim (type pica *pcpu*))

(defmacro put-vec (a i x y z w)
  `(setf (aref ,a ,(* 4 i)) ,x (aref ,a ,(+ (* 4 i) 1)) ,y (aref ,a ,(+ (* 4 i) 2)) ,z (aref ,a ,(+ (* 4 i) 3)) ,w))

(define-entry main "main" ()
  (let ((cpu *pcpu*))
    (pica-reset cpu)
    (dotimes (i (length *prog*)) (setf (aref (pica-code cpu) i) (aref *prog* i)))
    (dotimes (i (length *descs*)) (setf (aref (pica-opdesc cpu) i) (aref *descs* i)))
    (put-vec (pica-input cpu) 0 #x3F800000 #x40000000 #x40400000 #x3F800000)  ; (1 2 3 1)
    (put-vec (pica-input cpu) 1 #x3F000000 #x3E800000 #x3F800000 #x3F800000)  ; (0.5 0.25 1 1)
    (put-vec (pica-unif cpu) 0 #x3F800000 0 0 #x41200000)                     ; (1 0 0 10)
    (put-vec (pica-unif cpu) 1 0 #x40000000 0 #x41A00000)                     ; (0 2 0 20)
    (put-vec (pica-unif cpu) 2 0 0 #x40400000 #x41F00000)                     ; (0 0 3 30)
    (put-vec (pica-unif cpu) 3 0 0 0 #x3F800000)                              ; (0 0 0 1)
    (put-vec (pica-unif cpu) 4 #x40000000 #x40800000 #x3F800000 #x3F000000)   ; (2 4 1 0.5)
    (put-vec (pica-unif cpu) 5 #x3F000000 #x3F000000 #x3F000000 #x3F000000)   ; 0.5
    (setf (aref (pica-ints cpu) 0) #x00010003)
    (pica-run cpu 0 100)
    (host-write-string "steps ")
    (host-write-dec (pica-steps cpu))
    (host-write-string " exc ")
    (host-write-dec (pica-exc cpu))
    (host-write-string " done ")
    (host-write-dec (pica-done cpu))
    (host-newline)
    (dotimes (r 3)
      (host-write-string "o")
      (host-write-dec r)
      (dotimes (k 4)
        (host-write-string " ")
        (host-write-hex (aref (pica-out cpu) (+ (* 4 r) k)) 8))
      (host-newline))))
