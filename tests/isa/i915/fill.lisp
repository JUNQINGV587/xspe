;;;; fill.lisp - the i915 presenter's fill (src/present/i9frame.lisp) against the reference kernel: its batches run and checked, guest memory read back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The reference kernel (src/isa/i915/drm.lisp) runs each batch's commands, each found by its header in
;;;; the genxml tables, and refuses any other, a qword store not 8-aligned, a length the command's form
;;;; does not give: the batches the device is given are these. A 5 x 3 fill at guest 1004h (rows 32 bytes
;;;; apart: an odd count of pixels a batch, so a dword store ends it), then one of 7 x 5 with at most 16
;;;; pixels a batch (three batches: two rows, two rows, one).

(in-package :present)

(present-open 64 64 2)
(present-i9-fill-guest #x1004 32 5 3 #x44332211)
(dotimes (y 4)
  (format t "~4,'0X:~{ ~8,'0X~}~%" (+ #x1000 (* y 32))
          (loop for x below 7 collect (mem-read 32 (+ #x1000 (* y 32) (* 4 x)) :le))))
(setq isa.i915::*drm-trace* nil *i9-batch-pixels* 16)
(format t "7 x 5, 16 pixels a batch: ~D~%" (present-i9-fill-guest #x2000 64 7 5 #xAABBCCDD))
(dotimes (y 6)
  (format t "~4,'0X:~{ ~8,'0X~}~%" (+ #x2000 (* y 64))
          (loop for x below 8 collect (mem-read 32 (+ #x2000 (* y 64) (* 4 x)) :le))))
(present-i9-status)
