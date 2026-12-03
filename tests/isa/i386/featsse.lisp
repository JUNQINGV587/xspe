;;;; featsse.lisp - a test's i686 with every optional feature: a Pentium III (MMX, SEP, FXSR, SSE).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i386)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *i386-extra-features* '(:mmx :sep :fxsr :sse)))
