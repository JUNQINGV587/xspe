;;;; package.lisp - the LIB.OPUS package: the Opus decoder of RFC 6716.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lib.opus
  (:use :cl :core :lib)
  (:export #:opus-samples #:opus-ok #:opus-e-bad-arg #:opus-e-buffer-too-small #:opus-e-invalid-packet))
