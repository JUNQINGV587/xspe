;;;; ir3.lisp - ir3's decoder and encoder for the model's generation, made from gen/ir3.lisp (load after it).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (ir3-decode lo hi)              the instruction (its index in (ir3-leaves)) whose 64-bit word is
;;;;                                   HI:LO (an instruction is two little-endian dwords, LO first), -1
;;;;                                   when no leaf's fixed bits match, -2 when two leaves' do (Mesa's XML
;;;;                                   has such words, README.md "Errata"; isaspec refuses them too)
;;;;   (ir3-decode-type "#multisrc" v) the same for a field's sub-encoding: an index in (ir3-type-leaves type)
;;;;   (ir3-say-op index)              prints the instruction's name
;;;;   (ir3-encode "add.f" :dst d :src1 s ...)   the word: the leaf's fixed bits and asserts, each field
;;;;                                   named its value (a constant is checked against the field's width at
;;;;                                   compile time, a run-time value gives its low bits), the others 0;
;;;;                                   a sub-encoding leaf ("#multisrc-gpr") gives that field's value
;;;;   (ir3-field "add.f" "DST" word)  a field of a word
;;;;
;;;; The decoder is core's decision tree (DECODE-TREE) over the leaves' fixed bits, a leaf with an
;;;; overlapping partner (IR3-OVERLAPS) checking the partner's bits before it answers. Everything is
;;;; resolved when it expands: the generated C holds the tree and the constants, nothing of the tables.

(in-package :isa.adreno)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ir3-decode-form (type var)
    "the decision form over VAR (bound to the word) choosing among TYPE's leaves on the model's generation"
    (let* ((leaves (ir3-type-leaves type))
           (infos (loop for l in leaves for i from 0
                        collect (make-insn-info :name (ir3-leaf-name l) :mask (ir3-leaf-prop l :fixed)
                                                :match (ir3-leaf-prop l :match) :index i)))
           (partners (make-hash-table)))
      (dolist (p (ir3-overlaps type))
        (push (second p) (gethash (position (first p) leaves) partners))
        (push (first p) (gethash (position (second p) leaves) partners)))
      `(let ((insn ,var))
         (declare (type u64 insn))
         ,(decode-tree infos 0
                       (lambda (i)
                         (let ((ps (gethash (insn-index i) partners)))
                           (if ps
                               `(if (or ,@(mapcar (lambda (p) `(= (logand insn ,(ir3-leaf-prop p :fixed))
                                                                  ,(ir3-leaf-prop p :match)))
                                                  ps))
                                    -2
                                    ,(insn-index i))
                               (insn-index i))))
                       -1)))))

(defmacro ir3-decode-type (type value)
  "the leaf of TYPE (a constant) that VALUE is: its index in (ir3-type-leaves TYPE), -1 none, -2 two"
  (ir3-decode-form type value))

(defun ir3-decode (lo hi)
  (declare (type u32 lo hi))
  (ir3-decode-type "#instruction" (logior lo (ash hi 32))))

(defmacro define-ir3-say-op ()
  `(defun ir3-say-op (index)
     (declare (type (signed-byte 32) index))
     (case index
       ,@(loop for l in (ir3-leaves) for i from 0 collect `(,i (host-write-string ,(ir3-leaf-name l))))
       (-2 (host-write-string "(two leaves)"))
       (otherwise (host-write-string "?")))
     nil))

(declaim (notinline ir3-say-op))
(define-ir3-say-op)

(defmacro ir3-encode (name &rest fields)
  "the word of leaf NAME (an instruction, or a sub-encoding leaf named with its # prefix) with FIELDS"
  (let* ((leaf (if (char= (char name 0) #\#)
                   (or (find-if (lambda (l) (and (string= (ir3-leaf-name l) name) (ir3-on-gen-p l (ir3-gen))))
                                *ir3-all-leaves*)
                       (error "no ir3 leaf ~A on generation ~D (gen/ir3.lisp)" name (ir3-gen)))
                   (ir3-leaf name)))
         (const (logior (ir3-leaf-prop leaf :match) (ir3-assert-bits leaf)))
         (terms nil))
    (loop for (k v) on fields by #'cddr
          do (let* ((f (ir3-field-of leaf (symbol-name k))) (low (second f)) (w (1+ (- (third f) low))))
               (if (integerp v)
                   (progn (unless (< -1 v (ash 1 w))
                            (error "~A.~A is ~D bits: ~D does not fit (0 to ~D)" name (first f) w v (1- (ash 1 w))))
                          (setq const (logior const (ash v low))))
                   (push `(ash (ldb (byte ,w 0) ,v) ,low) terms))))
    (if terms `(logior ,const ,@(reverse terms)) const)))

(defmacro ir3-field (name field word)
  "field FIELD of instruction NAME's WORD"
  (let ((f (ir3-field-of (ir3-leaf name) field)))
    `(bit-field ,word ,(second f) ,(1+ (- (third f) (second f))))))
