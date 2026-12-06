;;;; asm.lisp - an assembler of DSP programs at compile time, from the encodings, for tests.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (gcdsp-assemble '((lri :d 30 :i #x1234)        ; fields by the encodings' names
;;;;                     top
;;;;                     (inc :d 0 :x (l :d 6 :s 0))  ; an extended opcode in the low bits
;;;;                     (bloopi :i 4 :a end)         ; a label as a value
;;;;                     ...)
;;;;                   origin)
;;;;
;;;; -> the words, from ORIGIN (labels are word addresses). A second word is
;;;; the field :word2 names (:i, :a, :m). A field the opcode does not have,
;;;; or a value that does not fit its field, is an error naming both.

(in-package :isa.gcdsp)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun gcdsp-asm-fields (isa name)
    "((field-keyword lsb width) ...) of opcode NAME in ISA"
    (mapcar (lambda (f) (list (intern (symbol-name (first f)) :keyword) (second f) (third f)))
            (insn-fields (find-insn isa name))))

  (defun gcdsp-asm-word (isa name plist labels)
    "the first word of NAME with PLIST's fields (labels resolved)"
    (let ((word (insn-match (find-insn isa name))) (fields (gcdsp-asm-fields isa name)))
      (loop for (k v) on plist by #'cddr
            for w2 = (and (eq isa 'gcdsp) (fourth (gcdsp-encoding-entry name)))
            unless (or (assoc k fields) (eq k :x) (and w2 (eq k (intern (symbol-name w2) :keyword))))
              do (error "gcdsp-assemble: ~S has no field ~S (its fields: ~S~@[, second word ~S~])"
                        name k (mapcar #'first fields) w2))
      (dolist (f fields word)
        (destructuring-bind (k lsb w) f
          (let ((v (getf plist k 0)))
            (when (and (symbolp v) v) (setq v (or (cdr (assoc v labels)) (error "gcdsp-assemble: no label ~S" v))))
            (when (eq k :ext)
              (let ((x (getf plist :x)))
                (setq v (if x (gcdsp-asm-word 'gcdspx (first x) (rest x) labels) 0))))
            (unless (and (integerp v) (< -1 v (ash 1 w)))
              (error "gcdsp-assemble: ~S's field ~S is ~D bits: ~S does not fit" name k w v))
            (setq word (dpb v (byte w lsb) word)))))))

  (defun gcdsp-asm-item-words (item)
    (if (symbolp item) 0 (if (fourth (gcdsp-encoding-entry (first item))) 2 1)))

  (defun gcdsp-assemble (program origin)
    "PROGRAM's words from ORIGIN (header)"
    (let ((labels nil) (pc origin) (out nil))
      (dolist (item program)
        (if (symbolp item) (push (cons item pc) labels) (incf pc (gcdsp-asm-item-words item))))
      (dolist (item program (nreverse out))
        (unless (symbolp item)
          (let* ((name (first item)) (plist (rest item)) (w2 (fourth (gcdsp-encoding-entry name))))
            (when (and (getf plist :x) (not (third (gcdsp-encoding-entry name))))
              (error "gcdsp-assemble: ~S takes no extended opcode" name))
            (push (gcdsp-asm-word 'gcdsp name plist labels) out)
            (when w2
              (let* ((k (intern (symbol-name w2) :keyword)) (v (getf plist k 0)))
                (when (and (symbolp v) v) (setq v (or (cdr (assoc v labels)) (error "gcdsp-assemble: no label ~S" v))))
                (unless (and (integerp v) (< -1 v #x10000))
                  (error "gcdsp-assemble: ~S's second word ~S: ~S is not 16 bits" name k v))
                (push v out)))))))))
