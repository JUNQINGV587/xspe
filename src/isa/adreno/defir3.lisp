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
;;;;   (ir3-with-asserts leaf word)    WORD with the leaf's assert bits at their value
;;;;   (ir3-case-of leaf word)         the override cases WORD is in (their expressions evaluated: IR3-EVAL),
;;;;                                   with the fields and asserts it has then
;;;;   (ir3-reencode leaf word)        WORD read in those cases and written back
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

  (defun ir3-with-asserts (leaf word)
    "WORD with LEAF's assert bits at their values (a word that breaks one: isaspec decodes it with a warning)"
    (dolist (a (ir3-leaf-prop leaf :asserts) word)
      (setq word (dpb (third a) (byte (1+ (- (second a) (first a))) (first a)) word))))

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
            (ir3-leaf-fields leaf)))

  ;; ---- isaspec's expressions, to choose a word's case ---------------------------------------------
  ;; An override case holds when its expression does (isaspec's <expr>: C's operators over a leaf's
  ;; {FIELD}s and derived fields, ISA_GPU_ID(), numbers, comments). IR3-EVAL reads one; IR3-CASE-OF
  ;; gives the cases a word is in, which replace the default case's fields and asserts on their bits.

  (defvar *ir3-levels* '(("||") ("&&") ("|") ("^") ("&") ("==" "!=") ("<" "<=" ">" ">=") ("<<" ">>") ("+" "-")
                          ("*" "/" "%"))
    "C's binary operators, the loosest first")

  (defun ir3-tokens (text)
    "TEXT's tokens: integers, (:field name), (:gen), operators as strings"
    (let ((i 0) (n (length text)) (out nil))
      (loop while (< i n)
            do (let ((c (char text i)))
                 (cond ((member c '(#\Space #\Tab #\Newline #\;)) (incf i))
                       ((and (char= c #\/) (< (1+ i) n) (char= (char text (1+ i)) #\*))
                        (setq i (+ 2 (or (search "*/" text :start2 (+ i 2))
                                         (error "isaspec expression ~S: a comment does not end" text)))))
                       ((char= c #\{)
                        (let ((e (or (position #\} text :start i)
                                     (error "isaspec expression ~S: a { does not close" text))))
                          (push (list :field (subseq text (1+ i) e)) out)
                          (setq i (1+ e))))
                       ((digit-char-p c)
                        (let* ((e (or (position-if-not #'alphanumericp text :start i) n))
                               ;; C's suffixes (2ULL): the number without them
                               (tok (string-right-trim "uUlL" (subseq text i e))))
                          (push (if (and (> (length tok) 2) (string-equal (subseq tok 0 2) "0x"))
                                    (parse-integer tok :start 2 :radix 16)
                                    (parse-integer tok))
                                out)
                          (setq i e)))
                       ((and (<= (+ i 12) n) (string= text "ISA_GPU_ID()" :start1 i :end1 (+ i 12)))
                        (push (list :gen) out)
                        (incf i 12))
                       (t (let ((two (and (< (1+ i) n) (subseq text i (+ i 2)))))
                            (cond ((member two '("||" "&&" "==" "!=" "<=" ">=" "<<" ">>") :test #'equal)
                                   (push two out) (incf i 2))
                                  ((find c "|&^<>+-*/%!~?:()") (push (string c) out) (incf i))
                                  (t (error "isaspec expression ~S: ~S at ~D is no operator" text c i))))))))
      (nreverse out)))

  (defun ir3-binop (op x y)
    (flet ((b (v) (if v 1 0)))
      (cond ((string= op "||") (b (or (/= x 0) (/= y 0)))) ((string= op "&&") (b (and (/= x 0) (/= y 0))))
            ((string= op "|") (logior x y)) ((string= op "^") (logxor x y)) ((string= op "&") (logand x y))
            ((string= op "==") (b (= x y))) ((string= op "!=") (b (/= x y)))
            ((string= op "<") (b (< x y))) ((string= op "<=") (b (<= x y)))
            ((string= op ">") (b (> x y))) ((string= op ">=") (b (>= x y)))
            ((string= op "<<") (ash x y)) ((string= op ">>") (ash x (- y)))
            ((string= op "+") (+ x y)) ((string= op "-") (- x y)) ((string= op "*") (* x y))
            ((string= op "/") (truncate x y)) (t (rem x y)))))

  (defun ir3-eval (text lookup)
    "the value of isaspec expression TEXT, a name's value from (LOOKUP name); a truth is 1 or 0"
    (let ((toks (ir3-tokens text)))
      (labels ((peek () (car toks))
               (next () (pop toks))
               (expect (k) (unless (equal (next) k) (error "isaspec expression ~S: ~S expected" text k)))
               (primary ()
                 (let ((tk (next)))
                   (cond ((integerp tk) tk)
                         ((and (consp tk) (eq (first tk) :field)) (funcall lookup (second tk)))
                         ((and (consp tk) (eq (first tk) :gen)) (ir3-gen))
                         ((equal tk "(") (prog1 (ternary) (expect ")")))
                         ((equal tk "!") (if (= (primary) 0) 1 0))
                         ((equal tk "~") (lognot (primary)))
                         ((equal tk "-") (- (primary)))
                         (t (error "isaspec expression ~S: ~S unexpected" text tk)))))
               (binary (level)
                 (if (>= level (length *ir3-levels*))
                     (primary)
                     (let ((x (binary (1+ level))))
                       (loop while (and (stringp (peek)) (member (peek) (nth level *ir3-levels*) :test #'equal))
                             do (let ((op (next))) (setq x (ir3-binop op x (binary (1+ level))))))
                       x)))
               (ternary ()
                 (let ((c (binary 0)))
                   (if (equal (peek) "?")
                       (progn (next)
                              (let ((a (ternary)))
                                (expect ":")
                                (let ((d (ternary))) (if (/= c 0) a d))))
                       c))))
        (let ((v (ternary)))
          (when toks (error "isaspec expression ~S: ~S left over" text toks))
          v))))

  (defun ir3-expr-text (e)
    "an expression given by name (#...) or as its text"
    (if (and (> (length e) 0) (char= (char e 0) #\#))
        (or (cdr (assoc e *ir3-exprs* :test #'string=)) (error "no isaspec expression ~A (gen/ir3.lisp)" e))
        e))

  (defun ir3-lookup-fn (leaf word fields derived params)
    "a LOOKUP for IR3-EVAL: FIELDS' values in WORD, DERIVED's expressions (a name's last definition wins),
     PARAMS' values (((name . value) ...): what the field holding a sub-encoding passes it, isaspec's <param>)"
    (labels ((look (name)
               (let ((f (find name fields :key #'first :test #'string=)))
                 (if f
                     (ldb (byte (1+ (- (third f) (second f))) (second f)) word)
                     (let ((d (find name derived :key #'first :test #'string= :from-end t))
                           (p (assoc name params :test #'string=)))
                       (cond (d (ir3-eval (ir3-expr-text (second d)) #'look))
                             (p (cdr p))
                             (t (error "the isaspec expression of ~A names ~A, which is no field, derived field or ~
                                        parameter of it (parameters given: ~{~A~^ ~})" (ir3-leaf-name leaf) name
                                        (mapcar #'car params)))))))))
      #'look))

  (defun ir3-case-of (leaf word &optional params)
    "the override cases WORD is in (the first that holds at each level of LEAF's chain), and the fields and
     asserts the word has then, and the bits no field reads in them: (values cases fields asserts unread);
     PARAMS, ((name . value) ...), are what a sub-encoding's field passes it"
    (let* ((look (ir3-lookup-fn leaf word (ir3-leaf-fields leaf) (ir3-leaf-prop leaf :derived) params))
           (active nil))
      (dolist (c (ir3-leaf-prop leaf :cases))
        (let ((level (getf c :in)))
          (unless (find level active :key (lambda (a) (getf a :in)) :test #'string=)
            (when (/= (ir3-eval (ir3-expr-text (getf c :expr)) look) 0)
              (push c active)))))
      (setq active (nreverse active))
      (let* ((cfields (loop for c in active append (getf c :fields)))
             (cbits (loop for c in active
                          append (mapcar (lambda (x) (list (first x) (second x)))
                                         (append (mapcar (lambda (f) (list (second f) (third f))) (getf c :fields))
                                                 (getf c :asserts) (getf c :patterns)))))
             (masked (lambda (lo hi) (some (lambda (b) (and (<= (first b) hi) (<= lo (second b)))) cbits)))
             (fields (append (remove-if (lambda (f) (funcall masked (second f) (third f))) (ir3-leaf-fields leaf))
                             cfields))
             (asserts (append (remove-if (lambda (a) (funcall masked (first a) (second a))) (ir3-leaf-prop leaf :asserts))
                              (loop for c in active append (append (getf c :asserts) (getf c :patterns)))))
             (ones (lambda (lo hi) (ash (1- (ash 1 (1+ (- hi lo)))) lo)))
             (had (reduce #'logior (append (mapcar (lambda (f) (funcall ones (second f) (third f))) (ir3-leaf-fields leaf))
                                           (mapcar (lambda (a) (funcall ones (first a) (second a)))
                                                   (ir3-leaf-prop leaf :asserts)))
                          :initial-value 0))
             (has (reduce #'logior (append (mapcar (lambda (f) (funcall ones (second f) (third f))) fields)
                                           (mapcar (lambda (a) (funcall ones (first a) (second a))) asserts))
                          :initial-value 0)))
        ;; UNREAD: bits a default field held that the cases' narrower fields leave (a 16-bit immediate in a
        ;; 32-bit field): no field reads them in these cases, as the don't-care bits
        (values active fields asserts (logandc2 had has)))))

  (defun ir3-reencode (leaf word &optional keep-asserts params)
    "WORD read as LEAF in the cases it is in, written back: its fixed bits, its asserts' values (with
     KEEP-ASSERTS, WORD's own bits there: isaspec decodes a word that breaks an assert, with a warning), its
     fields, and its bits no field reads in those cases"
    (multiple-value-bind (active fields asserts unread) (ir3-case-of leaf word params)
      (declare (ignore active))
      (let ((w (logior (ir3-leaf-prop leaf :match) (logand word unread))))
        (dolist (a asserts)
          (let ((bits (byte (1+ (- (second a) (first a))) (first a))))
            (setq w (dpb (if keep-asserts (ldb bits word) (third a)) bits w))))
        (dolist (f fields w)
          (let ((width (1+ (- (third f) (second f)))))
            (setq w (dpb (ldb (byte width (second f)) word) (byte width (second f)) w))))))))
