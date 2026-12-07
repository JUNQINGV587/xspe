;;;; sem.lisp - AVM2 instruction semantics tests on synthetic programs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(defconstant +code+ #x10000)
(defvar *cpu* (make-avm2))
(declaim (type avm2 *cpu*))

(defun reset-cpu (cpu cend)
  (declare (type avm2 cpu) (type (unsigned-byte 32) cend))
  (dotimes (i 64)
    (setf (aref (avm2-tags cpu) i) 0 (aref (avm2-vals cpu) i) 0))
  (dotimes (i 16)
    (setf (aref (avm2-stags cpu) i) 0 (aref (avm2-svals cpu) i) 0))
  (setf (avm2-lp cpu) 0 (avm2-fl cpu) 8 (avm2-sp cpu) (+ 8 +link-slots+)
        (avm2-sc cpu) 0 (avm2-depth cpu) 0
        (avm2-pc cpu) +code+ (avm2-npc cpu) +code+ (avm2-cb cpu) +code+ (avm2-cend cpu) cend
        (avm2-abc cpu) 0 (avm2-mth cpu) 0
        (avm2-heap cpu) #x100000 (avm2-hend cpu) #x200000
        (avm2-exc cpu) 0 (avm2-xarg cpu) 0 (avm2-halt cpu) 0)
  (setf (avm2-globals cpu) (avm2-make-obj cpu 0 16))
  nil)

(defun show-state (cpu)
  (declare (type avm2 cpu))
  (host-write-string " exc=") (host-write-hex (avm2-exc cpu) 2)
  (host-write-string " halt=") (host-write-hex (avm2-halt cpu) 1)
  (host-write-string " ret=[") (host-write-udec (aref (avm2-tags cpu) 0))
  (host-write-string ":") (host-write-hex (aref (avm2-vals cpu) 0) 16)
  (host-write-string "]")
  (let ((lo (+ 8 +link-slots+))
        (hi (avm2-sp cpu)))
    (loop while (< lo hi) do
      (host-write-string " stk=[")
      (host-write-udec (aref (avm2-tags cpu) lo))
      (host-write-string ":")
      (host-write-hex (aref (avm2-vals cpu) lo) 16)
      (host-write-string "]")
      (setq lo (+ lo 1))))
  (host-newline)
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *avm2-cases*
    '(("arith" 100 ((pushbyte 10) (pushbyte 32) (add)
                    (pushbyte 5) (subtract_i) (pushbyte 2) (multiply_i) (returnvalue)))
      ("bit" 100 ((pushbyte #x3C) (pushbyte #x0F) (bitand)
                  (pushbyte 4) (lshift) (pushbyte 1) (bitor) (returnvalue)))
      ("loop" 200 ((pushbyte 0) (setlocal_1)
                   (pushbyte 1) (setlocal_2)
                   top
                   (getlocal_2) (pushbyte 6) (ifge done)
                   (getlocal_1) (getlocal_2) (add_i) (setlocal_1)
                   (inclocal_i 2)
                   (jump top)
                   done
                   (getlocal_1) (returnvalue)))
      ("switch" 100 ((pushbyte 1) (lookupswitch def (c0 c1 c2))
                     def (pushbyte 99) (returnvalue)
                     c0 (pushbyte 10) (returnvalue)
                     c1 (pushbyte 20) (returnvalue)
                     c2 (pushbyte 30) (returnvalue)))
      ("coerce" 100 ((pushbyte -5) (sxi8) (convert_u) (pushbyte 5) (add) (returnvalue)))
      ("slot" 100 ((newobject 0) (dup) (pushbyte 77) (setslot 1) (getslot 1) (returnvalue)))
      ("arr" 100 ((pushbyte 11) (pushbyte 22) (pushbyte 33) (newarray 3)
                  (dup) (pop) (typeof) (returnvalue))))))

(defmacro run-all-cases ()
  `(progn
     ,@(loop for (name steps code) in *avm2-cases*
             for bytes = (avm2-assemble code)
             collect `(let ((cpu *cpu*))
                        (reset-cpu cpu ,(+ +code+ (length bytes)))
                        ,@(loop for b in bytes for i from 0 collect `(mem-write 8 ,(+ +code+ i) ,b))
                        (avm2-run cpu ,steps)
                        (host-write-string ,(format nil "~A:" name))
                        (show-state cpu)))))

(define-entry main "main" ()
  (run-all-cases))

#-ctil (main)
