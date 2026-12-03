;;;; splan.lisp - state changes planned by inverting the DEFVD meanings, then checked.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each case: the wanted abstract state, the planned register writes, and the abstract state
;;;; after those writes (VD-WRITE), which must hold every wanted value not refused.

(in-package :isa.voodoo)

(defvar *sp* (make-vd))

(defun sp-case (name wants)
  (multiple-value-bind (writes refused) (vd-state-plan *sp* wants)
    (dolist (w writes) (vd-write *sp* (vd-find-reg-address (car w)) (cdr w)))
    (let ((bad (remove-if (lambda (w) (or (eql (vd-gfx-get (vd-gfx *sp*) (first w)) (second w))
                                          (find (first w) refused :key #'first :test #'equal)))
                          wants)))
      (format t "~A: ~{~A=#x~X~^ ~}~%  refused ~S; wrong after the writes: ~S~%" name
              (loop for (r . v) in writes append (list r v)) (mapcar #'third refused) bad))))

(defun vd-find-reg-address (name) (second (vd-find-register (vd-build-table) name)))

(sp-case "depth less-or-equal, test and write"
         `(((depth test) 1) ((depth write) 1) ((depth compare) ,(gfx-code compare-op less-or-equal))))
(sp-case "the scissor 16,8 100x50 and clipping on"
         '(((scissor 0 x) 16) ((scissor 0 y) 8) ((scissor 0 width) 100) ((scissor 0 height) 50) ((scissor count) 1)))
(sp-case "blend src-alpha, one-minus-src-alpha"
         `(((blend 0 enable) 1) ((blend 0 src-color) ,(gfx-code blend-factor src-alpha))
           ((blend 0 dst-color) ,(gfx-code blend-factor one-minus-src-alpha))))
(sp-case "fog by iterated alpha, colour (1, 2, 3)"
         `(((fog enable) 1) ((fog source) ,(gfx-code fog-source iterated-alpha)) ((fog r) 1) ((fog g) 2) ((fog b) 3)))
(sp-case "a dither of 2x2, the stipple pattern"
         `(((raster dither) 1) ((raster dither-size) 2) ((stipple mode) ,(gfx-code stipple-mode pattern))))
(sp-case "refused: a blend subtract, a stencil test"
         `(((blend 0 color-op) ,(gfx-code blend-op subtract)) ((stencil test) 1)))
