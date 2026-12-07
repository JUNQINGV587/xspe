;;;; package.lisp - the LIB.OPUS package: the Opus decoder of RFC 6716.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lib.opus
  (:use :cl :core :lib)
  (:export #:opus-samples #:opus-ok #:opus-e-bad-arg #:opus-e-buffer-too-small #:opus-e-invalid-packet
           ;; a decoder (opusdec.lisp) and the multistream decoder over a pool of them (opusms.lisp)
           #:opus-dec #:make-opus-dec #:opus-init #:opus-reset #:opus-decode #:opus-final-range
           #:opus-ms #:make-opus-ms #:oms-dec #:oms-streams #:oms-channels #:opus-ms-streams #:opus-ms-init
           #:opus-ms-reset #:opus-ms-decode #:opus-ms-final-range))
