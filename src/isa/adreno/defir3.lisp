;;;; defir3.lisp - ir3, the Adreno shader ISA, as Lisp: DEFIR3-ENUM, -EXPR, -ROOT, -LEAF and the model's leaves.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/ir3.lisp (tools/adrenogen, from Mesa's isaspec description of ir3 [MESAFD]) holds every leaf
;;;; bitset flattened: an instruction (root "#instruction", 64 bits), or a case of a field's
;;;; sub-encoding (root "#multisrc", 16 bits, its leaves "#multisrc-gpr", "#multisrc-immed" ...):
;;;;
;;;;   (defir3-leaf "add.f" "#instruction" :fixed #xe7e0000000000000 :match #x4000000000000000
;;;;     :dontcare #x7000000000000 :gen (300 nil)
;;;;     :chain ("add.f" "#instruction-cat2-2src" "#instruction-cat2" "#instruction")
;;;;     :fields (("SY" 60 60 "bool") ... ("SRC1" 0 15 "#multisrc" :params (("SRC1_R" "SRC_R") ...)))
;;;;     :derived (...) :asserts ((low high value) ...) :cases ((:in bitset :expr text :fields ...) ...))
;;;;
;;;; A word is that leaf when its :fixed bits are :match's (isaspec's rule: mask without don't-care
;;;; bits). The :fields cover every other bit but the :dontcare ones and the :asserts (bits whose value
;;;; the leaf asserts). :gen is the generations it exists in, isaspec's gpu id (100 times the chip);
;;;; :cases the override cases (another reading of the same bits under an expression), kept for the
;;;; disassembler and the semantics to come, not used to decode.
;;;;
;;;; For the build's model (its :isa-gen), at compile time:
;;;;   (ir3-type-leaves "#multisrc")   the leaves of a type (a root, or any bitset of their :chain), in the
;;;;                                   files' order: the numbering IR3-DECODE and its kin return
;;;;   (ir3-leaves)                    (ir3-type-leaves "#instruction")
;;;;   (ir3-leaf "add.f" [type])       the leaf of that name on the model
;;;;   (ir3-overlaps type)             the pairs of TYPE's leaves one word can match both (isaspec refuses
;;;;                                   such a word: "bitset conflict"; so does IR3-DECODE)
;;;;   (ir3-encode-ct name :field v ...)  a word, the assert bits at their value, a field not named 0
;;;;   (ir3-fields-ct name word)       ((field value) ...) of WORD
;;;; ir3.lisp makes the run-time decoder and encoder from them.

(in-package :isa.adreno)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *ir3-enums* nil "((name (value display [name]) ...) ...), the last defined first")
  (defvar *ir3-exprs* nil "((name . text) ...), the last defined first")
  (defvar *ir3-roots* nil "((name bits) ...), the last defined first")
  (defvar *ir3-all-leaves* nil "((name root . plist) ...), the last defined first")
  (defvar *ir3-type-cache* nil "(((type . gen) . leaves) ...)"))

(defmacro defir3-enum (name &rest values)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,name ,@values) *ir3-enums*)
     ,name))

(defmacro defir3-expr (name text)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,name . ,text) *ir3-exprs*)
     ,name))

(defmacro defir3-root (name bits)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,name ,bits) *ir3-roots*)
     ,name))

