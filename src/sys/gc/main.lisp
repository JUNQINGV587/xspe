;;;; main.lisp - the GameCube as a program: boot a DOL as the IPL leaves one, run it, show its fields.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The entry of the emulator binary of a GameCube build (XSPE_MACHINE=gc,
;;;; docs/run.md, "The GameCube"). It reads the command line
;;;; (src/run/cli.lisp), loads the DOL (dol.lisp), opens the presenter (a
;;;; window, or offscreen with --headless) and runs the machine a field
;;;; (a frame) at a time until a limit (--frames, --insns), a fault or the
;;;; window's close.
;;;;
;;;; Time is the machine's cycle count (sched.lisp): a run is the same for
;;;; the same DOL and input. The shared options, the run loop, the control
;;;; mode and save states are the run interface's (src/run/machine.lisp);
;;;; this file is the GameCube's part: its options (--frame-hash and --cpi,
;;;; as the PS1's and the N64's), boot, a frame's run, its status and
;;;; summary lines (which start with "run:").

(defpackage :sys.gc.main
  (:use :cl :core :lib :isa.ppc :sys.gc :run))

(in-package :sys.gc.main)

(declaim (type u64 *opt-hash* *opt-cpi*))
(defparameter *opt-hash* 0)
(defparameter *opt-cpi* 1)

(define-machine-options "IMAGE: a DOL (a GameCube program)"
  (:number "--frame-hash" *opt-hash* "N" "print a hash of the VI's picture every N frames (default 0: never)")
  (:number "--cpi" *opt-cpi* "N" "core cycles an instruction takes, 1 to 64 (default 1)" :range (1 64)))

;; the machine's state, for save states: the Gekko, the devices, MEM1 and ARAM in guest memory
(define-state :packages (:sys.gc))

(defun apply-options ()
  "the options that set the machine's globals (again after a state is loaded)"
  (setq *fmt-verbose* (min *opt-log* 3) *hash-every* *opt-hash* *cpi* *opt-cpi*))

(defun virtual-usec ()
  "the machine's time in microseconds (486 core cycles each)"
  (floor *now* 486))

;;; ---- the run interface's hooks (src/run/machine.lisp) ----------------------------------------

(defun machine-size () (+ 640 (* 65536 480)))
(defun machine-frames () *frames*)
(defun machine-clock () (virtual-usec))
(defun machine-insns () *insns*)
(defun machine-peek (address) (declare (type u32 address)) (gc-read32 (logand address #x01FFFFFC)))

(defun machine-boot ()
  (apply-options)
  (gc-reset)
  (let ((r (dol-load *opt-image*)))
    (when (= r 0) (dol-boot))
    r))

(defun machine-open () 0)

(defun machine-run (until)
  "a field, or to the instruction limit"
  (declare (type u64 until) (ignore until))
  (setq *frame-limit* (+ *frames* 1) *insn-limit* (if (= *opt-insns* 0) 0 *opt-insns*))
  (when (= *gc-stop* 1) (setq *gc-stop* 0))
  (gc-run)
  (if (= *gc-stop* 3) +run-fault+ +run-go+))

(defun machine-loaded ()
  (apply-options)
  nil)

(defun machine-status ()
  (say 0 "ok frame " (udec *frames*) " insns " (udec *insns*) " pc " (hex (wrap 32 (ppu-pc *cpu*)) 8)
       " msr " (hex (ppu-msr *cpu*) 8) " pi " (hex *pi-cause* 8) "/" (hex *pi-mask* 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us))
  (let ((virtual (virtual-usec)))
    (say 0 "run: instructions " (udec *insns*) ", frames " (udec *frames*) ", pc " (hex (wrap 32 (ppu-pc *cpu*)) 8)
         ", unmapped accesses " (udec *gc-unmapped*) ", UART bytes " (udec *uart-bytes*))
    (say-run-times virtual real-us *frames* *insns*)
    (say 2 "run: msr " (hex (ppu-msr *cpu*) 8) " lr " (hex (wrap 32 (ppu-lr *cpu*)) 8) " pi "
         (hex *pi-cause* 8) "/" (hex *pi-mask* 8) " srr0 " (hex (aref (ppu-spr *cpu*) 26) 8))))

(define-machine-entry)
