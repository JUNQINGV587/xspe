;;;; refuse-enum.lisp - an enum value the database leaves without a number is refused, never read as 0.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "pc_di_index_size's INDEX_SIZE_INVALID:~%")
(adreno-enum-value-of "pc_di_index_size" "INDEX_SIZE_INVALID")
