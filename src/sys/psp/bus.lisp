;;;; bus.lisp - the PSP's memory map under the Allegrex's loads, stores and fetches (XSPE_MIPS_BUS).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every access drops the address's kernel and uncached bits (31 and 30,
;;;; and 29: the 0x2000_0000 mirror) and lands in the core's flat memory at
;;;; the address left when it is in the scratchpad, VRAM (its 2 MiB seen four
;;;; times up to 0480_0000h) or RAM (params.lisp) [PPSSPP] Core/MemMap.h;
;;;; any other address is a bus error: the CPU's exception (+exc-dbe+, a
;;;; fetch's +exc-ibe+), the address kept in *bus-fault-addr* for the run's
;;;; message. Devices (the GE's registers, the display's) are not described
;;;; here: their functions are the HLE's.

(in-package :sys.psp)

(declaim (type mips *cpu*) (type u32 *bus-fault-addr*))
(defparameter *cpu* (make-mips))
(defparameter *bus-fault-addr* 0)

;; the address A lands at, or #xFFFFFFFF when none
(defun psp-map (a)
  (declare (type u32 a))
  (let ((p (logand a #x1FFFFFFF)))
    (cond ((and (>= p +ram-base+) (< p +ram-end+)) p)
          ((and (>= p +vram-base+) (< p #x04800000)) (logand p #x041FFFFF))
          ((and (>= p +scratch-base+) (< p +scratch-end+)) p)
          (t #xFFFFFFFF))))

(defun bus-error (a)
  "a bus error on a data access of the CPU at A"
  (declare (type u32 a))
  (setf (mips-exc *cpu*) +exc-dbe+ *bus-fault-addr* a)
  0)

(defmacro define-bus-read (name bits)
  `(defun ,name (a)
     (declare (type u32 a))
     (let ((p (psp-map a)))
       (if (= p #xFFFFFFFF) (bus-error a) (mem-read ,bits p :le)))))
(define-bus-read mips-bus-read8 8)
(define-bus-read mips-bus-read16 16)
(define-bus-read mips-bus-read32 32)
(define-bus-read mips-bus-read64 64)
(define-bus-read mips-bus-read128 128)

(defun mips-bus-fetch32 (a)
  (declare (type u32 a))
  (let ((p (psp-map a)))
    (if (= p #xFFFFFFFF)
        (progn (setf (mips-exc *cpu*) +exc-ibe+ *bus-fault-addr* a) 0)
        (mem-read 32 p :le))))

;; a narrow store takes its own lanes of the data lines (src/isa/mips/bus.lisp)
(defun mips-bus-write8 (a lines)
  (declare (type u32 a lines))
  (let ((p (psp-map a)))
    (if (= p #xFFFFFFFF) (bus-error a) (mem-write 8 p (ldb (byte 8 (* 8 (logand a 3))) lines))))
  nil)
(defun mips-bus-write16 (a lines)
  (declare (type u32 a lines))
  (let ((p (psp-map a)))
    (if (= p #xFFFFFFFF) (bus-error a) (mem-write 16 p (ldb (byte 16 (* 8 (logand a 2))) lines) :le)))
  nil)
(defmacro define-bus-write (name bits type)
  `(defun ,name (a v)
     (declare (type u32 a) (type ,type v))
     (let ((p (psp-map a)))
       (if (= p #xFFFFFFFF) (bus-error a) (mem-write ,bits p v :le)))
     nil))
(define-bus-write mips-bus-write32 32 u32)
(define-bus-write mips-bus-write64 64 u64)
(define-bus-write mips-bus-write128 128 u128)
