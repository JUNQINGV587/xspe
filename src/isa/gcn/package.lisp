;;;; package.lisp - the ISA.GCN package: AMD's Graphics Core Next shader ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.gcn
  (:use :cl :core)
  (:export
    #:defgcnformat #:defgcnop #:gcn-format-list #:gcn-op-list #:gcnf-name #:gcnf-width #:gcnf-encoding
    #:gcnf-fields #:gcno-name #:gcno-format #:gcno-opcode #:gcno-desc #:gcno-index #:*gcn-unread*
    #:gcn-field #:gcn-decode #:gcn-insn-size #:gcn-say-op
    ;; semantics (sem.lisp, gen/sem.lisp)
    #:defgcnsem #:defgcnsem-hand #:find-gcn-sem #:gcn-sem-list #:gcns-name #:gcns-width #:gcns-body #:gcns-hand
    #:find-gcn-op #:gcn-op-format-name))
