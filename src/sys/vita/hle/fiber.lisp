;;;; fiber.lisp - SceFiber: user-mode coroutines, each a register set and a stack that runs on a thread.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A fiber is a context that a thread runs in place of its own until the
;;;; fiber returns to it [VITAHEADERS psp2/fiber.h; SCARLETNX
;;;; src/vita/hle/fiber.c]. sceFiberRun keeps the thread's context and loads
;;;; the fiber's: its entry (argOnInitialize, argOnRunTo) the first time, else
;;;; where its last sceFiberReturnToThread or sceFiberSwitch left it, which
;;;; then returns 0 after argOnRunTo is written where that call asked.
;;;; sceFiberReturnToThread keeps the fiber's context and loads the thread's:
;;;; its sceFiberRun returns 0, argOnReturn written where it asked.
;;;; sceFiberSwitch goes from one fiber to another on the same thread. An entry
;;;; that returns (+K-FIBER-END+) ends the fiber: the thread's own context
;;;; again, and the fiber starts at its entry when run again.
;;;;
;;;; A context is what a thread switch keeps (thread.lisp): R0-R14, the pc
;;;; and CPSR, D0-D31 and FPSCR; the exclusive monitor is cleared at each
;;;; switch. A context is taken inside the call, so its pc is the call's
;;;; return address (LR, its bit 0 the Thumb state). A fiber's stack is the
;;;; context buffer the game gave at its initialisation, or, with none, the
;;;; stack of the thread that runs it (its SP at sceFiberRun).
;;;;
;;;; The game's SceFiber (128 bytes, 8-aligned) holds "FIBR" and the fiber's
;;;; row here; the rest stays zero. Errors: SCE_FIBER_ERROR_NULL #x80590001,
;;;; ALIGNMENT 2, RANGE 3, INVALID 4, PERMISSION 5, STATE 6, BUSY 7.

(in-package :sys.vita)

