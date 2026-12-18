;;;; rv64.lisp - RV64 as an isel host: automatic DEFINSN tiles via host.lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
(in-package :isel)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (let ((tbl (merge-host-entries :rv64
               (insn-host 'isa.rv64::rv64
                          :form-bytes (lambda (name) (declare (ignore name)) 4)
                          :memory '(:order :le :read le-mem :write le-store :address-width 64)))))
    (register-host-memory-ops tbl)
    (setq *isel-hosts* (cons (cons :rv64 tbl) (remove :rv64 *isel-hosts* :key #'car)))))
