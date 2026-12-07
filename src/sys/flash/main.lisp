;;;; main.lisp - Flash Player program entry: load an SWF file, run AVM1 or AVM2, report outcome.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.flash.main
  (:use :cl :core :lib :sys.flash :run))

(in-package :sys.flash.main)

(define-machine-options "IMAGE: a Flash .swf file (AVM1 or AVM2, FWS or CWS)")

(defconstant +slice+ 100000)
(declaim (type u64 *flash-insns* *flash-slices*))
(defparameter *flash-insns* 0)
(defparameter *flash-slices* 0)

(define-state :packages (:sys.flash :sys.flash.main))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3) *opt-no-gpu* 1))

(define-machine-counters :frames *flash-slices* :insns *flash-insns* :clock (floor *flash-insns* 1000)
                         :loaded ((apply-options)))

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
                (cond ((or (< size 0) (> size +rt-swf-room+)) (host-file-close h) fmt-e-space)
                      ((/= (host-file-read h 0 +rt-swf+ (wrap 32 size)) size) (host-file-close h) fmt-e-io)
                      (t (host-file-close h)
                         (if (and (= (rt-load (wrap 32 size)) 1) (= (rt-start) 1))
                             fmt-ok
                             (progn (rt-report) fmt-e-unsupported))))))))))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (let ((k (rt-slice +slice+)))
    (setq *flash-insns* (+ *flash-insns* k) *flash-slices* (+ *flash-slices* 1))
    (cond ((rt-going-p) +run-go+)
          ((and (= *rt-vm* +vm-avm1+) (/= (isa.avm1:avm1-halt *rt-avm1*) isa.avm1:+halt-run+)) +run-exit+)
          ((and (= *rt-vm* +vm-avm2+) (= (isa.avm2:avm2-halt *rt-avm2*) isa.avm2:+halt-return+)) +run-exit+)
          (t (rt-report) +run-fault+))))

(defun machine-status ()
  (say 0 "ok frame " (udec *flash-slices*) " insns " (udec *flash-insns*)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 1 "run: instructions " (udec *flash-insns*)))

(define-machine-entry)
