;;;; stub.lisp - the processors' contract as the N64 machine's tests need it, until the processors are in.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after src/sys/n64/package.lisp by the tests, only in a
;;;; build without the vr4300 and rsp models and src/isa/rdp
;;;; (machine.cmake's XSPE_N64_STUB). It gives the names of the contract
;;;; (src/sys/n64/README.md) the least behaviour the machine's tests see:
;;;; the interrupt line as Cause.IP2, a CPU and an RSP that do nothing, an
;;;; RDP that counts the words it was handed and calls SYNC_FULL on a
;;;; word whose command byte is 29h.

(in-package :sys.n64)

(defun vr4300-reset (cpu) (declare (type mips cpu)) (mips-reset cpu #xBFC00000) nil)
(defun vr4300-set-ip (cpu line on)
  (declare (type mips cpu) (type u8 line on))
  (let ((c (aref (mips-cop0 cpu) 13)) (bit (ash 1 (+ 8 line))))
    (setf (aref (mips-cop0 cpu) 13) (if (= on 1) (logior c bit) (logand c (lognot bit)))))
  nil)
(defun vr4300-interrupt-p (cpu) (declare (type mips cpu) (ignore cpu)) nil)
(defun vr4300-take-interrupt (cpu) (declare (type mips cpu) (ignore cpu)) nil)
(defun vr4300-step (cpu) (declare (type mips cpu) (ignore cpu)) nil)
(defun vr4300-count (cpu cycles) (declare (type mips cpu) (type u32 cycles) (ignore cpu cycles)) nil)
(defun rsp-step (cpu) (declare (type mips cpu) (ignore cpu)) nil)

(defstruct (rdp (:conc-name rdp-)) (words 0 :type (unsigned-byte 32)))

(declaim (notinline rdp-sync-full))
(defun rdp-sync-full () nil)

(defun rdp-process (rdp start end xbus)
  (declare (type rdp rdp) (type u32 start end xbus))
  (let ((a start))
    (declare (type u32 a))
    (loop while (< a end) do
      (setf (rdp-words rdp) (+ (rdp-words rdp) 1))
      (when (= (logand (mem-read 8 (if (= xbus 1) (+ #x04000000 (logand a #xFF8)) a)) #x3F) #x29)
        (rdp-sync-full))
      (setq a (+ a 8)))
    a))
