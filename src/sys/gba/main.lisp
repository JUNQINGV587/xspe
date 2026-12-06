;;;; main.lisp - the Game Boy Advance as a program: load a cartridge, start it where the BIOS's boot ends, run it a frame at a time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GBA's part of the emulator binary of XSPE_MACHINE=gba (src/sys/gba/
;;;; README.md); the shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp), the functions it calls that the DS has
;;;; too src/sys/gbads/runmain.lisp's (loaded after this file). IMAGE is a ROM
;;;; image (.gba). A frame is 228 lines of 1232 cycles at 16.777216 MHz:
;;;; 59.7275 frames a second of the guest's clock. The window is the screen,
;;;; 240 x 160.

(defpackage :sys.gba.main
  (:use :cl :core :lib :isa.a32 :sys.gbads :sys.gba :run))

(in-package :sys.gba.main)

(declaim (type u64 *opt-state-hash* *opt-hashes*))
(defparameter *opt-state-hash* 0)
(defparameter *opt-hashes* 0)

(define-machine-options "IMAGE: a GBA ROM image (.gba)"
  (:flag "--saves" *opt-saves* "the cartridge's save memory in a file: FS-ROOT/gba/<game code>.sav")
  (:flag "--frame-hashes" *opt-hashes* "say each frame's hash (its pixels)")
  (:flag "--state-hash" *opt-state-hash* "at the end: a hash of the CPU's registers and of the work RAMs"))

(defconstant +board-hz+ +cpu-hz+)

(defmacro hash-mix (h w) `(setq ,h (wrap 64 (* (logxor ,h ,w) #x100000001B3))))

(defun board-state-hash ()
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

;; the options are the run's, not the machine's state
(define-state :packages (:sys.gbads :sys.gba) :except (*opt-hashes* *opt-state-hash*))

(defun machine-size () (+ 240 (* 65536 160)))
(defun board-load () (gba-load-cart *opt-image*))
