;; SPDX-License-Identifier: GPL-3.0-or-later
;; A variable has one definition (#798): defvar_again_b.lisp defines *COUNT* again and ctil refuses it, naming
;; both files. *STEP*, defined twice here, shows that a file may define its own variable again.
(defpackage :va (:use :cl))
(in-package :va)
(defvar *count* 1)
(defparameter *step* 1)
(defparameter *step* 2)
(format t "step ~a~%" *step*)
