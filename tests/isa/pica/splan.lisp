;;;; splan.lisp - the PICA200's state planner: wanted abstract state -> register writes, checked by deriving.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; PICA-STATE-PLAN inverts PICA-DERIVE (src/isa/pica/splan.lisp). Each
;;;; plan's writes are made on a reset PICA, the state derived again, and
;;;; every want compared; the writes are printed. The values are checked by
;;;; hand against the register meanings of derive.lisp: the viewport's
;;;; float24 half sizes (512 = #x480000: exponent 63 + 9, mantissa 0), the
;;;; scissor's mode 3 and inclusive corners, OM_DEPTH_COLOR's test bit and
;;;; function (5 less-or-equal at bits 4-6).

(in-package :isa.pica)

(defun try (what wants)
  (let ((g (make-pica-gpu)))
    (pica-gpu-init g)
    (multiple-value-bind (writes refused) (pica-state-plan g wants)
      (let ((h (make-pica-gpu)))
        (pica-gpu-init h)
        (dolist (w writes) (setf (pg-reg h (car w)) (cdr w)))
        (pica-derive h)
        (let ((wrong (loop for w in wants
                           unless (or (gfx-same (gfx-place-get (pg-gfx h) (first w)) (second w))
                                      (find (first w) refused :key #'first :test #'equal))
                             collect (first w))))
          (format t "~A:~{ #x~3,'0X=#x~X~}~%  refused ~S; wrong after the writes: ~S~%" what
                  (loop for w in writes append (list (car w) (cdr w))) (mapcar #'first refused) wrong)
          writes)))))

(check "depth" (try "depth less-or-equal, test" `(((depth test) 1) ((depth compare) ,(gfx-code compare-op less-or-equal))))
       '((#x107 . #x51)))
(check "viewport" (try "the viewport 1024 x 512" '(((viewport 0 width) 1024.0) ((viewport 0 height) 512.0)))
       '((#x041 . #x480000) (#x043 . #x470000)))
(check "scissor" (try "the scissor 16,8 100x50" '(((scissor 0 x) 16) ((scissor 0 y) 8) ((scissor 0 width) 100)
                                                  ((scissor 0 height) 50)))
       (list (cons #x065 3) (cons #x066 (logior 16 (ash 8 16))) (cons #x067 (logior 115 (ash 57 16)))))
(try "blend src-alpha, one-minus-src-alpha" `(((blend 0 enable) 1) ((blend 0 src-color) ,(gfx-code blend-factor src-alpha))
                                               ((blend 0 dst-color) ,(gfx-code blend-factor one-minus-src-alpha))))
(try "TEV stage 0: modulate of primary and texture 0"
     `(((env-stage 0 color-op) ,(gfx-code env-op modulate)) ((env-stage 0 color-source0) ,(gfx-code env-source shade))
       ((env-stage 0 color-source1) ,(gfx-code env-source texture0))))
(try "refused: the fog table" '(((fog-lut 3 value) 5)))
(format t "pica_splan: ~D checks passed~%" *checks*)
