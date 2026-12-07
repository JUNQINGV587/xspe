;;;; last.lisp - after every body: the dispatch, the data's contents, the machine's hooks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :sys.xbox.kernel)

(define-kernel-dispatch)
(define-kdata-init)
(define-kdata-kind)

(defun xbox-export (ordinal)
  "a thunk slot of ORDINAL: a function's trap, or a datum's address in the kernel's part"
  (declare (type u32 ordinal))
  (let* ((n (logand ordinal #x1FF)) (k (kdata-kind n)))
    (declare (type u32 n k))
    (when (and (= k 2) (= (aref *kdata-said* n) 0))
      (setf (aref *kdata-said* n) 1)
      (host-write-string "kernel: the datum ") (say-export n)
      (say 0 " (ordinal " (udec n) ") has no contents yet: it reads 0"))
    (if (= k 0) (+ +trap-base+ (* 4 n)) (kdata-addr n))))

(defun xbox-kcall (c n)
  "the trap of export (or kernel trap) N, the thread's state C"
  (declare (type i386 c) (type u32 n))
  (clock-update)
  (kernel-call c n)
  nil)

(defun hle-vblank () "a vblank: the GPU's line is the bus's (bus.lisp, GPU-VBLANK), its routine obj.lisp's" nil)

(defun hle-say-summary ()
  (say 0 "kernel: " (udec *threads-made*) " threads made, " (udec *threads-live*) " live, " (udec *switches*)
       " switches, " (udec *timers-fired*) " timers fired, " (udec *dpcs-run*) " DPCs run, " (udec *isrs-run*)
       " interrupt routines run, " (udec *handles-live*) " handles open")
  (when (>= *fmt-verbose* 1)
    (dotimes (n 512)
      (unless (= (aref *k-calls* n) 0)
        (host-write-string "kernel: calls ") (say-export n)
        (say 1 " " (udec (aref *k-calls* n))))))
  (unless (= *k-refused* 0)
    (host-write-string "kernel: the run stopped at ") (say-export *k-refused*)
    (say 0 ""))
  nil)
