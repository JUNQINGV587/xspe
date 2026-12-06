;;;; gx.lisp - the graphics processor's registers (CP, PE) and the write-gather pipe, before GX is described.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Flipper's command processor (registers at 0C000000h) and pixel engine
;;;; (0C001000h), 16 bits each, are kept as written; the CP's status reads
;;;; idle (ReadIdle, bit 2, and CommandIdle, bit 3, [DOLPHIN]
;;;; Source/Core/VideoCommon/CommandProcessor.h UCPStatusReg), since no
;;;; command runs. What a program writes to the graphics FIFO (the
;;;; write-gather pipe at 0C008000h, any width) is counted and said once:
;;;; GX (the command processor's commands, XF, BP, the TEV, textures, the
;;;; EFB and its copies) is the next piece of src/sys/gc/README.md, and a
;;;; program that waits for a drawing to finish waits for ever until then.

(in-package :sys.gc)

(declaim (type (simple-array (unsigned-byte 16) (64)) *cp-regs* *pe-regs*) (type u64 *gx-bytes*))
(defparameter *cp-regs* (make-array 64 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *pe-regs* (make-array 64 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *gx-bytes* 0)            ; bytes written to the graphics FIFO

(defun gx-reset ()
  (dotimes (i 64) (setf (aref *cp-regs* i) 0 (aref *pe-regs* i) 0))
  (setq *gx-bytes* 0)
  nil)

(defun gx-fifo-reset () nil)

(defun cp-read16 (off)
  (declare (type u32 off))
  (cond ((= off 0) (logior (aref *cp-regs* 0) #xC))
        ((< off #x80) (aref *cp-regs* (ash off -1)))
        (t (io-unknown +dev-cp+ off 16 0 0) 0)))

(defun cp-write16 (off v)
  (declare (type u32 off) (type u16 v))
  (if (< off #x80) (setf (aref *cp-regs* (ash off -1)) v) (io-unknown +dev-cp+ off 16 1 v))
  nil)

(defun pe-read16 (off)
  (declare (type u32 off))
  (if (< off #x80) (aref *pe-regs* (ash off -1)) (progn (io-unknown +dev-pe+ off 16 0 0) 0)))

(defun pe-write16 (off v)
  (declare (type u32 off) (type u16 v))
  (if (< off #x80) (setf (aref *pe-regs* (ash off -1)) v) (io-unknown +dev-pe+ off 16 1 v))
  nil)

(defun gx-fifo-write (bytes)
  "BYTES written to the graphics FIFO: counted, said the first time"
  (declare (type u32 bytes))
  (when (= *gx-bytes* 0)
    (say 1 "gx: the program writes to the graphics FIFO; GX is not described yet: no command runs, "
         "the bytes are counted (pc " (hex (wrap 32 (ppu-pc *cpu*)) 8) ")"))
  (setq *gx-bytes* (+ *gx-bytes* bytes))
  nil)
