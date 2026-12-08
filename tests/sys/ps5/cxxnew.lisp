;;;; cxxnew.lisp - the C++ library's operators new and delete on the HLE's one heap.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each form of [CXX17] 21.6.2 a PS5 game imports: a block from operator new freed by the sized
;;;; delete (_ZdlPvm) is the heap's again (the next new of its size gets it back); the aligned new
;;;; gives a 256-aligned block; the nothrow forms. Each line: the call, then a check.

(in-package :sys.orbis)

(defmacro t-call (f a0 a1 a2)
  `(let ((c *cpu*))
     (setf (gpr 7) ,a0 (gpr 6) ,a1 (gpr 2) ,a2 (gpr 0) #xDEAD)
     (,f c)
     (gpr 0)))

(define-entry main "main" ()
  (stage-reset)
  (let ((a (t-call hle/_znwm #x58 0 0)) (b 0))
    (declare (type u64 a b))
    (say 0 "_Znwm 0x58: nonzero " (udec (if (/= a 0) 1 0)))
    (t-call hle/_zdlpvm a #x58 0)
    (setq b (t-call hle/_znwm #x58 0 0))
    (say 0 "_ZdlPvm then _Znwm 0x58: the same block " (udec (if (= a b) 1 0)))
    (t-call hle/_zdlpvrkst9nothrow_t b 0 0)
    (setq a (t-call hle/_znwmst11align_val_t #x40 #x100 0))
    (say 0 "_ZnwmSt11align_val_t 0x40 0x100: aligned " (udec (if (and (/= a 0) (= (logand a #xFF) 0)) 1 0)))
    (t-call hle/_zdlpvmst11align_val_t a #x40 #x100)
    (setq a (t-call hle/_znamrkst9nothrow_t #x20 0 0))
    (say 0 "_ZnamRKSt9nothrow_t 0x20: nonzero " (udec (if (/= a 0) 1 0)))
    (t-call hle/_zdapvm a #x20 0))
  nil)
#-ctil (main)
