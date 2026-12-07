;;;; featmmx.lisp - a test's IA-32 model with MMX alone: on i586 a Pentium MMX (P55C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i386)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *i386-extra-features* '(:mmx)))
