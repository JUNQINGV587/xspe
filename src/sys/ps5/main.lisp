;;;; main.lisp - the PS5 as a program: boot an executable (a stub so far).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS5's part of the emulator binary of XSPE_MACHINE=ps5; the command
;;;; line's shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). There is no loader yet: the boot
;;;; opens the image, says how large it is and stops (src/sys/ps5/README.md,
;;;; "Plan").

(defpackage :sys.ps5.main
  (:use :cl :core :lib :sys.orbis :sys.ps5 :run))

(in-package :sys.ps5.main)

(define-machine-options "IMAGE: a PS5 executable (an ELF or a SELF, eboot.bin)")

;; the machine's state, for save states
(define-state :packages (:sys.orbis :sys.ps5))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 2)))

;;; ---- the run interface's hooks (src/run/machine.lisp) ----------------------------------------

(defun machine-size () (+ 1920 (* 65536 1080)))
(defun machine-frames () *ps5-frames*)
(defun machine-insns () *ps5-insns*)
(defun machine-loaded () (apply-options) nil)

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096)))
    (when (<= n 0)
      (say 0 "load: no image")
      (return-from machine-boot fmt-e-io))
    (let ((h (host-file-open p n)))
      (when (< h 0)
        (say 0 "load: cannot open the image")
        (return-from machine-boot fmt-e-io))
      (say 0 "load: image of " (udec (host-file-size h)) " bytes; the PS5 has no loader yet")
      fmt-e-unsupported)))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  +run-exit+)

(defun machine-status ()
  (say 0 "ok frame " (udec *ps5-frames*) " insns " (udec *ps5-insns*)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 0 "run: instructions " (udec *ps5-insns*) ", frames " (udec *ps5-frames*)
       ", todo calls " (udec *ps5-hle-todo*)))

(define-machine-entry)
