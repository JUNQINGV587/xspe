;;;; plan.lisp - the SceGxm planner: calls found for abstract states by inverting the commands.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each want planned from a scene on a 640 x 480 surface (src/isa/gxm/plan.lisp), then the calls
;;;; run on a fresh state and derived: each want must hold. The draw is found as the command whose
;;;; body makes it. The topology is refused: SceGxm gives it with each draw (sceGxmDraw), not as state.

(in-package :isa.gxm)

(let* ((wants '(((raster cull-mode) 2) ((depth compare) 3) ((viewport 0 width) 320.0)
                ((viewport 0 x) 16.0) ((scissor 0 x) 16) ((scissor 0 width) 100) ((blend 0 enable) 1)
                ((blend 0 src-color) 6) ((primitive topology) 4) ((program vertex) #x8000)))
       (g (make-sgx)) (fresh (make-sgx)) (bad 0))
  (gxm-begin-scene g #x10000 0 0 640 480 640)
  (gxm-begin-scene fresh #x10000 0 0 640 480 640)
  (multiple-value-bind (calls refused) (gxm-state-plan g wants)
    (dolist (c calls)
      (format t "~(~A~)~{ ~X~}~%" (car c) (mapcar (lambda (a) (if (floatp a) (f32-bits a) a)) (cdr c)))
      (apply (gxc-fn (find-gxm-cmd (car c))) fresh (cdr c)))
    (dolist (r refused) (format t "refused ~S: ~A~%" (first r) (third r)))
    (gxm-derive fresh)
    (dolist (w wants)
      (unless (or (find (first w) refused :key #'first :test #'equal)
                  (eql (gxm-gfx-get (sgx-gfx fresh) (first w)) (second w)))
        (incf bad)
        (format t "differs ~S: ~S~%" w (gxm-gfx-get (sgx-gfx fresh) (first w)))))
    (format t "gxm plan: ~D wants, ~D calls, ~D refused, ~D differ~%" (length wants) (length calls)
            (length refused) bad))
  (format t "draw: ~(~A~)~%" (gxm-op-plan 'draw)))
