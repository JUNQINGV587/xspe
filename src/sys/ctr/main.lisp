;;;; main.lisp - the Nintendo 3DS as a program: load an application, run it, a frame each vblank.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 3DS's part of the emulator binary of XSPE_MACHINE=ctr (README.md);
;;;; the shared options, the run loop and save states are the run interface's
;;;; (src/run/machine.lisp). IMAGE is an application: a CIA (.cia), an NCSD
;;;; (.3ds, .cci), an NCCH (.cxi) or a 3DSX (.3dsx), not encrypted. Frames are
;;;; vblanks, 60 a second of the guest's clock (268111856 ticks a second).

(defpackage :sys.ctr.main
  (:use :cl :core :lib :isa.a32 :sys.ctr :run))

(in-package :sys.ctr.main)

(declaim (type u64 *opt-state-hash*))
(defparameter *opt-state-hash* 0)

(define-machine-options "IMAGE: a 3DS application, not encrypted: .cia, .3ds/.cci, .cxi or .3dsx"
  (:flag "--state-hash" *opt-state-hash* "at the end: a hash of the CPU's registers and of the code and heap"))

(defmacro hash-mix (h w) `(setq ,h (wrap 64 (* (logxor ,h ,w) #x100000001B3))))

(defun state-hash ()
  "the CPU's registers and the code's pages, by 64-bit words (FNV-1a's step [FNV])"
  (let ((h #xCBF29CE484222325) (c *cpu*) (a +code-base+)
        (end (+ (aref *seg-addr* 2) (* +page+ (aref *seg-pages* 2)))))
    (declare (type u64 h a end))
    (dotimes (i 16) (hash-mix h (aref (arm-r c) i)))
    (hash-mix h (arm-cpsr c))
    (loop while (< a end)
          do (hash-mix h (mem-read 64 a :le))
             (setq a (+ a 8)))
    h))

;; the recompiler's counts, in a build that has it (src/rec, docs/rec.md), as the Vita's main.lisp says them:
;; a block's run is counted in the host thread's counters, which REC-RAN and REC-RAN-NATIVE read
(defmacro rec-say-summary ()
  (let ((p (find-package :rec)))
    (when (and p (find-symbol "REC-RAN" p))
      (flet ((s (n) (find-symbol n p)))
        `(progn
           (say 1 "run: blocks " (udec ,(s "*REC-BLOCKS*")) ", entered " (udec ,(s "*REC-ENTERED*"))
                ", native " (udec ,(s "*REC-NATIVE*")) ", interpreted " (udec ,(s "*REC-FALLBACK*")))
           (say 1 "run: instructions in blocks " (udec (,(s "REC-RAN"))) ", native " (udec (,(s "REC-RAN-NATIVE")))))))))

(defmacro rec-reset-if-any ()
  (let ((p (find-package :rec)))
    (when (and p (find-symbol "REC-RESET" p)) `(,(find-symbol "REC-RESET" p)))))

(define-state :packages (:sys.ctr))

(defun apply-options () (setq *fmt-verbose* (min *opt-log* 3)))

;; the top screen above the bottom one, as the console's two LCDs: 400x240 and 320x240
(defun machine-size () (+ 400 (* 65536 480)))
(defun machine-loaded () (apply-options) (mem-realias) (rec-reset-if-any) nil)
(defun machine-frames () *vblanks*)
(defun machine-insns () *cpu-insns*)
(defun machine-clock () (floor (* *ticks* 1000000) +cpu-hz+))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address :le))
;; a block translated from a CRO's pages must not run once ldr:ro takes them away or shows others there
(defun sys.ctr::cpu-code-changed () (rec-reset-if-any) nil)

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096)))
    (if (<= n 0) fmt-e-io (ctr-boot p (wrap 32 n)))))

(defun machine-run (until)
  "the CPU to the next vblank, then the vblank"
  (declare (type u64 until) (ignorable until))
  (let ((r (cpu-run *next-vblank*)))
    (when (= r +cpu-go+)
      (setq *vblanks* (+ *vblanks* 1) *next-vblank* (+ *next-vblank* +frame-ticks+))
      (hle-vblank)
      (ctr-gpu-vblank))
    (cond ((= r +cpu-go+) +run-go+)
          ((= *cpu-faulted* 1) +run-fault+)
          (t +run-exit+))))

(defun machine-status ()
  (say 0 "ok frame " (udec *vblanks*) " insns " (udec *cpu-insns*) " pc " (hex (arm-pc *cpu*) 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us))
  (when (>= *fmt-verbose* 2) (say-trail))
  (hle-say-summary)
  (gpu-say-summary)
  (rec-say-summary)
  (say 0 "run: instructions " (udec *cpu-insns*) ", SVCs " (udec *svc-count*) ", vblanks " (udec *vblanks*)
       ", virtual " (udec (floor *ticks* (floor +cpu-hz+ 1000))) " ms, real " (udec (floor real-us 1000)) " ms")
  (when (= *opt-state-hash* 1)
    (say 0 "run: state hash " (hex (state-hash) 16))))

(define-machine-entry)
