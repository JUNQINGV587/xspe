;;;; planstream.lisp - the stream isel's search plans, for Mesa's cffdump (plan.cmake): its GPU's id, then its dwords.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every state group the a6xx's registers describe, solved for a state a plan would want
;;;; (src/isel/adreno.lisp), the values written by PKT4s, then a draw: what cffdump reads of it is
;;;; judged by mesa.lisp as its reference decodes are, register by register.

(in-package :isa.adreno)

(if (= (adreno-chip) 6)
    (format t "gpu ~D~%" (model-prop (adreno-model) :gpu-id))
    (format t "chip ~X~%" (model-prop (adreno-model) :chip-id)))
(dolist (plan (list (list 'raster (cons '(raster cull-mode) (gfx-code cull-mode front-and-back))
                          (cons '(raster front-face) (gfx-code front-face counter-clockwise)))
                    (list 'depth (cons '(depth test) 1) (cons '(depth write) 1)
                          (cons '(depth compare) (gfx-code compare-op less-or-equal)))
                    (list 'stencil-face (cons '(stencil-face 0 compare) (gfx-code compare-op equal))
                          (cons '(stencil-face 0 fail-op) (gfx-code stencil-op keep))
                          (cons '(stencil-face 0 pass-op) (gfx-code stencil-op increment-and-wrap))
                          (cons '(stencil-face 0 depth-fail-op) (gfx-code stencil-op zero))
                          (cons '(stencil-face 1 compare) (gfx-code compare-op not-equal))
                          (cons '(stencil-face 1 pass-op) (gfx-code stencil-op decrement-and-clamp)))
                    (list 'scissor (cons '(scissor 0 x) 0) (cons '(scissor 0 y) 0) (cons '(scissor 0 width) 1920)
                          (cons '(scissor 0 height) 1080))))
  (dolist (v (isel::a6xx-solve-group (first plan) (rest plan)))
    (format t "~8,'0X~%~8,'0X~%" (adreno-pkt4 (second v) 1) (third v))))
(format t "~8,'0X~%~8,'0X~%~8,'0X~%~8,'0X~%" (adreno-pkt7 (adreno-op "CP_DRAW_INDX_OFFSET") 3)
        (adreno-reg-value (:packet "CP_DRAW_INDX_OFFSET" "0") :prim_type "DI_PT_TRILIST" :source_select "DI_SRC_SEL_AUTO_INDEX")
        1 3)