(defmacro defir3-leaf (name root &rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,name ,root ,@plist) *ir3-all-leaves*)
     ,name))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ir3-leaf-name (leaf) (first leaf))
  (defun ir3-leaf-root (leaf) (second leaf))
  (defun ir3-leaf-prop (leaf key) (getf (cddr leaf) key))
  (defun ir3-leaf-fields (leaf) (ir3-leaf-prop leaf :fields))

  (defun ir3-root-bits (root)
    (or (second (assoc root *ir3-roots* :test #'string=))
        (error "no ir3 root ~A (gen/ir3.lisp)" root)))

  (defun ir3-on-gen-p (leaf gen)
    (let ((g (ir3-leaf-prop leaf :gen)))
      (or (null g)
          (and (>= gen (first g)) (or (null (second g)) (<= gen (second g)))))))

  (defun ir3-type-leaves (type &optional (gen (ir3-gen)))
    "the leaves of TYPE (a root, or a bitset their :chain holds) on GEN, in the files' order"
    (let ((c (assoc (cons type gen) *ir3-type-cache* :test #'equal)))
      (if c
          (cdr c)
          (let ((ls (remove-if-not (lambda (l) (and (member type (ir3-leaf-prop l :chain) :test #'string=)
                                                    (ir3-on-gen-p l gen)))
                                   (reverse *ir3-all-leaves*))))
            (unless ls (error "the ir3 type ~A has no leaf on generation ~D" type gen))
            (push (cons (cons type gen) ls) *ir3-type-cache*)
            ls))))

  (defun ir3-leaves (&optional (gen (ir3-gen)))
    "the instructions on GEN"
    (ir3-type-leaves "#instruction" gen))

  (defun ir3-leaf-exists-p (name &optional (type "#instruction") (gen (ir3-gen)))
    (some (lambda (l) (string= (ir3-leaf-name l) name)) (ir3-type-leaves type gen)))

  (defun ir3-type-exists-p (type &optional (gen (ir3-gen)))
    (some (lambda (l) (and (member type (ir3-leaf-prop l :chain) :test #'string=) (ir3-on-gen-p l gen)))
          *ir3-all-leaves*))

  (defun ir3-leaf (name &optional (type "#instruction") (gen (ir3-gen)))
    (let ((ls (remove-if-not (lambda (l) (string= (ir3-leaf-name l) name)) (ir3-type-leaves type gen))))
      (cond ((null ls)
             (let ((any (remove-if-not (lambda (l) (string= (ir3-leaf-name l) name)) *ir3-all-leaves*)))
               (if any
                   (error "the ir3 ~A ~A does not exist on generation ~D (its generations: ~{~S~^ ~})" type name gen
                          (mapcar (lambda (l) (ir3-leaf-prop l :gen)) any))
                   (error "no ir3 ~A ~A (gen/ir3.lisp)" type name))))
            ((cdr ls) (error "the ir3 ~A ~A has ~D leaves on generation ~D" type name (length ls) gen))
            (t (first ls)))))

  (defun ir3-leaf-index (leaf &optional (type "#instruction") (gen (ir3-gen)))
    (position leaf (ir3-type-leaves type gen) :test #'eq))

  (defun ir3-overlaps (type &optional (gen (ir3-gen)))
    "((a b) ...): the pairs of TYPE's leaves on GEN that some word matches both (their fixed bits agree where
     both fix them). Mesa's own XML has such pairs (README.md, \"Errata\"); isaspec's decoder refuses a word
     that matches two (\"bitset conflict\") and so does IR3-DECODE"
    (let ((ls (ir3-type-leaves type gen)) (pairs nil))
      (loop for (a . rest) on ls
            do (dolist (b rest)
                 (let ((common (logand (ir3-leaf-prop a :fixed) (ir3-leaf-prop b :fixed))))
                   (when (= (logand (ir3-leaf-prop a :match) common) (logand (ir3-leaf-prop b :match) common))
                     (push (list a b) pairs)))))
      (nreverse pairs)))

  (defun ir3-field-of (leaf field)
    (or (find field (ir3-leaf-fields leaf) :key #'first :test #'string-equal)
        (error "the ir3 ~A has no field ~A (its fields: ~{~A~^ ~})" (ir3-leaf-name leaf) field
               (mapcar #'first (ir3-leaf-fields leaf)))))

  (defun ir3-assert-bits (leaf)
    "the bits LEAF's asserts set: its :asserts at their values"
    (let ((w 0))
      (dolist (a (ir3-leaf-prop leaf :asserts) w)
        (setq w (dpb (third a) (byte (1+ (- (second a) (first a))) (first a)) w)))))

  (defun ir3-encode-ct (name &rest fields)
    "the word of ir3 instruction (or sub-encoding leaf) NAME with FIELDS (:field value ...), others 0; NAME
     may be a leaf itself"
    (let* ((leaf (if (consp name) name (ir3-leaf name)))
           (w (logior (ir3-leaf-prop leaf :match) (ir3-assert-bits leaf))))
      (loop for (k v) on fields by #'cddr
            do (let* ((f (ir3-field-of leaf (if (symbolp k) (symbol-name k) k)))
                      (width (1+ (- (third f) (second f)))))
                 (unless (< -1 v (ash 1 width))
                   (error "~A.~A is ~D bits: ~D does not fit" (ir3-leaf-name leaf) (first f) width v))
                 (setq w (dpb v (byte width (second f)) w))))
      w))

  (defun ir3-fields-ct (leaf word)
    "((field value) ...) of WORD read as LEAF"
    (mapcar (lambda (f) (list (first f) (ldb (byte (1+ (- (third f) (second f))) (second f)) word)))
            (ir3-leaf-fields leaf))))
