;;;; asm.lisp - assembling PICA200 shader words and operand descriptors, and a listing of a word (tests).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (pica-assemble 'mad :dest #x10 :src1 0 :src2 #x20 :src3 #x11 :desc 3)
;;;;   (pica-opdesc-word :mask "xyzw" :src1 "xyzw" :src2 "wzyx" :neg2 1)
;;;;
;;;; PICA-ASSEMBLE is ISA-ENCODE with the field names of sem.lisp's
;;;; encodings. PICA-OPDESC-WORD makes an operand descriptor: the components
;;;; written (any of "xyzw", in that order) and each source's four selectors
;;;; and negation (ops.lisp has the layout). PICA-DISASSEMBLE is for people.

(in-package :isa.pica)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pica-assemble (name &rest fields)
    "the word of instruction NAME with FIELDS (a plist of the encoding's field names as keywords)"
    (apply #'isa-encode 'pica name fields))

  (defun pica-selectors (s)
    "the eight selector bits of the swizzle S (four of x y z w): x's the highest two"
    (loop for k below 4 sum (ash (ecase (char s k) (#\x 0) (#\y 1) (#\z 2) (#\w 3)) (* 2 (- 3 k)))))

  (defun pica-opdesc-word (&key (mask "xyzw") (src1 "xyzw") (src2 "xyzw") (src3 "xyzw") (neg1 0) (neg2 0) (neg3 0))
    "an operand descriptor: the destination MASK, the sources' swizzles and negations"
    (logior (if (find #\x mask) 8 0) (if (find #\y mask) 4 0) (if (find #\z mask) 2 0) (if (find #\w mask) 1 0)
            (ash neg1 4) (ash (pica-selectors src1) 5)
            (ash neg2 13) (ash (pica-selectors src2) 14)
            (ash neg3 22) (ash (pica-selectors src3) 23)))

  (defun pica-disassemble (word)
    "WORD as text: its instruction's name and its nonzero fields"
    (let ((i (find-if (lambda (i) (= (logand word (insn-mask i)) (insn-match i)))
                      (sort (copy-list (isa-insn-list 'pica)) #'> :key (lambda (i) (logcount (insn-mask i)))))))
      (if (null i)
          (format nil "~8,'0X ?" word)
          (format nil "~8,'0X ~(~A~)~{ ~(~A~)=~D~}" word (insn-name i)
                  (loop for (f pos w) in (insn-fields i)
                        for v = (ldb (byte w pos) word)
                        unless (= v 0) append (list f v)))))))

(defmacro define-pica-names ()
  `(defun pica-say-insn (index)
     (declare (type (signed-byte 32) index))
     (case index
       ,@(mapcar (lambda (i) `(,(insn-index i) (host-write-string ,(string-downcase (symbol-name (insn-name i))))))
                 (isa-insn-list 'pica))
       (otherwise (host-write-string "?")))
     nil))

(declaim (notinline pica-say-insn))
(define-pica-names)

(defun pica-insn-name (index)
  "the name of the instruction of decoder number INDEX, written to the console"
  (declare (type (signed-byte 32) index))
  (pica-say-insn index)
  nil)
