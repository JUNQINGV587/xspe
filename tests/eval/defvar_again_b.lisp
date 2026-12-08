;; SPDX-License-Identifier: GPL-3.0-or-later
;; *COUNT* defined again in another file: refused, both files named (#798); taken, it would have changed the value
;; defvar_again_a.lisp's code reads.
(in-package :va)
(defparameter *count* 2)
(format t "count ~a~%" *count*)
