;;;; guest.lisp - guest code the HLE calls: a callback as the tail of an HLE function, then the HLE goes on.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The HLE cannot call guest code and wait for it inside a body: a callback
;;;; may block, switch threads or run long. So a function that must call the
;;;; guest (a network callback, a module's module_start, an NGS player's
;;;; callback) ends with a tail call (hle-tail-call): the guest function runs
;;;; on the calling thread with its arguments in R0-R3, the caller's stack,
;;;; and the kit's resume thunk as its return address (cpu.lisp, a thunk of
;;;; +K-HLE-FIRST+ and above). Its callee-saved registers (R4-R11, SP) are
;;;; the caller's still when it returns there [AAPCS32 5.1.1]; the thread's
;;;; top continuation (a kind, the HLE function's return address, two words)
;;;; then goes on (resume.lisp): it returns a value to the HLE function's
;;;; caller, or calls the guest again. A thread holds at most +CONT-DEPTH+
;;;; continuations (a callback that calls an HLE function that calls the
;;;; guest again).
;;;;
;;;; A fiber's entry has a thunk of its own (+K-FIBER-END+, fiber.lisp): when
;;;; it returns, its thread goes back to its own registers.

(in-package :sys.vita)

(defconstant +k-resume+ 4)          ; guest code the HLE called returned: the thread's top continuation
(defconstant +k-fiber-end+ 5)       ; a fiber's entry returned

;; the continuations' kinds (resume.lisp)
(defconstant +cont-plain+ 0)        ; the callback's R0 is the HLE function's result
(defconstant +cont-module-start+ 1) ; a module_start returned: its status kept, the module's UID returned
(defconstant +cont-module-stop+ 2)  ; a module_stop returned: the module unloaded when asked
(defconstant +cont-netctl+ 3)       ; a network state callback returned: the next one
(defconstant +cont-ngs+ 4)          ; an NGS player's callback returned: the update goes on

(defconstant +cont-depth+ 4)
(declaim (type (simple-array u32 (256)) *cont-kind* *cont-ret* *cont-a* *cont-b*)
         (type (simple-array u32 (64)) *cont-top*))
(defparameter *cont-kind* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *cont-ret* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *cont-a* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *cont-b* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *cont-top* (make-array 64 :element-type 'u32 :initial-element 0))

(defun hle-tail-call (addr ret kind a b a0 a1 a2 a3)
  "call the guest function at ADDR (bit 0: Thumb) with A0..A3 as the HLE function's tail: when it
   returns, continuation KIND goes on with A and B, and RET is where the HLE function returns to -> 1;
   0 when the thread holds +CONT-DEPTH+ continuations already (nothing is called: said)"
  (declare (type u32 addr ret kind a b a0 a1 a2 a3))
  (let* ((i *cur-thread*) (top (aref *cont-top* i)))
    (if (>= top +cont-depth+)
        (progn (say 0 "vita: thread " (udec i) " calls the guest from the HLE " (udec top) " deep: refused") 0)
        (let ((s (+ (* i +cont-depth+) top)))
          (setf (aref *cont-kind* s) kind (aref *cont-ret* s) ret (aref *cont-a* s) a (aref *cont-b* s) b
                (aref *cont-top* i) (+ top 1))
          (setf (gr 0) a0 (gr 1) a1 (gr 2) a2 (gr 3) a3 (gr 14) (kit-thunk +k-resume+))
          (cpu-jump addr)
          (setq *cpu-pc-set* 1)
          1))))
