;;;; defavm1.lisp - DEFAVM1 macro and stack access helpers for ISA.AVM1.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm1)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *avm1-defined* nil "mnemonics that have a DEFAVM1 definition"))

(defmacro push-tv (tag val)
  (let ((sp (gensym "SP")) (tg (gensym "TG")) (vl (gensym "VL")))
    `(let ((,sp (avm1-sp cpu)) (,tg ,tag) (,vl ,val))
       (setf (aref (avm1-tags cpu) ,sp) ,tg
             (aref (avm1-vals cpu) ,sp) ,vl
             (avm1-sp cpu) (wrap 16 (+ ,sp 1))))))

(defmacro stack-tag (off)
  `(aref (avm1-tags cpu) (wrap 16 (+ (avm1-sp cpu) ,off))))

(defmacro stack-val (off)
  `(aref (avm1-vals cpu) (wrap 16 (+ (avm1-sp cpu) ,off))))

(defmacro move-sp (delta)
  `(setf (avm1-sp cpu) (wrap 16 (+ (avm1-sp cpu) ,delta))))

(defmacro payload-len () `(mem 16 (+ (insn-pc) 1)))
(defmacro payload-ea () `(+ (insn-pc) 3))

(defmacro defavm1 (mnemonic &body body)
  (let* ((row (avm1-op mnemonic))
         (code (avm1-op-opcode row))
         (enc (format nil "~8,'0B" code)))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (pushnew ',(avm1-op-mnemonic row) *avm1-defined*))
       (definsn avm1 ,(avm1-op-mnemonic row) ,enc
         (:asm ,(string-downcase (symbol-name (avm1-op-mnemonic row))))
         ,@body))))
