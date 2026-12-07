;;;; refuse-cov.lisp - a conversion of a type none is described for is refused, naming the type and those that have.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

;; the 8-bit types go through create_cov's special cases (a mask, two conversions): not described
(format t "cov u8 to f32:~%")
(find-ir3-cov "u8" "f32")
