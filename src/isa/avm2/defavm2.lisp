;;;; defavm2.lisp - DEFAVM2 macro and stack/ABC operand helpers for ISA.AVM2.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *avm2-defined* nil "mnemonics that have a DEFAVM2 definition"))

(defmacro push-tv (tag val)
  (let ((sp (gensym "SP")) (tg (gensym "TG")) (vl (gensym "VL")))
    `(let ((,sp (avm2-sp cpu)) (,tg ,tag) (,vl ,val))
       (setf (aref (avm2-tags cpu) ,sp) ,tg
             (aref (avm2-vals cpu) ,sp) ,vl
             (avm2-sp cpu) (wrap 16 (+ ,sp 1))))))

(defmacro stack-tag (off)
  `(aref (avm2-tags cpu) (wrap 16 (+ (avm2-sp cpu) ,off))))

(defmacro stack-val (off)
  `(aref (avm2-vals cpu) (wrap 16 (+ (avm2-sp cpu) ,off))))

(defmacro move-sp (delta)
  `(setf (avm2-sp cpu) (wrap 16 (+ (avm2-sp cpu) ,delta))))

(defmacro local-tag (idx)
  `(aref (avm2-tags cpu) (wrap 16 (+ (avm2-lp cpu) ,idx))))

(defmacro local-val (idx)
  `(aref (avm2-vals cpu) (wrap 16 (+ (avm2-lp cpu) ,idx))))

(defmacro push-scope (tag val)
  (let ((sc (gensym "SC")) (tg (gensym "TG")) (vl (gensym "VL")))
    `(let ((,sc (avm2-sc cpu)) (,tg ,tag) (,vl ,val))
       (setf (aref (avm2-stags cpu) ,sc) ,tg
             (aref (avm2-svals cpu) ,sc) ,vl
             (avm2-sc cpu) (wrap 12 (+ ,sc 1))))))

(defmacro scope-tag (idx)
  `(aref (avm2-stags cpu) (wrap 12 ,idx)))

(defmacro scope-val (idx)
  `(aref (avm2-svals cpu) (wrap 12 ,idx)))

(defmacro op-u8 () `(mem 8 (+ (insn-pc) 1)))
(defmacro op-s8 () `(sext 8 (mem 8 (+ (insn-pc) 1))))
(defmacro op-s24 () `(abc-s24 (+ (insn-pc) 1)))

(defun op-u30-at (ea)
  (declare (type (unsigned-byte 32) ea))
  (abc-u30-at ea (wrap 32 (+ ea 5))))

(defmacro op-u30 () `(op-u30-at (+ (insn-pc) 1)))

(defmacro abc-word (off) `(mem-read 32 (+ (avm2-abc cpu) ,off)))

(defmacro defavm2 (mnemonic &body body)
  (let* ((row (avm2-op mnemonic))
         (code (avm2-op-opcode row))
         (enc (format nil "~8,'0B" code)))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (pushnew ',(avm2-op-mnemonic row) *avm2-defined*))
       (definsn avm2 ,(avm2-op-mnemonic row) ,enc
         (:asm ,(string-downcase (symbol-name (avm2-op-mnemonic row))))
         ,@body))))
