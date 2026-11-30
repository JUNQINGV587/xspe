;;;; package.lisp - the ISEL package: guest-to-host instruction selection by semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isel
  (:use :cl :core)
  (:export
    ;; the generic matcher; each pair front-end (<guest><host>.lisp)
    ;; exports its own entry points
    #:canon #:lift-immediates #:unify #:*tile-cost* #:plan-ssa))
