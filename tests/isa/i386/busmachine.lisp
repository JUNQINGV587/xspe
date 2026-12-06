;;;; busmachine.lisp - a machine's own memory map under the IA-32 guest (src/isa/i386/bus.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine in a package of its own (as src/sys/xbox is) defines the bus's accesses again: the
;;;; names are isa.i386's, exported, so its definitions are the ones the instructions, the x87's
;;;; images and the fetch call. Its map: an address with bit 31 set is the memory at the address
;;;; without it; 0xFD000000.. is a device whose reads give its offset and whose writes it counts.
;;;; A program loaded at 10000h runs from 80010000h:
;;;;   mov eax, [0x80020000]      A1 00 00 02 80
;;;;   mov [0xFD000010], eax      A3 10 00 00 FD
;;;;   mov ebx, [0xFD000024]      8B 1D 24 00 00 FD
;;;;   fld qword ptr [0x80020008] DD 05 08 00 02 80
;;;;   fstp qword ptr [0x20010]   DD 1D 10 00 02 00
;;;; With the flat definitions instead, the fetch at 80010000h reads 0 (ADD [EAX], AL) and the
;;;; device is plain memory.

(defpackage :test.i386bus (:use :cl :core :isa.i386))
(in-package :test.i386bus)

(defvar *dev-writes* 0)
(defvar *dev-last* 0)

(defun dev-p (a) (and (>= a #xFD000000) (< a #xFE000000)))
(defun ram (a) (logand a #x7FFFFFFF))

(defun i386-bus-read8 (a)
  (declare (type u32 a))
  (if (dev-p a) (ldb (byte 8 0) (- a #xFD000000)) (mem-read 8 (ram a) :le)))
(defun i386-bus-read16 (a)
  (declare (type u32 a))
  (if (dev-p a) (ldb (byte 16 0) (- a #xFD000000)) (mem-read 16 (ram a) :le)))
(defun i386-bus-read32 (a)
  (declare (type u32 a))
  (if (dev-p a) (- a #xFD000000) (mem-read 32 (ram a) :le)))
(defun i386-bus-read64 (a)
  (declare (type u32 a))
  (if (dev-p a) (- a #xFD000000) (mem-read 64 (ram a) :le)))
(defun i386-bus-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (if (dev-p a) (setq *dev-writes* (+ *dev-writes* 1) *dev-last* v) (mem-write 8 (ram a) v :le))
  nil)
(defun i386-bus-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (if (dev-p a) (setq *dev-writes* (+ *dev-writes* 1) *dev-last* v) (mem-write 16 (ram a) v :le))
  nil)
(defun i386-bus-write32 (a v)
  (declare (type u32 a) (type u32 v))
  (if (dev-p a) (setq *dev-writes* (+ *dev-writes* 1) *dev-last* v) (mem-write 32 (ram a) v :le))
  nil)
(defun i386-bus-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (if (dev-p a) (setq *dev-writes* (+ *dev-writes* 1) *dev-last* v) (mem-write 64 (ram a) v :le))
  nil)

(let ((cpu (make-i386)) (code '(#xA1 0 0 2 #x80 #xA3 #x10 0 0 #xFD #x8B #x1D #x24 0 0 #xFD
                                #xDD 5 8 0 2 #x80 #xDD #x1D #x10 0 2 0)))
  (i386-cache-flush)
  (loop for b in code for a from #x10000 do (mem-write 8 a b :le))
  (mem-write 32 #x20000 #x12345678 :le)
  (mem-write 64 #x20008 #x400921FB54442D18 :le)  ; pi
  (setf (i386-eip cpu) #x80010000)
  (let ((n 0) (st +i386-ok+))
    (loop while (and (= st +i386-ok+) (/= (i386-eip cpu) (+ #x80010000 (length code))) (< n 10))
          do (setq st (i386-step cpu) n (+ n 1)))
    (format t "~D steps, stop ~D, eip ~X~%" n st (i386-eip cpu))
    (format t "eax ~X, ebx ~X, device writes ~D (last ~X), the qword at 20010h ~X~%"
            (aref (i386-gprs cpu) 0) (aref (i386-gprs cpu) 3) *dev-writes* *dev-last*
            (mem-read 64 #x20010 :le))))
