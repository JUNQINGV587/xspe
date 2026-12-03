;;;; vrdefs.lisp - the VR4300's definitions its other files use: Status's bits, the mode, coprocessor usability, physical accesses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translated from [AETHER64] include/aether64/r4300.h (the Status and
;;;; Cause fields) and src/cpu/cpu_internal.h (cpu_kernel_mode,
;;;; cpu_cop_usable), interp.c (allow_64bit); [VR4300UM] ch. 6 "Exception
;;;; Processing" for the fields. Loaded before mips1.lisp when vr4300 is a
;;;; model (files.cmake): the shared bodies expand these macros.
;;;;
;;;; LLE only (src/sys/n64/README.md, "HLE and LLE"; grep ';; LLE:'):
;;;;   - COP0 unusable in user and supervisor mode with Status.CU0 clear
;;;;     (WITH-COP 0): commercial games run in kernel mode. (The 64-bit
;;;;     operations reserved in 32-bit user mode, OP64, are mips3.lisp's.)

(in-package :isa.mips)

;;; ---- Status and Cause ([AETHER64] r4300.h) -----------------------------------------

(defconstant +vr-ie+ #x1)               ; interrupts enabled
(defconstant +vr-exl+ #x2)              ; exception level
(defconstant +vr-erl+ #x4)              ; error level
(defconstant +vr-ksu+ #x18)             ; 0 kernel, 1 supervisor, 2 user
(defconstant +vr-ux+ #x20)              ; 64-bit addressing in user mode
(defconstant +vr-sx+ #x40)              ; in supervisor mode
(defconstant +vr-kx+ #x80)              ; in kernel mode
(defconstant +vr-bev+ #x400000)         ; the bootstrap vectors
(defconstant +vr-re+ #x2000000)         ; reverse endian in user mode
(defconstant +vr-fr+ #x4000000)         ; 32 FPRs of 64 bits
(defconstant +vr-cu0+ #x10000000)       ; COP0 usable (CU1 << 1 ...)
(defconstant +vr-bd+ #x80000000)        ; Cause.BD
(defconstant +vr-ip7+ #x8000)           ; Cause.IP7, the timer

;; the Status register (COP0 12) and Cause (13), 32 bits
(defmacro vr-status () '(aref (mips-cop0 cpu) 12))
(defmacro vr-cause () '(aref (mips-cop0 cpu) 13))

(defun vr4300-mode (status)
  "the privilege mode of STATUS: 0 kernel (KSU 0, or EXL or ERL), 1
   supervisor, 2 user (KSU 3, undefined, is user)"
  (declare (type (unsigned-byte 32) status))
  (cond ((/= (logand status (logior +vr-exl+ +vr-erl+)) 0) 0)
        ((= (logand status +vr-ksu+) 0) 0)
        ((= (logand status +vr-ksu+) 8) 1)
        (t 2)))

(defun vr4300-wide-p (status)
  "is 64-bit addressing on in STATUS's mode (KX, SX or UX)"
  (declare (type (unsigned-byte 32) status))
  (case (vr4300-mode status)
    (0 (/= (logand status +vr-kx+) 0))
    (1 (/= (logand status +vr-sx+) 0))
    (t (/= (logand status +vr-ux+) 0))))

;; (with-cop n body...): BODY when coprocessor N is usable (Status.CUn),
;; else a coprocessor unusable exception with Cause.CE N. COP0 is also
;; usable in kernel mode ([AETHER64] cpu_cop_usable).
(defmacro with-cop (n &body body)
  (let ((body1 (if (cdr body) `(progn ,@body) (car body))))
    (if (= n 0)
        `(build-case (:hle ,body1)
                     ;; LLE: COP0 refused in user or supervisor mode (games run in kernel mode)
                     (t (if (or (/= (logand (vr-status) +vr-cu0+) 0) (= (vr4300-mode (vr-status)) 0))
                            ,body1
                            (raise :cop-unusable :unit 0))))
        `(if (/= (logand (vr-status) ,(ash +vr-cu0+ n)) 0)
             ,body1
             (raise :cop-unusable :unit ,n)))))

;;; ---- physical memory ------------------------------------------------------------------
;;;
;;; What the VR4300 reads and writes at a physical address outside an
;;; instruction's MEM (its fetch, its cache lines): the machine's bus
;;; (bus.lisp), else the flat memory, big-endian.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vr-bus-fn (dir n)
    "the machine's bus function DIR (READ or WRITE) of N bits"
    (intern (format nil "~A-~A~D" (symbol-name *mips-bus*) dir n) (symbol-package *mips-bus*))))

(defmacro vr-phys-read (n a)
  (if *mips-bus*
      `(,(vr-bus-fn "READ" n) (wrap 32 ,a))
      `(mem-read ,n (wrap 32 ,a) :be)))

(defmacro vr-phys-write (n a v)
  (if *mips-bus*
      `(,(vr-bus-fn "WRITE" n) (wrap 32 ,a) (wrap ,n ,v))
      `(mem-write ,n (wrap 32 ,a) ,v :be)))
