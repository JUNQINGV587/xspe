;;;; main.lisp - the Nintendo DS as a program: load a card image, boot it directly, run it a frame at a time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The DS's part of the emulator binary of XSPE_MACHINE=nds (src/sys/nds/
;;;; README.md); the shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). IMAGE is a card image (.nds). A
;;;; frame is 263 lines of 2130 bus cycles at 33.513982 MHz: 59.8261 frames a
;;;; second of the guest's clock. The window is the two screens one above the
;;;; other, 256 x 384.

(defpackage :sys.nds.main
  (:use :cl :core :lib :isa.a32 :sys.nds :run))

(in-package :sys.nds.main)

(declaim (type u32 *opt-bios7*) (type u64 *opt-hashes* *opt-state-hash*))
(defparameter *opt-bios7* arg-none)
(defparameter *opt-hashes* 0)
(defparameter *opt-state-hash* 0)

(define-machine-options "IMAGE: a DS card image (.nds)"
  (:path "--bios7" *opt-bios7* "FILE" "the DS's ARM7 BIOS (16 KiB): decrypts a card image's encrypted secure area")
  (:number "--watch" *opt-watch* "ADDR" "say each write of the ARM9 to the word at ADDR: its width, value, frame and pc")
  (:flag "--saves" *opt-saves* "the card's save memory in a file: FS-ROOT/nds/<game code>.sav")
  (:flag "--frame-hashes" *opt-hashes* "say each frame's hash (its pixels, both screens)")
  (:flag "--state-hash" *opt-state-hash* "at the end: a hash of the ARM9's registers and of main memory"))

(defmacro hash-mix (h w) `(setq ,h (wrap 64 (* (logxor ,h ,w) #x100000001B3))))

(defun state-hash ()
  "the ARM9's registers and main memory, by 64-bit words (FNV-1a's step)"
  (let ((h #xCBF29CE484222325) (c *cpu*) (a +main-base+))
    (declare (type u64 h a))
    (dotimes (i 15) (hash-mix h (aref (arm-r c) i)))
    (hash-mix h (arm-pc c))
    (hash-mix h (arm-cpsr c))
    (loop while (< a (+ +main-base+ +main-size+))
          do (hash-mix h (mem-read 64 a :le))
             (setq a (+ a 8)))
    h))

(define-state :packages (:sys.nds))

(defun apply-options () (setq *fmt-verbose* (min *opt-log* 3) *nds-deterministic* (if (= *opt-deterministic* 1) 1 0)))

(defun machine-size () (+ 256 (* 65536 384)))
(defun machine-loaded () (apply-options) nil)
(defun machine-frames () *frames*)
(defun machine-insns () *insns*)
(defun machine-clock () (floor (* *cycles* 1000000) +bus-hz+))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address :le))

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (nds-power-on)
  (let ((r (nds-load-card *opt-image* *opt-bios7*)))
    (when (= r 0)
      (nds-card-say)
      (nds-boot))
    r))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (nds-keys-update)
  (nds-run-frame)
  (when (and (= *opt-hashes* 1) (= *frame-done* 1))
    (say 0 "frame " (udec *frames*) " hash " (hex (nds-frame-hash) 16)))
  (case *nds-stop*
    (0 +run-go+)
    ((1 2) +run-exit+)
    (t +run-fault+)))

(defun machine-status ()
  (say 0 "ok frame " (udec *frames*) " insns " (udec *insns*) " pc " (hex (arm-pc *cpu*) 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us))
  (when (>= *fmt-verbose* 2) (say-trail))
  (nds-say-summary)
  (say 0 "run: virtual " (udec (floor (* *cycles* 1000) +bus-hz+)) " ms, real " (udec (floor real-us 1000)) " ms")
  (when (= *opt-state-hash* 1)
    (say 0 "run: state hash " (hex (state-hash) 16))))

(define-machine-entry)
