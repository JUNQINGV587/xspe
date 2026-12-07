;;;; sem.lisp - AVM1 instruction semantics tests on synthetic programs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm1)

(defconstant +code+ #x10000)
(defvar *cpu* (make-avm1))
(declaim (type avm1 *cpu*))

(defun reset-cpu (cpu cend)
  (declare (type avm1 cpu) (type (unsigned-byte 32) cend))
  (dotimes (i 64)
    (setf (aref (avm1-tags cpu) i) 0 (aref (avm1-vals cpu) i) 0))
  (dotimes (i 16)
    (setf (aref (avm1-rtags cpu) i) 0 (aref (avm1-rvals cpu) i) 0))
  (setf (avm1-sp cpu) 0 (avm1-depth cpu) 0
        (avm1-pc cpu) +code+ (avm1-npc cpu) +code+ (avm1-cb cpu) +code+ (avm1-cend cpu) cend
        (avm1-cp cpu) 0 (avm1-cplen cpu) 0
        (avm1-heap cpu) #x100000 (avm1-hend cpu) #x200000
        (avm1-exc cpu) 0 (avm1-xarg cpu) 0 (avm1-halt cpu) 0)
  (setf (avm1-globals cpu) (avm1-make-obj cpu 16))
  nil)

(defun show-stack (cpu)
  (declare (type avm1 cpu))
  (host-write-string " exc=") (host-write-hex (avm1-exc cpu) 2)
  (host-write-string " halt=") (host-write-hex (avm1-halt cpu) 1)
  (host-write-string " sp=") (host-write-udec (avm1-sp cpu))
  (let ((n (avm1-sp cpu)))
    (dotimes (i n)
      (host-write-string " [")
      (host-write-udec (aref (avm1-tags cpu) i))
      (host-write-string ":")
      (host-write-hex (aref (avm1-vals cpu) i) 16)
      (host-write-string "]")))
  (host-newline)
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *avm1-cases*
    '(("arith" 100 ((action-push (:i32 10) (:i32 32)) (action-add2)
                    (action-push (:i32 5)) (action-subtract)
                    (action-push (:f64 2.0d0)) (action-multiply)
                    (action-end)))
      ("bit" 100 ((action-push (:i32 #xF0) (:i32 #x3C)) (action-bit-and)
                  (action-push (:i32 4)) (action-bit-lshift)
                  (action-end)))
      ("loop" 200 ((action-push (:i32 0)) (action-store-register 1) (action-pop)
                   (action-push (:i32 1)) (action-store-register 2) (action-pop)
                   top
                   (action-push (:reg 2) (:i32 5)) (action-greater) (action-if done)
                   (action-push (:reg 1) (:reg 2)) (action-add2) (action-store-register 1) (action-pop)
                   (action-push (:reg 2)) (action-increment) (action-to-integer) (action-store-register 2) (action-pop)
                   (action-jump top)
                   done
                   (action-push (:reg 1)) (action-end)))
      ("str" 100 ((action-constant-pool "hello" " world" "hello world")
                  (action-push (:c8 0) (:c8 1)) (action-string-add)
                  (action-push-duplicate) (action-string-length) (action-stack-swap)
                  (action-push (:c8 2)) (action-string-equals)
                  (action-end)))
      ("fn" 200 ((action-define-function "sq" ("x")
                   ((action-push (:str "x")) (action-get-variable)
                    (action-push-duplicate) (action-multiply) (action-return)))
                 (action-push (:i32 7) (:i32 1) (:str "sq")) (action-call-function)
                 (action-end)))
      ("obj" 200 ((action-push (:str "a") (:i32 11) (:str "b") (:i32 22) (:i32 2))
                  (action-init-object)
                  (action-push-duplicate) (action-push (:str "b")) (action-get-member)
                  (action-stack-swap) (action-pop)
                  (action-end))))))

(defmacro run-all-cases ()
  `(progn
     ,@(loop for (name steps code) in *avm1-cases*
             for bytes = (avm1-assemble code)
             collect `(let ((cpu *cpu*))
                        (reset-cpu cpu ,(+ +code+ (length bytes)))
                        ,@(loop for b in bytes for i from 0 collect `(mem-write 8 ,(+ +code+ i) ,b))
                        (avm1-run cpu ,steps)
                        (host-write-string ,(format nil "~A:" name))
                        (show-stack cpu)))))

(define-entry main "main" ()
  (run-all-cases))

#-ctil (main)
