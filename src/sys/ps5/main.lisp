;;;; main.lisp - the PS5 as a program: load an executable and its modules, stop at the entry point.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS5's part of the emulator binary of XSPE_MACHINE=ps5; the command
;;;; line's shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). IMAGE is a game's directory (its
;;;; eboot.bin, sce_module/) or an executable (a SELF or an ELF): the
;;;; shared Orbis loader (src/sys/orbis/boot.lisp) loads and links it with
;;;; the PS5's parameters (params.lisp). There is no x86-64 interpreter
;;;; yet: the run stops at the executable's entry point and says so, with
;;;; what its imports were bound to (src/sys/ps5/README.md, "Plan").

(defpackage :sys.ps5.main
  (:use :cl :core :lib :sys.orbis :sys.ps5 :run))

(in-package :sys.ps5.main)

(define-machine-options "IMAGE: a PS5 game's directory (eboot.bin, sce_module/), or its executable (SELF or ELF)")

;; the machine's state, for save states
(define-state :packages (:sys.orbis :sys.ps5))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3)))

;;; ---- the run interface's hooks (src/run/machine.lisp) ----------------------------------------

(defun machine-size () (+ 1920 (* 65536 1080)))
(defun machine-frames () *ps5-frames*)
(defun machine-insns () *ps5-insns*)
(defun machine-loaded () (apply-options) nil)

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096)))
    (if (<= n 0)
        fmt-e-io
        (let ((r (orbis-load-game p (wrap 32 n))))
          (when (= r fmt-ok)
            (say 0 "ps5: entry " (hex (aref *mod-entry* 0) 8) " of " (udec *mod-count*) " modules; imports: "
                 (udec *link-lle*) " from modules, " (udec *link-hle*) " HLE, " (udec *link-unknown*) " unknown"))
          r))))

(defun machine-run (until)
  "no x86-64 interpreter yet: the run ends at the entry point"
  (declare (type u64 until) (ignorable until))
  (say 0 "ps5: stopped at the entry point (no x86-64 interpreter yet)")
  +run-exit+)

(defun machine-status ()
  (say 0 "ok frame " (udec *ps5-frames*) " insns " (udec *ps5-insns*)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 0 "run: instructions " (udec *ps5-insns*) ", frames " (udec *ps5-frames*))
  ;; the HLE's own count, in a build that has it (the hle switch)
  (build-case (:hle (say 0 "run: hle todo calls " (udec *ps5-hle-todo*)))))

(define-machine-entry)
