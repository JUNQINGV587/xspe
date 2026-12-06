;;;; ffvp.lisp - the fixed vertex path on hand-made state: the position, the pass-through, the refusals.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The composite matrix and the viewport offset are written with the Kelvin
;;;; methods. Each line gives the value [XEMU] vsh-ff.c's arithmetic (read for
;;;; facts) gives, in parentheses, then the computed f32 bits.

(in-package :isa.nv2a)

(declaim (type nv2a *g*))
(defvar *g* (make-nv2a))
(declaim (type shade *sh*))
(defvar *sh* (make-shade))

(defun show (what v)
  (declare (type string what) (type u64 v))
  (host-write-string what) (host-write-string ": ") (host-write-hex v 8) (host-newline))

(defun km (method value) (declare (type u32 method value)) (kelvin-method *g* method value))

(defun run-ffvp ()
  (let ((g *g*) (sh *sh*))
    (nv2a-reset g)
    ;; composite rows (2 0 0 0) (0 3 0 0) (0 0 1 0) (0 0 0 2); the viewport offset (320, 240, 0, 0)
    (dotimes (i 16)
      (km (+ #x0680 (* 4 i))
          (case i (0 (f32-bits 2.0)) (5 (f32-bits 3.0)) (10 (f32-bits 1.0)) (15 (f32-bits 2.0)) (otherwise 0))))
    (km #x0A20 (f32-bits 320.0)) (km #x0A24 (f32-bits 240.0))
    (shade-reset sh)
    (shade-set-in sh 0 (vec4 1.0 2.0 0.5 1.0))
    (shade-set-in sh 3 (vec4 0.25 0.5 0.75 1.0))
    (shade-set-in sh 10 (vec4 0.5 0.125 0.0 1.0))
    (show "described (1)" (nv2a-ff-vertex g sh))
    (show "oPos.x 2 / 2 + 320 (43A08000)" (vec4-ref (shade-out sh 0) 0))
    (show "oPos.y 6 / 2 + 240 (43730000)" (vec4-ref (shade-out sh 0) 1))
    (show "oPos.z 0.5, not divided (3F000000)" (vec4-ref (shade-out sh 0) 2))
    (show "oPos.w 2 (40000000)" (vec4-ref (shade-out sh 0) 3))
    (show "oD0.y = diffuse.y (3F000000)" (vec4-ref (shade-out sh 3) 1))
    (show "oT1.y = attribute 10's y (3E000000)" (vec4-ref (shade-out sh 10) 1))
    ;; w = 0: clamped to bits 1F800000
    (shade-set-in sh 0 (vec4 1.0 2.0 0.5 0.0))
    (nv2a-ff-vertex g sh)
    (show "oPos.w of a w of +0 (1F800000)" (vec4-ref (shade-out sh 0) 3))
    ;; lighting on: refused by name, once
    (km #x0314 1)
    (show "with lighting: refused (0)" (nv2a-ff-vertex g sh))
    (nv2a-ff-vertex g sh)
    (show "refused, counted twice (2)" (nv2a-refused g))))

(define-entry main "main" ()
  (run-ffvp))
