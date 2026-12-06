;;;; di.lisp - the disc interface, with no disc: its registers, the cover open, a command refused.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [DOLPHIN] Source/Core/Core/HW/DVD/DVDInterface.cpp. The registers
;;;; at 0C006000h, 32 bits each: 00 DISR (the interrupts and their masks),
;;;; 04 DICVR (bit 0: the cover open; 1 its mask, 2 its interrupt), 08-10
;;;; DICMDBUF0-2, 14 DIMAR, 18 DILENGTH, 1C DICR (bit 0 TSTART), 20
;;;; DIIMMBUF, 24 DICFG. A DOL runs with no disc: the cover reads open, and
;;;; a command (TSTART) is not described: it is said and the run stops,
;;;; rather than give a drive's answer nobody described (the disc drive's
;;;; commands are a later piece, src/sys/gc/README.md).

(in-package :sys.gc)

(declaim (type (simple-array (unsigned-byte 32) (10)) *di-regs*))
(defparameter *di-regs* (make-array 10 :element-type '(unsigned-byte 32) :initial-element 0))

(defun di-reset ()
  (dotimes (i 10) (setf (aref *di-regs* i) 0))
  (setf (aref *di-regs* 1) 1)          ; the cover open: no disc
  nil)

(defun di-read32 (off)
  (declare (type u32 off))
  (if (and (< off #x28) (= (mod off 4) 0))
      (aref *di-regs* (ash off -2))
      (progn (io-unknown +dev-di+ off 32 0 0) 0)))

(defun di-write32 (off v)
  (declare (type u32 off v))
  (cond ((or (>= off #x28) (/= (mod off 4) 0)) (io-unknown +dev-di+ off 32 1 v))
        ((= off #x04)
         ;; the cover stays open; its mask as written, its interrupt written 1 cleared
         (setf (aref *di-regs* 1) (logior 1 (logand v 2) (logandc2 (logand (aref *di-regs* 1) 4) (logand v 4)))))
        ((and (= off #x1C) (logbitp 0 v))
         (setf (aref *di-regs* 7) v)
         (say 0 "di: the command " (hex (aref *di-regs* 2) 8) " " (hex (aref *di-regs* 3) 8) " "
              (hex (aref *di-regs* 4) 8) " is not described (no disc drive): the run stops (pc "
              (hex (wrap 32 (ppu-pc *cpu*)) 8) ")")
         (setq *gc-stop* 3))
        (t (setf (aref *di-regs* (ash off -2)) v)))
  nil)
