;;;; plan.lisp - the presenter's operations planned onto the Voodoo, and their costs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every DEFVD with its cost class and the abstract state it writes; the plans of draw, clear,
;;;; flip and upload, and the draws the Voodoo refuses (indexed, indirect, instanced, other
;;;; vertex counts); the clocks of the [SST1] 2 table's cases.

(in-package :isa.voodoo)

(dolist (c (vd-commands))
  (format t "~A ~(~S~): ~D writes~@[ ~{~(~A~)~^ ~}~]~%" c (second (vd-sem c)) (length (vd-writes c))
          (mapcar (lambda (w) (format nil "~{~A~^.~}" w)) (subseq (vd-writes c) 0 (min 4 (length (vd-writes c)))))))
(dolist (p '((draw) (draw :kind 0 :count 3) (draw :kind 1) (draw :kind 0 :count 4) (draw :instances 2)
             (clear :aspects 1) (clear :aspects 3) (flip) (upload)))
  (format t "~(~S~) -> ~S~%" p (apply #'vd-op-plan p)))
(format t "a 10-pixel triangle: ~D clocks; 1000 pixels: ~D; a 640x480 fastfill: ~D~%"
        (vd-cost 'triangleCMD :pixels 10) (vd-cost 'triangleCMD :pixels 1000) (vd-cost 'fastfillCMD :pixels (* 640 480)))
