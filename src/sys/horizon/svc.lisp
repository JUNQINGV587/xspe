;;;; svc.lisp - Horizon's SVC table at run time: names and flags by number, from the generated declarations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Made at transpile time from *SVC-DECLS* (svcdef.lisp, <build>/gen/svc.lisp):
;;;; a CASE on the number, no table at run time.

(in-package :sys.horizon)

(defmacro define-svc-functions ()
  `(progn
     (defun svc-say-name (n)
       "write SVC N's name (unknown when no SVC has that number)"
       (declare (type u32 n))
       (case n
         ,@(mapcar (lambda (d) `(,(first d) (host-write-string ,(third d)))) *svc-decls*)
         (t (host-write-string "unknown"))))
     (defun svc-known-p (n)
       "1 when an SVC has number N"
       (declare (type u32 n))
       (case n (,(mapcar #'first *svc-decls*) 1) (t 0)))
     (defun svc-stub-p (n)
       "1 when SVC N is a stub in hos.svc (Eden's custom-ABI SVCs, those no handler has)"
       (declare (type u32 n))
       (case n
         (,(or (mapcar #'first (remove-if-not (lambda (d) (member :stub (getf (fourth d) :flags))) *svc-decls*))
               '(-1))
          1)
         (t 0)))
     (defconstant +svc-count+ ,(length *svc-decls*))))

(define-svc-functions)

;;; ---- the trace -------------------------------------------------------------------------------

;; 1 at --log 4 and above (the machine's apply-options): a line for each IPC request and its reply
;; (src/sys/horizon/ipc/cmif.lisp), and for each svcBreak (kernel/thread.lisp). The trace only reads:
;; the run is the same with it on or off
(declaim (type (unsigned-byte 8) *horizon-trace*))
(defparameter *horizon-trace* 0)
