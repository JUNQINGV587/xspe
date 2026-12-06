;; SPDX-License-Identifier: GPL-3.0-or-later
;; B's own macro, written as if TWICE were a new name: it is A's, inherited through :use. ctil refuses it and
;; names both definitions (#382); taken, it would make A's USE-A give 105 for its (twice 5).
(defpackage :b (:use :cl :a))
(in-package :b)
(defmacro twice (x) `(+ ,x 100))
(format t "a::use-a ~a~%" (a::use-a))
