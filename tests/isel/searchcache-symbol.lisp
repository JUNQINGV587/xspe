;;;; searchcache-symbol.lisp - plans that hold an uninterned symbol, which reads back as another
;;;; (tests/isel/searchcache.cmake): refused, the pair named.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
(in-package :isel)
(pair-search "uninterned symbol" (lambda () (list (make-symbol "TEMP"))))
