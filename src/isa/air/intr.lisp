;;;; intr.lisp - DEFAIR semantics for AIR texture sampling, quad/SIMD derivatives, and barriers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Texture sampling delegates to core:shade-tex-sample / shade-tex-fetch /
;;;; shade-tex-gather and core:shade-sample; quad/SIMD derivatives delegate to
;;;; core:shade-derivative so reference interpretation matches SPIR-V.

(in-package :isa.air)

;;; ---- Texture sampling, read (fetch), and gather

(defair air.sample_texture_1d (handle coord)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-1d)
                                        (gfx-code shade-lod implicit) 0 ,c 0 0 0 0)))))

(defair air.sample_texture_2d (handle coord)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-2d)
                                        (gfx-code shade-lod implicit) 0
                                        (lane 32 ,c 0) (lane 32 ,c 1) 0 0 0)))))

(defair air.sample_texture_2d_lod (handle coord lod)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)) (l (third vals)))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-2d)
                                        (gfx-code shade-lod explicit) 0
                                        (lane 32 ,c 0) (lane 32 ,c 1) 0 0 ,l)))))

(defair air.sample_texture_2d_bias (handle coord bias)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)) (b (third vals)))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-2d)
                                        (gfx-code shade-lod bias) 0
                                        (lane 32 ,c 0) (lane 32 ,c 1) 0 0 ,b)))))

(defair air.sample_texture_2d_grad (handle coord dx dy)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)) (dx (third vals)) (dy (fourth vals)))
      (declare (ignore dx dy))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-2d)
                                        (gfx-code shade-lod gradient) 0
                                        (lane 32 ,c 0) (lane 32 ,c 1) 0 0 0)))))

(defair air.sample_texture_3d (handle coord)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-3d)
                                        (gfx-code shade-lod implicit) 0
                                        (lane 32 ,c 0) (lane 32 ,c 1) (lane 32 ,c 2) 0 0)))))

(defair air.sample_texture_cube (handle coord)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)))
      `(vlanes 32 (k) (shade-tex-sample k ,h (gfx-code shade-dim dim-cube)
                                        (gfx-code shade-lod implicit) 0
                                        (lane 32 ,c 0) (lane 32 ,c 1) (lane 32 ,c 2) 0 0)))))

(defair air.sample_compare_texture_2d (handle coord ref)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)) (r (third vals)))
      `(shade-tex-sample 0 ,h (gfx-code shade-dim dim-2d)
                         (gfx-code shade-lod implicit) +shade-sample-shadow+
                         (lane 32 ,c 0) (lane 32 ,c 1) 0 ,r 0))))

(defair air.read_texture_2d (handle coord lod)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)) (l (third vals)))
      `(vlanes 32 (k) (shade-tex-fetch k ,h (gfx-code shade-dim dim-2d) 0
                                       (lane 32 ,c 0) (lane 32 ,c 1) 0 ,l)))))

(defair air.gather_texture_2d (handle coord comp)
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    (let ((h (first vals)) (c (second vals)) (comp (third vals)))
      `(vlanes 32 (k) (shade-tex-gather k ,h (gfx-code shade-dim dim-2d) 0 ,comp
                                        (lane 32 ,c 0) (lane 32 ,c 1) 0 0)))))

;;; ---- Quad / SIMD-group screen-space derivatives

(defair air.dfdx (sh v)
  "Screen-space partial derivative along X across a 2x2 pixel quad."
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    `(shade-derivative ,(first vals) ,(second vals) 0)))

(defair air.dfdy (sh v)
  "Screen-space partial derivative along Y across a 2x2 pixel quad."
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    `(shade-derivative ,(first vals) ,(second vals) 1)))

;;; ---- Threadgroup & SIMD-group barriers

(defair air.wg.barrier (flags scope)
  "Threadgroup execution and memory barrier (air.wg.barrier)."
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    `(progn ,(first vals) ,(second vals) 0)))

(defair air.simdgroup.barrier (flags scope)
  "SIMD-group execution and memory barrier (air.simdgroup.barrier)."
  (:expand (vals rtype otypes lits)
    (declare (ignore rtype otypes lits))
    `(progn ,(first vals) ,(second vals) 0)))
