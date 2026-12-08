;;;; prog.lisp - synthetic AVM2 SWF executed through sys.flash (HLE and LLE).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :sys.flash)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *avm2-swf-data*
    (isa.avm2:avm2-swf-bytes
      (isa.avm2:avm2-abc-bytes
        :strings '("" "trace" "Math" "sqrt" "abs" "avm2 ok")
        :namespaces '((22 1))
        :multinames '((7 1 2) (7 1 3) (7 1 4) (7 1 5))
        :methods (list '(:nparams 0 :locals 4 :maxstack 8
                         :code ((findpropstrict 1)
                                (pushstring 6)
                                (callpropvoid 1 1)
                                (findpropstrict 1)
                                (getlex 2)
                                (pushbyte 9)
                                (callproperty 3 1)
                                (callpropvoid 1 1)
                                (findpropstrict 1)
                                (getlex 2)
                                (pushbyte -42)
                                (callproperty 4 1)
                                (callpropvoid 1 1)
                                (returnvoid))))))))

(defconstant +avm2-swf-size+ (length *avm2-swf-data*))
(defmacro define-avm2-swf ()
  `(progn
     (declaim (type (simple-array (unsigned-byte 8) (,+avm2-swf-size+)) *avm2-swf*))
     (defparameter *avm2-swf*
       (make-array ,+avm2-swf-size+ :element-type '(unsigned-byte 8) :initial-contents ',*avm2-swf-data*))))
(define-avm2-swf)

;; an LZMA-compressed SWF's header: 'ZWS', version 13, its length
(declaim (type (simple-array (unsigned-byte 8) (16)) *zws-swf*))
(defparameter *zws-swf*
  (make-array 16 :element-type '(unsigned-byte 8) :initial-contents '(90 87 83 13 16 0 0 0 0 0 0 0 0 0 0 0)))

(define-entry main "main" ()
  (put-table +rt-swf+ *avm2-swf* 0 +avm2-swf-size+)
  (when (and (= (rt-load +avm2-swf-size+) 1) (= (rt-start) 1))
    (rt-run 100000))
  (rt-report)
  (put-table +rt-swf+ *zws-swf* 0 16)
  (when (= (rt-load 16) 0)
    (rt-report)))

#-ctil (main)
