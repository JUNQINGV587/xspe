;;;; enc.lisp - a USSE word found from the operands it must decode to: the decoder inverted, no encoder by hand.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host role writes USSE programs (src/isel/usse.lisp). It knows what an
;;;; instruction must do in the terms of the operand model (ops.lisp): each
;;;; slot's bank, register number, type, swizzle and modifiers, the write
;;;; mask. Nothing here says which field holds what. USSE-ENCODE runs the
;;;; instruction's own decode (the first part of its DEFUSSE body, run by the
;;;; executor on a scratch invocation) on candidate words, and keeps the word
;;;; whose decode gives the operands asked:
;;;;
;;;;   1. the fields a goal depends on: those whose change (to 1, or to all
;;;;      ones) changes what the decode gives for the goal, from the word so far
;;;;   2. the values of those fields not yet fixed, enumerated (at most 2^14
;;;;      words a goal), one field changed first; the first that gives the goal
;;;;      and the goals before it kept
;;;;   3. the word checked against every goal at the end
;;;;
;;;;   (usse-encode 'vmad :mask 15 :slots '((0 :bank 0 :num 4 :type 5) (1 :bank 1 :num 0) ...))
;;;;     -> the word, or nil when no word of the encoding decodes so (USSE-ENCODE-WHY says why)
;;;;
;;;; A goal is (slot key value): key :bank :num :type :swz :flags, slot 0 the destination, 1-3 the sources;
;;;; or (nil :mask m), (nil :smask m), (nil :count n), (nil :comp c) (the one component a scalar source
;;;; reads). The goals are met in groups: each slot's bank and number together, then the types, flags,
;;;; swizzles, masks; if that fails, the types before the registers (a type that doubles the register
;;;; numbers). Run at build time (the evaluator), as the matcher is.

