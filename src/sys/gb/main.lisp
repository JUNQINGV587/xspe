;;;; main.lisp - the Game Boy as a program: boot a cartridge, run its frames, show its screen.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The entry of the emulator binary of a Game Boy build (XSPE_MACHINE=gb,
;;;; docs/run.md). It reads the command line, loads the cartridge (cart.lisp),
;;;; powers the machine on, either into the boot ROM (--boot-rom) or into the
;;;; state that ROM leaves at $0100 (boot.lisp, bus.lisp), opens the presenter at
;;;; the screen's 160 x 144 and runs a frame at a time until a limit (--frames,
;;;; --insns) or the window's close. The shared options, the run loop, the
;;;; control mode and save states are the run interface's (src/run/machine.lisp);
;;;; this file is the machine's part.

(defpackage :sys.gb.main
  (:use :cl :core :lib :isa.sm83 :sys.gb :run))

(in-package :sys.gb.main)

(declaim (type u64 *opt-hash* *opt-saves*) (type u32 *opt-boot-rom*))
(defparameter *opt-hash* 0)
(defparameter *opt-saves* 0)
(defparameter *opt-boot-rom* arg-none)

(define-machine-options "IMAGE: a cartridge image (.gb; MBC1, MBC2, MBC3 and MBC5 are described)"
  (:path "--boot-rom" *opt-boot-rom* "FILE" "a boot ROM image (256 bytes) run from power on (default: none, the state it leaves at $0100)")
  (:flag "--saves" *opt-saves* "battery RAM and the MBC3 clock kept in FS-ROOT/gb/NAME.sav, NAME the image's file name (default: none kept)")
  (:setting "--serial" "GB_SERIAL_OUT" "FILE" "the bytes the link port sends, to FILE; no partner answers (default: none written)")
  (:number "--frame-hash" *opt-hash* "N" "print a hash of the screen every N frames (default 0: never)"))

;; the machine's state, for save states: the SM83, the devices, the cartridge's controller
(define-state :packages (:sys.gb))

(defun apply-options ()
  "the options that set the machine's globals (again after a state is loaded)"
  (setq *fmt-verbose* (min *opt-log* 3) *hash-every* *opt-hash* *saves* (wrap 8 *opt-saves*))
  nil)

;;; ---- the boot ROM ------------------------------------------------------------------------------------

(defun boot-rom-load (i)
  "the boot ROM image of command-line argument I, mapped -> 0, or an error (said): it is 256 bytes"
  (declare (type u32 i))
  (let* ((name (stage-alloc 4096)) (len (host-arg i name 4000)) (h (if (< len 0) -1 (host-file-open name len))))
    (if (< h 0)
        (progn (say 0 "run: cannot open the boot ROM image") fmt-e-io)
        (let ((size (host-file-size h)))
          (if (/= size 256)
              (progn (host-file-close h)
                     (say 0 "run: the boot ROM image is " (dec size) " bytes, not the Game Boy's 256")
                     fmt-e-format)
              (progn (host-file-read h 0 sys.gb::+bootrom+ 256)
                     (host-file-close h)
                     (setq *boot-on* 1 *boot-size* 256)
                     0))))))

;;; ---- the run interface's hooks (src/run/machine.lisp) --------------------------------------------

(defun virtual-usec () (gb-clock-usec))

(defun machine-size () +screen-size+)
(defun machine-frames () *frames*)
(defun machine-clock () (virtual-usec))
(defun machine-insns () *insns*)
(defun machine-peek (address) (declare (type u32 address)) (gb-peek8 (logand address #xFFFF)))

(defun machine-boot ()
  (apply-options)
  (setq *boot-on* 0 *boot-size* 0)
  (let ((r (cart-load *opt-image*)))
    (cond ((/= r 0) r)
          ((and (/= *opt-boot-rom* arg-none) (/= (boot-rom-load *opt-boot-rom*) 0)) fmt-e-io)
          (t
           (cart-say)
           (gb-power-on)
           (sys.gb::cart-save-load)
           (if (= *boot-on* 1)
               (sm83-reset *cpu* 0)
               (gb-cpu-start (mem-read 8 (+ sys.gb::+cart-rom+ #x14D))))
           0))))

(defun machine-open ()
  (present:present-video-mode 160 144 10 9)
  0)

(defun machine-run (until)
  "a frame (the PPU's VBlank, or 70224 dots with the LCD off), or to the instruction limit"
  (declare (type u64 until) (ignore until))
  (setq *frame-limit* (wrap 64 (+ *frames* 1)) *insn-limit* *opt-insns* *gb-stop* 0)
  (gb-run)
  (if (= *gb-stop* 2) +run-fault+ +run-go+))

(defun machine-loaded ()
  (apply-options)
  nil)

(defun machine-status ()
  (say 0 "ok frame " (udec *frames*) " insns " (udec *insns*) " ly " (udec sys.gb::*ly*) " pc "
       (hex (sm83-pc *cpu*) 4))
  nil)

(defun machine-summary (real-us)
  (declare (type u64 real-us))
  (let ((virtual (virtual-usec)))
    (say 0 "run: instructions " (udec *insns*) ", frames " (udec *frames*) ", dots " (udec *dots*)
         " pc " (hex (sm83-pc *cpu*) 4))
    (say-run-times virtual real-us *frames* *insns*))
  nil)

(define-machine-entry)
