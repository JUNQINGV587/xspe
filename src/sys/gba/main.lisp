;;;; main.lisp - the Game Boy Advance as a program: load a cartridge, start it where the BIOS's boot ends, run it a frame at a time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GBA's part of the emulator binary of XSPE_MACHINE=gba (src/sys/gba/
;;;; README.md); the shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). IMAGE is a ROM image (.gba). A frame
;;;; is 228 lines of 1232 cycles at 16.777216 MHz: 59.7275 frames a second of
;;;; the guest's clock. The window is the screen, 240 x 160.

(defpackage :sys.gba.main
  (:use :cl :core :lib :isa.a32 :sys.gba :run))

(in-package :sys.gba.main)

(declaim (type u64 *opt-state-hash* *opt-hashes*))
(defparameter *opt-state-hash* 0)
(defparameter *opt-hashes* 0)

(define-machine-options "IMAGE: a GBA ROM image (.gba)"
  (:flag "--saves" *opt-saves* "the cartridge's save memory in a file: FS-ROOT/gba/<game code>.sav")
  (:flag "--frame-hashes" *opt-hashes* "say each frame's hash (its pixels)")
  (:flag "--state-hash" *opt-state-hash* "at the end: a hash of the CPU's registers and of the work RAMs"))

(defmacro hash-mix (h w) `(setq ,h (wrap 64 (* (logxor ,h ,w) #x100000001B3))))

(defun state-hash ()
  "the CPU's registers, EWRAM and IWRAM, by 64-bit words (FNV-1a's step)"
  (let ((h #xCBF29CE484222325) (c *cpu*) (a +ewram-base+))
    (declare (type u64 h a))
    (dotimes (i 15) (hash-mix h (aref (arm-r c) i)))
    (hash-mix h (arm-pc c))
    (hash-mix h (arm-cpsr c))
    (loop while (< a (+ +ewram-base+ +ewram-size+))
          do (hash-mix h (mem-read 64 a :le))
             (setq a (+ a 8)))
    (setq a +iwram-base+)
    (loop while (< a (+ +iwram-base+ +iwram-size+))
          do (hash-mix h (mem-read 64 a :le))
             (setq a (+ a 8)))
    h))

(define-state :packages (:sys.gba))

(defun apply-options () (setq *fmt-verbose* (min *opt-log* 3) *gba-deterministic* (if (= *opt-deterministic* 1) 1 0)))

(defun machine-size () (+ 240 (* 65536 160)))
(defun machine-loaded () (apply-options) nil)
(defun machine-frames () *frames*)
(defun machine-insns () *insns*)
(defun machine-clock () (floor (* *cycles* 1000000) +cpu-hz+))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address :le))

(defun machine-boot ()
  (apply-options)
  (stage-reset)
  (gba-power-on)
  (let ((r (gba-load-cart *opt-image*)))
    (when (= r 0)
      (gba-cart-say)
      (gba-boot))
    r))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (gba-keys-update)
  (gba-run-frame)
  (when (and (= *opt-hashes* 1) (= *frame-done* 1))
    (say 0 "frame " (udec *frames*) " hash " (hex (gba-frame-hash) 16)))
  (case *gba-stop*
    (0 +run-go+)
    (1 +run-exit+)
    (t +run-fault+)))

(defun machine-status ()
  (say 0 "ok frame " (udec *frames*) " insns " (udec *insns*) " pc " (hex (arm-pc *cpu*) 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us))
  (when (>= *fmt-verbose* 2) (say-trail))
  (gba-say-summary)
  (say 0 "run: virtual " (udec (floor (* *cycles* 1000) +cpu-hz+)) " ms, real " (udec (floor real-us 1000)) " ms")
  (when (= *opt-state-hash* 1)
    (say 0 "run: state hash " (hex (state-hash) 16))))

(define-machine-entry)