(in-package :isa.usse)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *usse-enc-cpu* nil)
  (defvar *usse-encode-why* nil "why the last USSE-ENCODE gave nil")

  (defun usse-enc-decode (word)
    "the operand model after WORD's decode: the executor's run of it on a scratch invocation"
    (unless *usse-enc-cpu* (setq *usse-enc-cpu* (make-usse)))
    (let ((cpu *usse-enc-cpu*))
      (usse-reset cpu 0)
      (setf (uo-secondary (usse-ops cpu)) 0)
      (usse-ops-reset-repeats (usse-ops cpu))
      (usse-execute cpu word)
      (usse-ops cpu)))

  (defun usse-enc-get (o goal)
    "what the decode O gives for GOAL (slot key value)"
    (destructuring-bind (k key v) goal
      (declare (ignore v))
      (ecase key
        (:bank (aref (uo-bank o) k)) (:num (aref (uo-num o) k)) (:type (aref (uo-type o) k))
        (:swz (aref (uo-swz o) k)) (:flags (aref (uo-flags o) k))
        (:mask (uo-mask o)) (:smask (uo-smask o)) (:count (uo-count o)) (:comp (uo-comp o)))))

  (defun usse-enc-met-p (word goals)
    (let ((o (usse-enc-decode word)))
      (every (lambda (g) (eql (usse-enc-get o g) (third g))) goals)))

  (defun usse-enc-values (word goals)
    (let ((o (usse-enc-decode word))) (mapcar (lambda (g) (usse-enc-get o g)) goals)))

  (defun usse-enc-fields (insn)
    "the encoding's fields (name pos width), the guard predicate left out (it is the step's, not the
     decode's: 0 is no guard)"
    (remove-if (lambda (f) (string= (symbol-name (first f)) "PRED")) (insn-fields insn)))

  (defun usse-enc-deps (word fields goals)
    "the FIELDS whose change changes what WORD's decode gives for GOALS"
    (let ((base (usse-enc-values word goals)))
      (remove-if-not
       (lambda (f)
         (destructuring-bind (name pos w) f
           (declare (ignore name))
           (some (lambda (v) (not (equal base (usse-enc-values (dpb v (byte w pos) word) goals))))
                 (list (logxor (ldb (byte w pos) word) 1) (logxor (ldb (byte w pos) word) (- (ash 1 w) 1))))))
       fields)))

  (defun usse-enc-search (word fields goals)
    "WORD with values of FIELDS that meet GOALS, or nil (at most 2^14 tried): one field changed first,
     then every value of them all"
    (or (dolist (f fields nil)
          (dotimes (v (ash 1 (third f)))
            (let ((w (dpb v (byte (third f) (second f)) word)))
              (when (usse-enc-met-p w goals) (return-from usse-enc-search w)))))
        (let ((bits (reduce #'+ (mapcar #'third fields))))
          (when (<= bits 14)
            (dotimes (n (ash 1 bits) nil)
              (let ((w word) (rest n))
                (dolist (f fields)
                  (setq w (dpb (ldb (byte (third f) 0) rest) (byte (third f) (second f)) w)
                        rest (ash rest (- (third f)))))
                (when (usse-enc-met-p w goals) (return w))))))))

  (defun usse-enc-order (goals types-first)
    "GOALS in groups, met in this order: each slot's bank and number, then types, flags, swizzles, masks,
     counts and the scalar component; TYPES-FIRST, the types before the registers"
    (let* ((slots (remove-duplicates (mapcar #'first goals)))
           (regs (mapcar (lambda (k) (remove-if-not (lambda (g) (and (eql (first g) k) (member (second g) '(:bank :num))))
                                                    goals))
                         slots))
           (by-key (lambda (keys)
                     (loop for key in keys
                           append (mapcar (lambda (k) (remove-if-not (lambda (g) (and (eq (second g) key) (eql (first g) k)))
                                                                     goals))
                                          slots))))
           (types (funcall by-key '(:type)))
           (rest (funcall by-key '(:flags :swz :mask :smask :count :comp))))
      (remove nil (if types-first (append types regs rest) (append regs types rest)))))

  (defvar *usse-encode-memo* (make-hash-table :test 'equal))

  (defun usse-encode (name &rest args &key slots mask smask count comp fixed)
    "the word of instruction NAME whose decode gives SLOTS ((slot :key value ...) ...), MASK, SMASK and
     COUNT; FIXED a plist of fields set first (a field of the operation itself, :alu-op ...) -> the word,
     or nil (*USSE-ENCODE-WHY*); each answer kept"
    (declare (ignore slots mask smask count comp fixed))
    (let ((key (cons name args)))
      (multiple-value-bind (hit found) (gethash key *usse-encode-memo*)
        (if found
            (progn (unless hit (setq *usse-encode-why* (list name :refused-before))) hit)
            (setf (gethash key *usse-encode-memo*) (apply #'usse-encode-1 name args))))))

  (defun usse-encode-1 (name &key slots mask smask count comp fixed)
    (let* ((insn (or (find-insn 'usse name) (error "no USSE instruction ~S" name)))
           (word (insn-match insn))
           (free (usse-enc-fields insn))
           (goals nil))
      (loop for (k v) on fixed by #'cddr
            do (let ((f (find (symbol-name k) free :key (lambda (f) (symbol-name (first f))) :test #'string=)))
                 (unless f (error "~S has no field ~S" name k))
                 (setq word (dpb v (byte (third f) (second f)) word) free (remove f free))))
      (dolist (s slots)
        (loop for (key v) on (cdr s) by #'cddr do (push (list (car s) key v) goals)))
      (when mask (push (list nil :mask mask) goals))
      (when smask (push (list nil :smask smask) goals))
      (when count (push (list nil :count count) goals))
      (when comp (push (list nil :comp comp) goals))
      (setq goals (nreverse goals))
      ;; each goal's group in turn: the registers first, else the types first
      (let ((start word) (start-free free))
        (dolist (types-first '(nil t))
          (let ((word start) (free start-free) (done nil))
            (when (dolist (g (usse-enc-order goals types-first) t)
                    (setq done (append done g))
                    (unless (usse-enc-met-p word done)
                      (let* ((deps (usse-enc-deps word free g))
                             (w (or (usse-enc-search word deps done)
                                    ;; a field that matters only with another set: the goal's dependencies
                                    ;; with those at all ones
                                    (usse-enc-search word (usse-enc-deps (let ((x word))
                                                                           (dolist (f deps x)
                                                                             (setq x (dpb (- (ash 1 (third f)) 1)
                                                                                          (byte (third f) (second f)) x))))
                                                                         free g)
                                                     done))))
                        (unless w
                          (setq *usse-encode-why* (list name :no-word-for g :fields (mapcar #'first deps)
                                                        :from (usse-disassemble word) :values (usse-enc-values word g)))
                          (return nil))
                        (setq word w
                              free (remove-if (lambda (f) (/= (ldb (byte (third f) (second f)) w)
                                                              (ldb (byte (third f) (second f)) (insn-match insn))))
                                              free)))))
              (when (usse-enc-met-p word goals)
                (return-from usse-encode-1 word)))))
        nil))))
