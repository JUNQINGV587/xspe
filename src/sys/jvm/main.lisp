;;;; main.lisp - the JVM as a program: load one class file, run its static main, print what it prints.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The JVM's part of the emulator binary of XSPE_MACHINE=jvm; the command
;;;; line's shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). IMAGE is a class file: it is read
;;;; through the resolute's host files (host-file-open, src/lib/hosts.lisp)
;;;; into guest memory, loaded and linked (link.lisp), and its
;;;; public static void main(String[]) run with a null argument. The
;;;; machine has no display: it runs as with --no-gpu. A "frame" is a slice
;;;; of +SLICE+ instructions, for the watchdog and --frames.
;;;;
;;;; The edition is the build's first model (XSPE_JVM_MODELS): a class file
;;;; newer than it stops the run ([JVMS21] 4.1).

(defpackage :sys.jvm.main
  (:use :cl :core :lib :isa.jvm :sys.jvm :run))

(in-package :sys.jvm.main)

(define-machine-options "IMAGE: a class file whose class has public static void main(String[])")

(defconstant +slice+ 1000000)
(defvar *cpu* (make-jvm))
(declaim (type jvm *cpu*) (type u64 *jvm-insns* *jvm-slices*))
(defparameter *jvm-insns* 0)
(defparameter *jvm-slices* 0)

(define-state :packages (:sys.jvm :sys.jvm.main))

;; the edition, and the newest class file version it reads
;; a slice of the build's edition
(defmacro slice (cpu n) `(rt-slice ,(first (jvm-models)) ,cpu ,n))
(defmacro the-max-major () (jvm-model-prop (first (jvm-models)) :max-major))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3) *opt-no-gpu* 1))

(defun machine-loaded () (apply-options) nil)
(defun machine-frames () *jvm-slices*)
(defun machine-insns () *jvm-insns*)
;; the virtual clock: 1000 instructions a microsecond (a nominal rate, no
;; machine's: the JVM specifies no timing)
(defun machine-clock () (floor *jvm-insns* 1000))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address))

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096)))
    (if (<= n 0)
        fmt-e-io
        (let ((h (host-file-open p (wrap 32 n))))
          (if (< h 0)
              fmt-e-io
              (let ((size (host-file-size h)))
                (cond ((or (< size 0) (> size +rt-cf-room+)) (host-file-close h) fmt-e-space)
                      ((/= (host-file-read h 0 +rt-cf+ (wrap 32 size)) size) (host-file-close h) fmt-e-io)
                      (t (host-file-close h)
                         (if (and (= (rt-load (wrap 32 size) (the-max-major)) 1) (= (rt-start *cpu*) 1))
                             fmt-ok
                             (progn (rt-report *cpu*) fmt-e-unsupported))))))))))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (let ((k (slice *cpu* +slice+)))
    (setq *jvm-insns* (+ *jvm-insns* k) *jvm-slices* (+ *jvm-slices* 1))
    (cond ((rt-going-p *cpu*) +run-go+)
          ((= (jvm-halt *cpu*) +halt-return+) +run-exit+)
          (t (rt-report *cpu*) +run-fault+))))

(defun machine-status ()
  (say 0 "ok frame " (udec *jvm-slices*) " insns " (udec *jvm-insns*) " pc " (hex (jvm-pc *cpu*) 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 1 "run: instructions " (udec *jvm-insns*)))

(define-machine-entry)
