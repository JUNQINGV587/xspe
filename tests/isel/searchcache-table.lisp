;;;; searchcache-table.lisp - plans that hold a table: ctil's printer refuses them (tests/isel/searchcache.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
(in-package :isel)
(pair-search "table" (lambda () (list (make-hash-table))))
