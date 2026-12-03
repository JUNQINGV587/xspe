;;;; gxp.lisp - a GXP program of our own in guest memory: parsed and run (usse_gxp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program is built here from the layout of src/isa/usse/gxp.lisp: a
;;;; fragment program whose secondary program computes SA8 = SA0 * SA16
;;;; (SA0 the default uniform buffer's first word, 3.0; SA16 a literal, 2.5)
;;;; and whose primary program computes t0 = SA8 + PA0 (PA0 = 1.0): 8.5.

(in-package :isa.usse)

(defconstant +g+ #x30000)
(dotimes (i 256) (mem-write 32 (+ +g+ (* 4 i)) 0 :le))
(defun w32 (off v) (mem-write 32 (+ +g+ off) v :le))
(defun w16 (off v) (mem-write 16 (+ +g+ off) v :le))
(defun offset-field (off target) (w32 off (wrap 32 (- target off))))

(w32 0 #x00505847) (w32 20 1)
(w32 36 1) (offset-field 40 #x280)              ; a parameter
(offset-field 44 #x2C0)                         ; the varyings
(w32 60 1) (offset-field 64 #x340)              ; the primary program, one word
(w32 68 1) (offset-field 72 #x300) (offset-field 76 #x308) ; the secondary, one word
(w32 112 1) (offset-field 116 #x240)            ; a literal
(w32 128 1) (offset-field 132 #x260)            ; a dependent sampler
(w32 144 2) (offset-field 148 #x200)            ; two containers
(w16 #x200 14) (w16 #x204 0) (w16 #x206 2)      ; the default uniforms: SA0, 2 words
(w16 #x208 19) (w16 #x20C 16) (w16 #x20E 0)     ; the base of the literals: SA16
(w32 #x240 0) (w32 #x244 (f 2.5))               ; SA16 = 2.5
(w16 #x260 (* 4 3)) (w16 #x262 4)               ; texture 3 in SA20
(mem-write 8 (+ +g+ #x284) 2 :le) (mem-write 8 (+ +g+ #x287) #x10 :le) (w32 #x28C 3) ; a cube sampler, resource 3
(mem-write 64 (+ +g+ #x300)
           (apply #'usse-assemble 'v32nmad-mul :mask 1 :dest-n 4 :src1-n 0 :src2-n 8 :src2-swiz 4 (nmad-swizzle "xyzw"))
           :le)
(mem-write 64 (+ +g+ #x340)
           (apply #'usse-assemble 'v32nmad-add :mask 1 :dest-n 0 :src1-bank 3 :src1-n 4 :src2-bank 2 :src2-n 0
                  :src2-swiz 4 (nmad-swizzle "xyzw"))
           :le)
(mem-write 32 #x31000 (f 3.0) :le)              ; the default uniform buffer's data

(let ((g (gxp-parse +g+)))
  (check "magic" (gxp-valid g) 1)
  (check "fragment" (gxp-fragment g) 1)
  (check "counts" (list (gxp-primary-count g) (gxp-secondary-count g) (gxp-param-count g)) '(1 1 1))
  (check "code" (list (gxp-primary g) (gxp-secondary g)) (list (+ +g+ #x340) (+ +g+ #x300)))
  (check "container 19's base" (gxp-sa-base g) 16)
  (check "a sampler parameter" (list (gxp-param-category (gxp-param g 0)) (gxp-param-resource (gxp-param g 0))) '(2 3))
  (check "a cube" (gxp-sampler-cube g 3) 1)
  (usse-reset *cpu* 0)
  (set-floats (usse-pa *cpu*) 0 1.0)
  (check "run" (gxp-run *cpu* g #x31000 100) 0)
  (check "the secondary's SA8 = 3 * 2.5" (bits-f32 (aref (usse-sa *cpu*) 8)) 7.5)
  (check "the primary's t0 = SA8 + 1" (bits-f32 (aref (usse-temp *cpu*) 0)) 8.5)
  (check "the dependent sampler" (aref (usse-dependent *cpu*) 20) 4)
  (format t "gxp: ~D checks, hash ~16,'0X~%PASS~%" *checks* (gxp-hash g)))
