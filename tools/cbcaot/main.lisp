;;;; main.lisp - cbcaot IMAGE > OBJECT: an image xcc --native --exe made, ahead of time (src/rec/aot.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :rec)

(define-entry main "main" ()
  ;; what the tool says goes to stderr: stdout is the object's
  (run:host-console-error 1)
  (run:host-exit-status (aot-run 0)))
