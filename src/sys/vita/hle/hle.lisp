;;;; hle.lisp - the HLE of the Vita's system libraries: functions by NID, their arguments where AAPCS32 puts them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defvhle "sceKernelDelayThread" (usec) body...)
;;;;
;;;; defines the HLE of the system function of that name. Its NID, its
;;;; arguments' types and places and its result's are the NID table's
;;;; (nidtab.lisp, generated from ScarletNX's .hook specs): each parameter is
;;;; bound to its argument, read where the procedure call standard put it
;;;; [AAPCS32] (a core register, an even pair of them, the stack above SP, an
;;;; S or D register), a 32-bit one as a u32 and a 64-bit one as a u64, and
;;;; the body's value is the result, in R0 (R0 and R1 for 64 bits, S0 or D0 for
;;;; a float). A body may name fewer parameters than the function has. CPU
;;;; is the A32 state. A function the table does not have is declared with its
;;;; NID and 32-bit arguments in the core registers and the stack:
;;;;
;;;;   (defvhle-nid #xC1727F59 "sceKernelGetStdin" () body...)
;;;;
;;;; (defvhle-todo "name" ...) names functions known to have no HLE yet: each
;;;; logs its first call and returns 0. Every Vita NID names one function
;;;; wherever it is imported from, so a function is found by its NID alone.
;;;;
;;;; This area is detachable (machine.cmake: an HLE area): the loader and the
;;;; CPU call it through hooks that do nothing without it (link.lisp's
;;;; hle-resolve and hle-variable, cpu.lisp's hle-call and the others), which
;;;; the area's last file defines again (define-vita-dispatch).

(in-package :sys.vita)

;;; ---- the floating-point registers ---------------------------------------------------------------
;;; S[n] is the low (n even) or high (n odd) word of D[n >> 1] (Arm ARM A2.6.1), as src/isa/a32's sreg
(declaim (notinline cpu-vfp-s cpu-vfp-d cpu-set-vfp-s cpu-set-vfp-d))
(defun cpu-vfp-s (cpu n)
  (declare (type arm cpu) (type u32 n))
  (let ((d (aref (arm-d cpu) (ash n -1))))
    (logand (if (logbitp 0 n) (ash d -32) d) #xFFFFFFFF)))
(defun cpu-vfp-d (cpu n) (declare (type arm cpu) (type u32 n)) (aref (arm-d cpu) n))
(defun cpu-set-vfp-s (cpu n v)
  (declare (type arm cpu) (type u32 n v))
  (let ((d (aref (arm-d cpu) (ash n -1))))
    (setf (aref (arm-d cpu) (ash n -1))
          (if (logbitp 0 n)
              (logior (logand d #xFFFFFFFF) (ash (logand v #xFFFFFFFF) 32))
              (logior (logand d #xFFFFFFFF00000000) (logand v #xFFFFFFFF))))
    nil))
(defun cpu-set-vfp-d (cpu n v)
  (declare (type arm cpu) (type u32 n) (type u64 v))
  (setf (aref (arm-d cpu) n) v)
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct (vhle-def (:conc-name vd-)) name nid index sym todo)
  (defvar *vhle-defs* nil "the HLE functions, newest first")

  (defun register-vhle (name nid todo)
    (let ((old (find nid *vhle-defs* :key #'vd-nid))
          (sym (intern (format nil "VHLE/~A" (string-upcase name)) :sys.vita)))
      (if old
          (progn (setf (vd-todo old) todo) old)
          (let ((d (make-vhle-def :name name :nid nid :sym sym :todo todo :index (length *vhle-defs*))))
            (push d *vhle-defs*)
            d))))

  (defun place-read (place type)
    "the form reading an argument of TYPE at PLACE"
    (let ((wide (member type '(:u64 :i64 :f64))))
      (ecase (first place)
        (:r `(aref (arm-r cpu) ,(second place)))
        (:rr `(logior (aref (arm-r cpu) ,(second place)) (ash (aref (arm-r cpu) ,(1+ (second place))) 32)))
        (:s `(cpu-vfp-s cpu ,(second place)))
        (:d `(cpu-vfp-d cpu ,(second place)))
        (:stack (if wide
                    `(mem-read 64 (wrap 32 (+ (aref (arm-r cpu) 13) ,(second place))) :le)
                    `(mem-read 32 (wrap 32 (+ (aref (arm-r cpu) 13) ,(second place))) :le))))))

  (defun result-write (place type v)
    "the forms writing the result V of TYPE at PLACE"
    (ecase (first place)
      (:r `(setf (aref (arm-r cpu) 0) (wrap 32 ,v)))
      (:rr `(let ((r (wrap 64 ,v)))
              (setf (aref (arm-r cpu) 0) (ldb (byte 32 0) r) (aref (arm-r cpu) 1) (ldb (byte 32 32) r))))
      (:s `(cpu-set-vfp-s cpu 0 (wrap 32 ,v)))
      (:d (progn type `(cpu-set-vfp-d cpu 0 (wrap 64 ,v)))))))

(defmacro defvhle (name params &body body)
  (let ((decl (vnid-decl-by-name name)))
    (unless decl (error "defvhle: ~A is not in the NID table (defvhle-nid gives its NID)" name))
    (destructuring-bind (nid fname family ret ret-place args variadic) decl
      (declare (ignore fname family variadic))
      ;; a spec that declares fewer arguments than the body names (ScarletNX's "f()" for a function it
      ;; answers without them): the rest are 32-bit, after the declared ones in R0-R3 and on the stack
      (when (> (length params) (length args))
        (unless (loop for a in args for i from 0 always (equal (third a) (list :r i)))
          (error "defvhle ~A: ~D parameters, the function has ~D" name (length params) (length args)))
        (setq args (append args (loop for i from (length args) below (length params)
                                      collect (list "a" :u32 (if (< i 4) (list :r i) (list :stack (* 4 (- i 4)))))))))
      (let ((d (register-vhle name nid nil)))
        `(defun ,(vd-sym d) (cpu)
           (declare (type arm cpu) (ignorable cpu))
           (let ,(loop for p in params for a in args
                       collect `(,p ,(place-read (third a) (second a))))
             (declare (ignorable ,@params))
             (let ((v (progn ,@body)))
               ;; a call that switched threads or blocked (thread.lisp) leaves the registers alone
               (when (= *cpu-pc-set* 0) ,(result-write ret-place ret 'v))))
           nil)))))

(defmacro defvhle-nid (nid name params &body body)
  (let ((d (register-vhle name nid nil)))
    `(defun ,(vd-sym d) (cpu)
       (declare (type arm cpu) (ignorable cpu))
       (let ,(loop for p in params for i from 0
                   collect `(,p ,(if (< i 4) `(aref (arm-r cpu) ,i) `(mem-read 32 (wrap 32 (+ (aref (arm-r cpu) 13) ,(* 4 (- i 4)))) :le))))
         (declare (ignorable ,@params))
         (let ((v (progn ,@body)))
           (when (= *cpu-pc-set* 0) (setf (aref (arm-r cpu) 0) (wrap 32 v)))))
       nil)))

(defmacro defvhle-todo (&rest names)
  (dolist (n names)
    (let ((decl (vnid-decl-by-name n)))
      (unless decl (error "defvhle-todo: ~A is not in the NID table" n))
      (register-vhle n (first decl) t)))
  nil)

;;; ---- the dispatch, generated once every defvhle is loaded -------------------------------------------

(declaim (type (simple-array u32 (4096)) *hle-calls*) (type u8 *hle-log*))
(defparameter *hle-calls* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *hle-log* 0)       ; 1: every HLE call

(defmacro define-vita-dispatch ()
  (let ((defs (reverse *vhle-defs*)))
    (when (> (length defs) +hle-max+) (error "more than ~D HLE functions" +hle-max+))
    `(progn
       (defconstant +hle-function-count+ ,(length defs))
       (defun hle-resolve (lib nid)
         (declare (type u32 lib nid) (ignorable lib))
         (case nid
           ,@(mapcar (lambda (d) `(,(vd-nid d) ,(vd-index d))) defs)
           (otherwise -1)))
       (defun hle-name (index)
         (declare (type u32 index))
         (case index
           ,@(mapcar (lambda (d) `(,(vd-index d) (host-write-string ,(vd-name d)))) defs)
           (otherwise (host-write-string "?")))
         nil)
       (defun hle-call (cpu index)
         (declare (type arm cpu) (type u32 index))
         (when (< index 4096) (setf (aref *hle-calls* index) (wrap 32 (+ (aref *hle-calls* index) 1))))
         (when (or (= *hle-log* 1) (>= *fmt-verbose* 3))
           (host-write-string "hle: ") (hle-name index) (host-write-string " (")
           (dotimes (i 4)
             (unless (= i 0) (host-write-string ", "))
             (host-write-hex (aref (arm-r cpu) i) 1))
           (host-write-string ") thread ") (host-write-udec *cur-thread*)
           (host-write-string " from ") (host-write-hex (aref (arm-r cpu) 14) 8)
           (host-newline))
         ;; a call made again after its wait timed out spends the flag (thread.lisp)
         (let ((seq (thread-wait-seq)) (th *cur-thread*))
           (case index
             ,@(mapcar (lambda (d)
                         `(,(vd-index d)
                           ,(if (vd-todo d)
                                `(progn (setq *hle-todo-calls* (+ *hle-todo-calls* 1))
                                        (when (= (aref *hle-calls* ,(vd-index d)) 1)
                                          (say 1 ,(format nil "hle: TODO ~A" (vd-name d))))
                                        (setf (aref (arm-r cpu) 0) 0))
                                `(,(vd-sym d) cpu))))
                       defs)
             (otherwise nil))
           (thread-call-done seq th))
         nil)
       (defun hle-write-calls ()
         ,@(mapcar (lambda (d)
                     `(let ((n (aref *hle-calls* ,(vd-index d))))
                        (when (> n 0) (say 0 "calls " (udec n) ,(format nil " ~A" (vd-name d))))))
                   defs)
         nil))))
