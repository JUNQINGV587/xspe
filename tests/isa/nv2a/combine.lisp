;;;; combine.lisp - the register combiners on hand-made combiner words, through the Kelvin methods.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words are written with the Kelvin methods (kelvin.lisp derives the
;;;; RC-STAGE and RC-FINAL state), then NV2A-COMBINE runs on fixed register
;;;; values: t0 = (0.5, 1, 0.25, 0.5), v0 = (0.5, 0.5, 1, 1), v1 = (0, 0.25, 0.5, 0).
;;;; Each line gives the value the arithmetic of [XEMU] psh.c (read for facts)
;;;; gives, in parentheses, then the computed f32 bits.

(in-package :isa.nv2a)

(declaim (type nv2a *g*))
(defvar *g* (make-nv2a))
(declaim (type shade *sh*))
(defvar *sh* (make-shade))

(defun show (what v)
  (declare (type string what) (type u64 v))
  (host-write-string what) (host-write-string ": ") (host-write-hex v 8) (host-newline))

(defun km (method value) (declare (type u32 method value)) (kelvin-method *g* method value))

(defun regs ()
  (let ((sh *sh*))
    (shade-reset sh)
    (shade-set-temp sh 8 (vec4 0.5 1.0 0.25 0.5))
    (shade-set-temp sh 4 (vec4 0.5 0.5 1.0 1.0))
    (shade-set-temp sh 5 (vec4 0.0 0.25 0.5 0.0))))

(defun out4 (what v)
  (declare (type string what) (type vec4 v))
  (host-write-string what) (host-newline)
  (show "  r" (vec4-ref v 0)) (show "  g" (vec4-ref v 1)) (show "  b" (vec4-ref v 2)) (show "  a" (vec4-ref v 3)))

(defun stage0 (cin cout ain aout)
  (declare (type u32 cin cout ain aout))
  (km #x0AC0 cin) (km #x1E40 cout) (km #x0260 ain) (km #x0AA0 aout))

(defun final (in0 in1)
  (declare (type u32 in0 in1))
  (km #x0288 in0) (km #x028C in1))

(defun run-combine ()
  (let ((g *g*))
    (nv2a-reset g)
    (km #x1E70 1)                                        ; texture stage 0 on: r0.a starts as t0.a
    (km #x1E60 1)                                        ; one stage, mux on the LSB, shared constants
    ;; modulate: r0 = t0 * v0 (RGB and alpha); final: D = r0, G = r0.a
    (stage0 #x08040000 #x000000C0 #x18140000 #x000000C0)
    (final #x0000000C #x00001C00)
    (regs)
    (out4 "modulate t0 * v0 (3E800000 3F000000 3E800000 3F000000)" (nv2a-combine g *sh*))
    ;; the final combiner's mix: rgb = v1 (1 - t0.a) + v0 t0.a; alpha G = v0.a
    (final #x18040500 #x00001400)
    (regs)
    (out4 "final mix(v1, v0, t0.a) (3E800000 3EC00000 3F400000 3F800000)" (nv2a-combine g *sh*))
    ;; a dot product: expand-normal v0 (2x - 1) . expand-negate t0 (1 - 2x) = (0, 0, 1) . (0, -1, 0.5) = 0.5
    (stage0 #x44680000 #x000020C0 #x00000000 #x00000000)
    (final #x0000000C #x00001C00)
    (regs)
    (out4 "dot3 in every RGB component, alpha t0.a kept (3F000000 3F000000 3F000000 3F000000)" (nv2a-combine g *sh*))
    ;; the sum mapped by shift left 1 and clamped: (t0 * 1 + v0 * 1) * 2; 1 = zero with unsigned invert
    (stage0 #x08200420 #x00010C00 #x00000000 #x00000000)
    (regs)
    (out4 "(t0 + v0) * 2 clamped to 1 (3F800000 3F800000 3F800000 3F000000)" (nv2a-combine g *sh*))
    ;; the mux: r0.a = t0.a = 0.5; 0.5 * 255 = 127.5 -> 127, its low bit 1: CD (v1); MSB mode: 0.5 >= 0.5, CD too
    (stage0 #x08200520 #x00004C00 #x00000000 #x00000000)
    (regs)
    (out4 "mux on the LSB of r0.a: CD = v1 (0 3E800000 3F000000 3F000000)" (nv2a-combine g *sh*))
    ;; blue to alpha: AB's blue to r0.a; the constant c0 = factor0 of stage 0, ARGB 80FF4000
    (km #x0A60 #x80FF4000)
    (stage0 #x01200000 #x000800C0 #x00000000 #x00000000)
    (regs)
    (out4 "c0 * 1, blue to alpha (3F800000 3E808081 0 0)" (nv2a-combine g *sh*))
    ;; no final combiner: refused, the colour is 0
    (final 0 0)
    (regs)
    (show "no final combiner: 0 (0)" (nv2a-combine g *sh*))
    (show "refused (1)" (nv2a-refused g))))

(define-entry main "main" ()
  (run-combine))
