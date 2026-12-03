;;;; asm.lisp - assembling USSE words from named fields, and a listing of a word (tests, harnesses).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (usse-assemble 'v32nmad-add :dest-n 0 :src1-bank 2 ...) is ISA-ENCODE
;;;; with the field names of the encodings (semf.lisp ... semm.lisp); a few
;;;; operand fields have helpers:
;;;;
;;;;   (nmad-swizzle "xyzw")  the four fields of V32NMAD's and V16NMAD's 12-bit src1 swizzle
;;;;   (limm-fields imm)      LIMM's three immediate fields
;;;;
;;;; USSE-DISASSEMBLE names a word's instruction and lists its fields; it is
;;;; for people, not a format another tool reads.

(in-package :isa.usse)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun usse-assemble (name &rest fields)
    "the word of instruction NAME with FIELDS (a plist of the encoding's field names as keywords)"
    (apply #'isa-encode 'usse name fields))

  (defun channel-code (c)
    (ecase c (#\x 0) (#\y 1) (#\z 2) (#\w 3) (#\0 4) (#\1 5) (#\2 6) (#\h 7)))

  (defun nmad-swizzle (s)
    "the plist of NMAD's src1 swizzle fields for the channels S (\"xyzw\")"
    (let ((e (loop for k below 4 sum (ash (channel-code (char s k)) (* 3 k)))))
      (list :swz-a (ldb (byte 2 10) e) :swz-b (ldb (byte 1 9) e) :swz-c (ldb (byte 2 7) e) :swz-d (ldb (byte 7 0) e))))

  (defun limm-fields (imm)
    (list :imm-hi (ldb (byte 6 26) imm) :imm-mid (ldb (byte 5 21) imm) :imm-lo (ldb (byte 21 0) imm)))

  (defun usse-disassemble (word)
    "WORD as text: its instruction's name and its nonzero fields"
    (let ((i (find-if (lambda (i) (= (logand word (insn-mask i)) (insn-match i)))
                      (sort (copy-list (isa-insn-list 'usse)) #'> :key (lambda (i) (logcount (insn-mask i)))))))
      (if (null i)
          (format nil "~16,'0X ?" word)
          (format nil "~16,'0X ~(~A~)~{ ~(~A~)=~D~}" word (insn-name i)
                  (loop for (f pos w) in (insn-fields i)
                        for v = (ldb (byte w pos) word)
                        unless (= v 0) append (list f v)))))))

(defun usse-insn-name (index)
  "the name of the instruction of decoder number INDEX, written to the console"
  (declare (type (signed-byte 32) index))
  (usse-say-insn index)
  nil)

(defmacro define-usse-names ()
  `(defun usse-say-insn (index)
     (declare (type (signed-byte 32) index))
     (case index
       ,@(mapcar (lambda (i) `(,(insn-index i) (host-write-string ,(string-downcase (symbol-name (insn-name i))))))
                 (isa-insn-list 'usse))
       (otherwise (host-write-string "?")))
     nil))

(declaim (notinline usse-say-insn))
(define-usse-names)
