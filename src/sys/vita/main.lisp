;;;; main.lisp - the PS Vita as a program: load a game and the modules it ships, run it, show its frames.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Vita's part of the emulator binary of XSPE_MACHINE=vita (docs/run.md,
;;;; "The Vita"); the shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). IMAGE is a game's folder (ux0:app/
;;;; <title ID>: eboot.bin, sce_module/, sce_sys/); --update DIR its update's
;;;; (ux0:patch/<title ID>, looked for beside it when not given). Frames are
;;;; vblanks, 60 a second of the guest's clock.

(defpackage :sys.vita.main
  (:use :cl :core :lib :isa.a32 :sys.vita :run))

(in-package :sys.vita.main)

(declaim (type u32 *opt-update*) (type u64 *opt-hashes*))
(defparameter *opt-update* arg-none)
(defparameter *opt-hashes* 0)

(define-machine-options "IMAGE: a Vita game's folder (eboot.bin, sce_module/, sce_sys/), as ux0:app/<title ID>"
  (:path "--update" *opt-update* "DIR" "the game's update (ux0:patch/<title ID>: its eboot.bin and files over the game's)")
  (:flag "--frame-hashes" *opt-hashes* "say each shown frame's hash (headless: its pixels read back)"))

(define-state :packages (:sys.vita))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3) *dsp-hash* (if (= *opt-hashes* 1) 1 0)))

(defun machine-size () (+ 960 (* 65536 544)))
(defun machine-loaded () (apply-options) nil)
(defun machine-frames () *dsp-vblanks*)
(defun machine-insns () *cpu-insns*)
(defun machine-clock () (floor *cpu-insns* +insns-per-usec+))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address :le))

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096))
         (u (stage-alloc 4096)) (un (if (= *opt-update* arg-none) 0 (host-arg *opt-update* u 4096))))
    (if (or (<= n 0) (< un 0))
        fmt-e-io
        (let ((r (vita-load-game p (wrap 32 n) u (wrap 32 un))))
          (when (= r 0) (vita-start))
          r))))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (let ((r (cpu-run 1000000)))
    (when (= r +cpu-go+) (hle-tick) (gpu-tick) (display-tick))
    (cond ((= r +cpu-go+) +run-go+)
          ((= *cpu-faulted* 1) +run-fault+)
          (t +run-exit+))))

(defun machine-status ()
  (say 0 "ok frame " (udec *dsp-vblanks*) " insns " (udec *cpu-insns*) " pc " (hex (arm-pc *cpu*) 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us))
  (when (>= *fmt-verbose* 2) (say-trail))
  (hle-say-summary)
  (gxmvk:vita-say-status)
  (say 0 "run: instructions " (udec *cpu-insns*) ", vblanks " (udec *dsp-vblanks*) ", frame buffers set "
       (udec *dsp-flips*) ", shown " (udec *dsp-shown*))
  (say 0 "run: hle todo calls " (udec *hle-todo-calls*) ", unknown calls " (udec *hle-unknown-calls*)
       ", virtual " (udec (floor *cpu-insns* 444000)) " ms, real " (udec (floor real-us 1000)) " ms"))

(define-machine-entry)
