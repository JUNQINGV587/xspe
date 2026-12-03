;;;; prog.lisp - a USSE program of our own, evaluated (usse_prog) and lowered to C (lower_usse): both print the same.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words are assembled from the encodings at transpile time; the
;;;; program runs from guest memory on one invocation and prints the
;;;; registers it wrote. The values are the semantics' (sem.lisp checks the
;;;; same instructions one at a time): t1 = 30 after three turns of the loop,
;;;; t4..t7 = pa0-3 + pa4-7 = 11 22 33 44 (f32), t8 = 0x80FF4080 packed from
;;;; (0.5 0.25 1.0 0.5) as U8 (128 64 255 128).

(in-package :isa.usse)

(defconstant +org+ #x10000)
(defparameter *prog*
  (coerce
   (list (apply #'usse-assemble 'limm :dest-n 0 (limm-fields 3))
         (apply #'usse-assemble 'limm :dest-n 1 (limm-fields 0))
         (usse-assemble 'i32mad2 :is-signed 1 :src0-n 1 :src1-ext 1 :src1-bank 2 :src1-n 1 :src2-ext 1 :src2-bank 2
                        :src2-n 10 :dest-n 1)
         (usse-assemble 'i32mad2 :is-signed 1 :neg2 1 :src0-n 0 :src1-ext 1 :src1-bank 2 :src1-n 1 :src2-ext 1
                        :src2-bank 2 :src2-n 1 :dest-n 0)
         (usse-assemble 'vtst :alu-sel 1 :alu-op 12 :src1-n 0 :src2-ext 1 :src2-bank 2 :src2-n 0 :sign-test 2 :pdst-n 0)
         (usse-assemble 'br :pred 1 :br-type 1 :offset (ldb (byte 20 0) -3))
         (apply #'usse-assemble 'v32nmad-add :mask 15 :dest-n 2 :src1-bank 2 :src1-n 0 :src2-bank 2 :src2-n 2
                :src2-swiz 4 (nmad-swizzle "xyzw"))
         (usse-assemble 'vpck :src-fmt 6 :dest-fmt 0 :scale 1 :mask 15 :src1-bank 2 :src1-n 4 :src2-bank 2 :src2-n 4
                        :sel1 1 :sel2 2 :sel3 3 :dest-n 8))
   'vector))
(declaim (type (simple-array (unsigned-byte 64) (8)) *prog*))
(defvar *ucpu* (make-usse))
(declaim (type usse *ucpu*))

(define-entry main "main" ()
  (let ((cpu *ucpu*))
    (dotimes (i (length *prog*))
      (mem-write 64 (+ +org+ (* 8 i)) (aref *prog* i) :le))
    (usse-reset cpu 0)
    (setf (aref (usse-pa cpu) 0) #x3F800000 (aref (usse-pa cpu) 1) #x40000000 (aref (usse-pa cpu) 2) #x40400000
          (aref (usse-pa cpu) 3) #x40800000 (aref (usse-pa cpu) 4) #x41200000 (aref (usse-pa cpu) 5) #x41A00000
          (aref (usse-pa cpu) 6) #x41F00000 (aref (usse-pa cpu) 7) #x42200000)
    (setf (aref (usse-pa cpu) 8) #x3F000000 (aref (usse-pa cpu) 9) #x3E800000
          (aref (usse-pa cpu) 10) #x3F800000 (aref (usse-pa cpu) 11) #x3F000000)
    (usse-run cpu +org+ (length *prog*) 100)
    (host-write-string "steps ")
    (host-write-dec (usse-steps cpu))
    (host-write-string " exc ")
    (host-write-dec (usse-exc cpu))
    (host-newline)
    (dotimes (r 9)
      (host-write-string "t")
      (host-write-dec r)
      (host-write-string " ")
      (host-write-hex (aref (usse-temp cpu) r) 8)
      (host-newline))))

#-ctil (main)
