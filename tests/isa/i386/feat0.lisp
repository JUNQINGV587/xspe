;;;; feat0.lisp - a test's IA-32 model with no optional feature (in place of <build>/gen/i386feat.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i386)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *i386-extra-features* nil))
