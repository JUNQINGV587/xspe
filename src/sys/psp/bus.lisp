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

;;; ---- code lines (the recompiler) -------------------------------------------------------------
;; A recompiler (src/rec/psp.lisp) translates the CPU's code from RAM; what it translated must not change under
;; it. It marks the 256-byte lines of RAM it read code from (*CODE-LINES*); a store of the CPU into a marked line
;; unmarks it and queues it (*CODE-DIRTY*), and the recompiler drops the blocks that may hold its code before it
;; runs another (all of them when more lines were written than the queue holds: *CODE-OVERFLOW*), as the PS1's
;; (src/sys/ps1/sched.lisp). The HLE's stores count as the CPU's (HLE-WRITE): a message pipe copies what a program
;; gives it, and a new thread's stack may be where code ran. The loader writes its code before the CPU runs. A
;; build whose CPU runs in its interpreter only (the interp switch) has none of this.
(defconstant +code-queue+ 64)
(declaim (type (simple-array u8 (131072)) *code-lines*) (type (simple-array u32 (64)) *code-dirty*)
         (type u8 *code-ndirty* *code-overflow*))
(defparameter *code-lines* (make-array 131072 :element-type '(unsigned-byte 8) :initial-element 0)
  "1 for each 256-byte line of RAM (32 MiB) a recompiled block holds code of")
(defparameter *code-dirty* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0)
  "the marked lines written since the recompiler last looked")
(defparameter *code-ndirty* 0)
(defparameter *code-overflow* 0 "1: more lines were written than *CODE-DIRTY* holds")

(defun code-line-check (p)
  "the CPU stored at physical P (RAM, VRAM or the scratchpad: only RAM holds blocks)"
  (declare (type u32 p))
  (when (and (>= p +ram-base+) (< p +ram-end+))
    (let ((ln (ash (- p +ram-base+) -8)))
      (when (/= (aref *code-lines* ln) 0)
        (setf (aref *code-lines* ln) 0)
        (if (< *code-ndirty* +code-queue+)
            (progn (setf (aref *code-dirty* *code-ndirty*) ln)
                   (setq *code-ndirty* (+ *code-ndirty* 1)))
            (setq *code-overflow* 1)))))
  nil)

(defmacro code-write (p)
  "the CPU stored at physical P (above)"
  `(build-case (:interp nil) (t (code-line-check ,p))))

(defmacro hle-write (bits p v &rest order)
  "the HLE stores V, BITS wide, at physical P, as MEM-WRITE: on code a block holds, as a CPU store (above)"
  (let ((q (gensym "P")))
    `(let ((,q (wrap 32 ,p)))
       (code-write ,q)
       ,@(when (> bits 8) `((code-write (wrap 32 (+ ,q ,(1- (ash bits -3)))))))
       (mem-write ,bits ,q ,v ,@order))))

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
    (if (= p #xFFFFFFFF) (bus-error a) (progn (code-write p) (mem-write 8 p (ldb (byte 8 (* 8 (logand a 3))) lines)))))
  nil)
(defun mips-bus-write16 (a lines)
  (declare (type u32 a lines))
  (let ((p (psp-map a)))
    (if (= p #xFFFFFFFF) (bus-error a) (progn (code-write p) (mem-write 16 p (ldb (byte 16 (* 8 (logand a 2))) lines) :le))))
  nil)
(defmacro define-bus-write (name bits type)
  `(defun ,name (a v)
     (declare (type u32 a) (type ,type v))
     (let ((p (psp-map a)))
       (if (= p #xFFFFFFFF) (bus-error a) (progn (code-write p) (mem-write ,bits p v :le))))
     nil))
(define-bus-write mips-bus-write32 32 u32)
(define-bus-write mips-bus-write64 64 u64)
(define-bus-write mips-bus-write128 128 u128)