(defconstant +max-fibers+ 128)
(defconstant +fiber-magic+ #x52424946)     ; "FIBR"
(defconstant +fiber-err-null+ #x80590001)
(defconstant +fiber-err-range+ #x80590003)
(defconstant +fiber-err-invalid+ #x80590004)
(defconstant +fiber-err-permission+ #x80590005)
(defconstant +fiber-err-state+ #x80590006)
(defconstant +fiber-err-busy+ #x80590007)

;;; ---- contexts -----------------------------------------------------------------------------------

;; (define-context-store NAME N): N contexts of the CPU (*NAME-R* ...), NAME-SAVE (i pc cpsr) keeps the
;; CPU's registers as context I with the given pc and CPSR, NAME-LOAD (i) loads context I into the CPU
(defmacro define-context-store (name n)
  (flet ((sym (fmt) (intern (format nil fmt (symbol-name name)) :sys.vita)))
    (let ((r (sym "*~A-R*")) (pc (sym "*~A-PC*")) (cpsr (sym "*~A-CPSR*")) (d (sym "*~A-D*"))
          (fpscr (sym "*~A-FPSCR*")) (tp (sym "*~A-TP*")))
      `(progn
         (declaim (type (simple-array u32 (,(* n 16))) ,r) (type (simple-array u64 (,(* n 32))) ,d)
                  (type (simple-array u32 (,n)) ,pc ,cpsr ,fpscr ,tp))
         (defparameter ,r (make-array ,(* n 16) :element-type 'u32 :initial-element 0))
         (defparameter ,d (make-array ,(* n 32) :element-type 'u64 :initial-element 0))
         (defparameter ,pc (make-array ,n :element-type 'u32 :initial-element 0))
         (defparameter ,cpsr (make-array ,n :element-type 'u32 :initial-element 0))
         (defparameter ,fpscr (make-array ,n :element-type 'u32 :initial-element 0))
         (defparameter ,tp (make-array ,n :element-type 'u32 :initial-element 0))
         (defun ,(sym "~A-SAVE") (i pcv cpsrv)
           (declare (type u32 i pcv cpsrv))
           (let ((c *cpu*))
             (dotimes (k 15) (setf (aref ,r (+ (* i 16) k)) (aref (arm-r c) k)))
             (dotimes (k 32) (setf (aref ,d (+ (* i 32) k)) (aref (arm-d c) k)))
             (setf (aref ,pc i) pcv (aref ,cpsr i) cpsrv (aref ,fpscr i) (arm-fpscr c) (aref ,tp i) *tpidruro*))
           nil)
         (defun ,(sym "~A-LOAD") (i)
           (declare (type u32 i))
           (let ((c *cpu*))
             (dotimes (k 15) (setf (aref (arm-r c) k) (aref ,r (+ (* i 16) k))))
             (dotimes (k 32) (setf (aref (arm-d c) k) (aref ,d (+ (* i 32) k))))
             (setf (arm-pc c) (aref ,pc i) (arm-cpsr c) (aref ,cpsr i) (arm-fpscr c) (aref ,fpscr i))
             (cpu-set-tpidruro c (aref ,tp i))
             (arm-clear-exclusive c))
           nil)))))

(define-context-store fib 128)             ; each fiber's, while it does not run
(define-context-store own 64)              ; each thread's own, while it runs a fiber

(defun lr-cpsr (lr)
  "the CPSR to return to LR: the current one with LR's bit 0 as the Thumb bit"
  (declare (type u32 lr))
  (logior (logand (arm-cpsr *cpu*) (lognot #x20)) (if (logbitp 0 lr) #x20 0)))

;;; ---- the fibers -------------------------------------------------------------------------------

(defmacro define-fiber-table (type &rest names)
  `(progn
     (declaim (type (simple-array ,type (,+max-fibers+)) ,@names))
     ,@(mapcar (lambda (n) `(defparameter ,n (make-array ,+max-fibers+ :element-type ',type :initial-element 0)))
               names)))
;; the game's SceFiber (0: a free row), entry, argument, context buffer and size, name; started (1 once
;; its entry ran); running (the thread + 1 that runs it); in-out (where its next run writes argOnRunTo)
(define-fiber-table u32 *fib-addr* *fib-entry* *fib-arg* *fib-ctx* *fib-ctx-size* *fib-name* *fib-started*
  *fib-running* *fib-inout*)
(declaim (type (simple-array u32 (64)) *thr-fiber* *thr-fiber-out*))
(defparameter *thr-fiber* (make-array 64 :element-type 'u32 :initial-element 0))     ; the fiber + 1 it runs
(defparameter *thr-fiber-out* (make-array 64 :element-type 'u32 :initial-element 0)) ; its sceFiberRun's argOnRun

(defun fiber-of (addr)
  "the row of the fiber whose SceFiber is at ADDR, or +MAX-FIBERS+"
  (declare (type u32 addr))
  (if (or (= addr 0) (/= (mem-read 32 addr :le) +fiber-magic+))
      +max-fibers+
      (let ((i (mem-read 32 (+ addr 4) :le)))
        (if (and (< i +max-fibers+) (= (aref *fib-addr* i) addr)) i +max-fibers+))))

(defun fiber-error (addr)
  "the error for a fiber that FIBER-OF does not know"
  (declare (type u32 addr))
  (if (= addr 0) +fiber-err-null+ +fiber-err-invalid+))

(defun fiber-init (addr name entry arg ctx size)
  "_sceFiberInitializeImpl: a context buffer and its size are both given or both 0 (then the fiber runs
   on its thread's stack)"
  (declare (type u32 addr name entry arg ctx size))
  (cond ((or (= addr 0) (= entry 0) (= name 0)) +fiber-err-null+)
        ((and (/= size 0) (< size 512)) +fiber-err-range+)
        ((or (/= (logand addr 7) 0) (/= (logand ctx 7) 0) (/= (logand size 7) 0) (/= (if (= ctx 0) 0 1) (if (= size 0) 0 1)))
         +fiber-err-invalid+)
        (t
         (let ((f +max-fibers+))
           (declare (type u32 f))
           (dotimes (i +max-fibers+) (when (and (= f +max-fibers+) (= (aref *fib-addr* i) 0)) (setq f i)))
           (if (= f +max-fibers+)
               +fiber-err-invalid+
               (progn
                 (setf (aref *fib-addr* f) addr (aref *fib-entry* f) entry (aref *fib-arg* f) arg (aref *fib-ctx* f) ctx
                       (aref *fib-ctx-size* f) size (aref *fib-name* f) name (aref *fib-started* f) 0
                       (aref *fib-running* f) 0 (aref *fib-inout* f) 0)
                 (guest-zero addr 128)
                 (mem-write 32 addr +fiber-magic+ :le)
                 (mem-write 32 (+ addr 4) f :le)
                 0))))))

(defvhle "_sceFiberInitializeImpl" (addr name entry arg ctx size params) (fiber-init addr name entry arg ctx size))
(defvhle "_sceFiberInitializeWithInternalOptionImpl" (addr name entry arg ctx size) (fiber-init addr name entry arg ctx size))

(defvhle "sceFiberFinalize" (addr)
  (let ((f (fiber-of addr)))
    (cond ((= f +max-fibers+) (fiber-error addr))
          ((/= (aref *fib-running* f) 0) +fiber-err-state+)
          (t (guest-zero addr 8) (setf (aref *fib-addr* f) 0) 0))))

(defvhle "sceFiberOptParamInitialize" (out)
  (if (= out 0) +fiber-err-null+ (progn (guest-zero out 128) 0)))

;; SceFiberInfo (#x170 bytes): entry, argOnInitialize, addrContext, sizeContext, name (32)
(defvhle "sceFiberGetInfo" (addr out)
  (let ((f (fiber-of addr)))
    (cond ((= f +max-fibers+) (fiber-error addr))
          ((= out 0) +fiber-err-null+)
          (t (guest-zero out #x170)
             (mem-write 32 out (aref *fib-entry* f) :le)
             (mem-write 32 (+ out 4) (aref *fib-arg* f) :le)
             (mem-write 32 (+ out 8) (aref *fib-ctx* f) :le)
             (mem-write 32 (+ out 12) (aref *fib-ctx-size* f) :le)
             (guest-move (+ out 16) (aref *fib-name* f) (cstr-len (aref *fib-name* f) 31))
             0))))

(defvhle "sceFiberGetSelf" (out)
  (let ((t1 (aref *thr-fiber* *cur-thread*)))
    (cond ((= out 0) +fiber-err-null+)
          ((= t1 0) +fiber-err-permission+)
          (t (mem-write 32 out (aref *fib-addr* (- t1 1)) :le) 0))))

(defun fiber-enter (f to sp)
  "the current thread runs fiber F: its entry with argOnInitialize and TO on its context buffer (else at
   SP) the first time, else where it left off, TO written where it asked"
  (declare (type u32 f to sp))
  (setf (aref *thr-fiber* *cur-thread*) (+ f 1) (aref *fib-running* f) (+ *cur-thread* 1))
  (if (= (aref *fib-started* f) 0)
      (let ((c *cpu*) (entry (aref *fib-entry* f)))
        (dotimes (k 15) (setf (aref (arm-r c) k) 0))
        (setf (gr 0) (aref *fib-arg* f) (gr 1) to
              (gr 13) (logand (if (= (aref *fib-ctx* f) 0) sp (+ (aref *fib-ctx* f) (aref *fib-ctx-size* f))) #xFFFFFFF8)
              (gr 14) (kit-thunk +k-fiber-end+)
              (aref *fib-started* f) 1)
        (cpu-jump entry))
      (progn
        (fib-load f)
        (unless (= (aref *fib-inout* f) 0) (mem-write 32 (aref *fib-inout* f) to :le))))
  (setq *cpu-pc-set* 1)
  0)

(defun fiber-run (addr to out)
  "sceFiberRun from the thread's own context"
  (declare (type u32 addr to out))
  (let ((f (fiber-of addr)) (i *cur-thread*))
    (cond ((= f +max-fibers+) (fiber-error addr))
          ((/= (aref *thr-fiber* i) 0) +fiber-err-permission+)
          ((/= (aref *fib-running* f) 0) +fiber-err-busy+)
          (t (let ((lr (gr 14)) (sp (gr 13)))
               (own-save i (logand lr #xFFFFFFFE) (lr-cpsr lr))
               (setf (aref *own-r* (* i 16)) 0 (aref *thr-fiber-out* i) out)
               (fiber-enter f to sp))))))

(defvhle "sceFiberRun" (addr to out) (fiber-run addr to out))

;; _sceFiberAttachContextAndRun and ...AndSwitch: the context buffer given now, then run or switch. Their
;; arguments as vita-headers' SceFiber.yml names them, the order (fiber, addrContext, sizeContext,
;; argOnRunTo, argOnRun) (unverified: no header declares them)
(defun fiber-attach (addr ctx size)
  (declare (type u32 addr ctx size))
  (let ((f (fiber-of addr)))
    (when (and (< f +max-fibers+) (= (aref *fib-started* f) 0) (/= ctx 0) (>= size 512))
      (setf (aref *fib-ctx* f) (logand ctx #xFFFFFFF8) (aref *fib-ctx-size* f) (logand size #xFFFFFFF8)))
    nil))
(defvhle "_sceFiberAttachContextAndRun" (addr ctx size to out) (fiber-attach addr ctx size) (fiber-run addr to out))

(defun fiber-leave (f lr)
  "the running fiber F's context kept, to go on at LR returning 0"
  (declare (type u32 f lr))
  (fib-save f (logand lr #xFFFFFFFE) (lr-cpsr lr))
  (setf (aref *fib-r* (* f 16)) 0 (aref *fib-running* f) 0)
  nil)

(defun fiber-back (value)
  "the current thread's own context again, its sceFiberRun returning 0 with VALUE written where it asked"
  (declare (type u32 value))
  (let ((i *cur-thread*))
    (setf (aref *thr-fiber* i) 0)
    (unless (= (aref *thr-fiber-out* i) 0) (mem-write 32 (aref *thr-fiber-out* i) value :le))
    (own-load i)
    (setq *cpu-pc-set* 1)
    0))

(defvhle "sceFiberReturnToThread" (value out)
  (let ((t1 (aref *thr-fiber* *cur-thread*)))
    (if (= t1 0)
        +fiber-err-permission+
        (let ((f (- t1 1)))
          (fiber-leave f (gr 14))
          (setf (aref *fib-inout* f) out)
          (fiber-back value)))))

(defun fiber-switch (addr to out)
  "sceFiberSwitch: from the running fiber to another, on the same thread"
  (declare (type u32 addr to out))
  (let ((f (fiber-of addr)) (t1 (aref *thr-fiber* *cur-thread*)))
    (cond ((= f +max-fibers+) (fiber-error addr))
          ((= t1 0) +fiber-err-permission+)
          ((/= (aref *fib-running* f) 0) +fiber-err-busy+)
          (t (fiber-leave (- t1 1) (gr 14))
             (setf (aref *fib-inout* (- t1 1)) out)
             ;; a context-less fiber runs on the thread's own stack, as at its sceFiberRun
             (fiber-enter f to (aref *own-r* (+ (* *cur-thread* 16) 13)))))))

(defvhle "sceFiberSwitch" (addr to out) (fiber-switch addr to out))
(defvhle "_sceFiberAttachContextAndSwitch" (addr ctx size to out) (fiber-attach addr ctx size) (fiber-switch addr to out))

(defun fiber-ended ()
  "a fiber's entry returned (its kit thunk): it starts at its entry when run again, and its thread
   goes back to its own context; a thread that runs no fiber ends"
  (let ((t1 (aref *thr-fiber* *cur-thread*)))
    (if (= t1 0)
        (thread-returned)
        (progn
          (setf (aref *fib-started* (- t1 1)) 0 (aref *fib-running* (- t1 1)) 0)
          (fiber-back 0))))
  nil)
