;;;; ir3.lisp - ir3's decoder and encoder (src/isa/adreno/ir3.lisp): every leaf of every type round-trips.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each type with leaves on the model's generation (the instructions, and each field's
;;;; sub-encoding: #multisrc, #dst ...), every leaf is encoded 16 times with random fields (a field of
;;;; a sub-encoding's type gets a word of that type, one of an enum a value of it) and random don't-care
;;;; bits. The run-time decoder (IR3-DECODE-TYPE, the decision tree) must name the leaf, or -2 when the
;;;; word also matches an overlapping leaf (README.md, "Errata"; counted apart); its fields must read
;;;; back as written, and the word read in the override cases it is in (IR3-CASE-OF, their expressions
;;;; evaluated) must write itself back with its don't-care bits clear (IR3-REENCODE).
;;;; Then 20000 random 64-bit words through the instruction decoder: each one it names matches that
;;;; leaf's fixed bits and re-encodes to itself (its don't-care bits clear), or to itself with the
;;;; leaf's assert bits set when it broke them (isaspec decodes such a word with a warning); -1 and -2
;;;; are counted.
;;;; The decoder's answers are checked against a plain search over the leaves (IR3-MATCHES).

(in-package :isa.adreno)

;; xorshift64*, from a fixed seed: the same words on every run
(defvar *seed* #x9E3779B97F4A7C15)
(defun rnd64 ()
  (let ((x *seed*))
    (setq x (logxor x (ash x -12)))
    (setq x (ldb (byte 64 0) (logxor x (ash x 25))))
    (setq x (logxor x (ash x -27)))
    (setq *seed* x)
    (ldb (byte 64 0) (* x #x2545F4914F6CDD1D))))
(defun rnd (n) (mod (rnd64) n))

(defun ir3-matches (type word)
  "the leaves of TYPE whose fixed bits WORD has (a plain search)"
  (remove-if-not (lambda (l) (= (logand word (ir3-leaf-prop l :fixed)) (ir3-leaf-prop l :match)))
                 (ir3-type-leaves type)))

(defun ir3-bitset-type-p (type) (ir3-type-exists-p type))
(defun ir3-enum-values (type) (mapcar #'first (cdr (assoc type *ir3-enums* :test #'string=))))

(defun random-value (type width depth)
  "a value of TYPE in WIDTH bits: a word of a sub-encoding's leaf, an enum's value, or random bits"
  (cond ((and (< depth 4) (char= (char type 0) #\#) (ir3-bitset-type-p type))
         (let ((ls (ir3-type-leaves type)))
           (random-word (nth (rnd (length ls)) ls) (1+ depth))))
        ((and (char= (char type 0) #\#) (ir3-enum-values type))
         (let ((vs (ir3-enum-values type))) (ldb (byte width 0) (nth (rnd (length vs)) vs))))
        (t (ldb (byte width 0) (rnd64)))))

(defun random-word (leaf depth)
  (let ((w (logior (ir3-leaf-prop leaf :match) (ir3-assert-bits leaf)
                   (logand (rnd64) (or (ir3-leaf-prop leaf :dontcare) 0)))))
    (dolist (f (ir3-leaf-fields leaf) w)
      (let ((width (1+ (- (third f) (second f)))))
        (setq w (dpb (random-value (fourth f) width depth) (byte width (second f)) w))))))

(defun clear-dontcare (leaf w) (logandc2 w (or (ir3-leaf-prop leaf :dontcare) 0)))

(defun leaf-params (leaf)
  "the parameters a sub-encoding's leaf reads (names its expressions use that are no field or derived field
   of it), each 0: a sub-encoding read alone, as no enclosing field gives them"
  (let ((names nil))
    (labels ((walk (text)
               (dolist (tk (ir3-tokens (ir3-expr-text text)))
                 (when (and (consp tk) (eq (first tk) :field)) (pushnew (second tk) names :test #'string=)))))
      (dolist (c (ir3-leaf-prop leaf :cases)) (walk (getf c :expr)))
      (dolist (d (ir3-leaf-prop leaf :derived)) (walk (second d)))
      (dolist (c (ir3-leaf-prop leaf :cases)) (dolist (d (getf c :derived)) (walk (second d)))))
    (loop for n in names
          unless (or (find n (ir3-leaf-fields leaf) :key #'first :test #'string=)
                     (find n (ir3-leaf-prop leaf :derived) :key #'first :test #'string=))
            collect (cons n 0))))

(defun encode-fields (leaf word &optional keep-asserts)
  "WORD read as LEAF (in the override cases it is in) and written back"
  (ir3-reencode leaf word keep-asserts (leaf-params leaf)))

(defun check-type (type decode)
  (let ((leaves (ir3-type-leaves type)) (words 0) (bad 0) (overlap 0) (warn 0))
    (loop for leaf in leaves for i from 0
          do (dotimes (k 16)
               (let* ((w (random-word leaf 0)) (got (funcall decode w)) (m (ir3-matches type w)))
                 (incf words)
                 (cond ((and (= got -2) (cdr m) (member leaf m)) (incf overlap))
                       ((not (and (= got i) (equal m (list leaf)))) (incf bad)
                        (format t "BAD ~A ~A: ~16,'0X decodes to ~D (~{~A~^, ~})~%" type (ir3-leaf-name leaf) w got
                                (mapcar #'ir3-leaf-name m)))
                       ((= (encode-fields leaf w) (clear-dontcare leaf w)))
                       ;; random fields can put the word in a case whose asserts they break (stib.b without
                       ;; HAS_OFFSET asserts OFFSET 0): isaspec reads it with a warning, as here
                       ((= (encode-fields leaf w t) (clear-dontcare leaf w)) (incf warn))
                       (t (incf bad)
                          (format t "BAD ~A ~A: ~16,'0X does not write itself back~%" type (ir3-leaf-name leaf) w))))))
    (format t "~A: ~D leaves, ~D words, ~D wrong, ~D also matching an overlapping leaf (decoded -2), ~D breaking ~
               an assert of their case~%" type (length leaves) words bad overlap warn)))

(format t "model ~(~A~), ir3 generation ~D~%" (adreno-model) (ir3-gen))

(macrolet ((every-type ()
             `(progn
                ,@(loop for (root) in (reverse *ir3-roots*)
                        when (ir3-type-exists-p root)
                          collect `(check-type ,root (lambda (v) (ir3-decode-type ,root v)))))))
  (every-type))

;; random words through the instruction decoder (the run-time function itself, two dwords)
(let ((none 0) (two 0) (one 0) (warn 0) (bad 0) (leaves (ir3-leaves)))
  (dotimes (k 20000)
    (let* ((w (rnd64)) (got (ir3-decode (ldb (byte 32 0) w) (ldb (byte 32 32) w))) (m (ir3-matches "#instruction" w)))
      (cond ((= got -1) (if m (progn (incf bad) (format t "BAD ~16,'0X: -1, but ~A matches~%" w (ir3-leaf-name (first m))))
                            (incf none)))
            ((= got -2) (if (cdr m) (incf two)
                            (progn (incf bad) (format t "BAD ~16,'0X: -2 with ~D matches~%" w (length m)))))
            (t (let ((leaf (nth got leaves)))
                 (cond ((not (equal m (list leaf))) (incf bad) (format t "BAD ~16,'0X: ~A~%" w (ir3-leaf-name leaf)))
                       ((= (encode-fields leaf w) (clear-dontcare leaf w)) (incf one))
                       ((= (encode-fields leaf w t) (clear-dontcare leaf w)) (incf warn))
                       (t (incf bad) (format t "BAD ~16,'0X: ~A does not re-encode~%" w (ir3-leaf-name leaf)))))))))
  (format t "20000 random words: ~D one instruction (re-encoded to themselves), ~D one breaking its asserts ~
             (re-encoded with them; isaspec warns), ~D none, ~D two, ~D wrong~%" one warn none two bad))

;; the encoder macro and IR3-SAY-OP, as a recompiler would write them
(format t "ir3-encode end: ~16,'0X; add.f r1.x, r2.x, r3.x: ~16,'0X; ~A~%" (ir3-encode "end")
        (ir3-encode "add.f" :dst 4 :src1 (ir3-encode "#multisrc-gpr" :src 8) :src2 (ir3-encode "#multisrc-gpr" :src 12)
                    :full 1)
        (ir3-leaf-name (nth (ir3-decode 0 #x03000000) (ir3-leaves))))
(ir3-say-op (ir3-decode 0 #x03000000))
(host-write-string (string #\Newline))
