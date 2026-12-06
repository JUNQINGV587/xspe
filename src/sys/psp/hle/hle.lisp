;;;; hle.lisp - the HLE of the PSP's kernel and libraries: functions by NID, their arguments in a0-a3 and t0-t3.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defphle #x42EC03AC "sceIoWrite" (fd data size) body...)
;;;; defines the HLE of the function of that NID (its name pspsdk's stub
;;;; [PSPSDK]); each parameter is bound to its argument, a u32 read where the
;;;; PSP's calling convention puts the first eight (a0-a3, then t0-t3), and
;;;; the body's value is the result, in v0 ((phle-result64 v) a 64-bit one in
;;;; v0 and v1). A function that switches threads (a wait, an exit) says so
;;;; with HLE-SWITCHED: its result was written before the switch. An import
;;;; with no HLE says so at its first call, by NID and library, and returns 0
;;;; (counted: the run's summary).

(in-package :sys.psp)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *phle-defs* nil "(nid name function arity), newest first"))

(declaim (type u8 *hle-switched*) (type u32 *hle-unknown-calls*) (type u64 *hle-hi*))
(defparameter *hle-switched* 0)
(defparameter *hle-unknown-calls* 0)
(defparameter *hle-hi* 0)             ; v1, for a 64-bit result

(defmacro defphle (nid name (&rest args) &body body)
  (let ((sym (intern (format nil "PHLE-~:@(~A~)" name) :sys.psp)))
    (setq *phle-defs* (cons (list nid name sym (length args)) (remove nid *phle-defs* :key #'first)))
    `(defun ,sym (,@args)
       (declare (type u32 ,@args) (ignorable ,@args))
       ,@body)))

;; a 64-bit result: its high word to v1
(defmacro phle-result64 (v) `(let ((x ,v)) (setq *hle-hi* (ash x -32)) (wrap 32 x)))

;; the current thread waits: v0 (its result when it wakes) written now, its context kept, another
;; scheduled (cpu.lisp)
(defun hle-wait (kind id wake)
  (declare (type u8 kind) (type u32 id) (type u64 wake))
  (setf (aref (mips-gpr *cpu*) 2) 0)
  (th-save-current)
  (setf (aref *th-state* *th-cur*) +th-waiting+ (aref *th-wait* *th-cur*) kind (aref *th-wait-id* *th-cur*) id
        (aref *th-wake* *th-cur*) wake)
  (setq *hle-switched* 1)
  (th-schedule)
  0)
