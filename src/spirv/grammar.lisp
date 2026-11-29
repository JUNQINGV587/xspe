;;;; grammar.lisp - the SPIR-V grammar as compile-time tables.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/kinds.lisp, gen/insts.lisp and gen/glsl450.lisp (generated from
;;;; SPIRV-Headers by tools/spvgen) are each one large data form:
;;;;
;;;;   (spv-kinds ("Kind" :category bases (enumerant value options...) ...) ...)
;;;;   (spv-insts ("OpName" opcode "Class" ((kind name quantifier) ...) options...) ...)
;;;;   (spv-ext-insts "Set" (:version v :revision r) ("Name" opcode (operands) options...) ...)
;;;;
;;;; options: :caps :exts :aliases :version :last-version :provisional, and
;;;; :params for an enumerant. They expand to nothing at run time: the
;;;; grammar is compile-time data for the semantics (sem.lisp) and the
;;;; encoder (emit.lisp), which turn names into opcodes and values while they
;;;; expand. Names are the grammar's ("OpIAdd", "StorageBuffer", "1D"),
;;;; looked up without case, so a symbol works where it reads as one.
;;;;
;;;; The entries stay the generator's lists, searched linearly: the lookup
;;;; functions use only special forms and built-ins, so ctil's evaluator
;;;; (which keeps every macro expansion) stays small.

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defvar *spv-grammar* nil "(:magic m :version (major minor) :revision r)")
  (defvar *spv-kinds* nil "the spv-kinds entries")
  (defvar *spv-inst-list* nil "the core instructions' entries, in opcode order")
  (defvar *spv-ext-sets* nil "((\"Set\" plist . entries) ...)")
  (defvar *spv-sems* (make-hash-table :test 'equal)
    "\"SET/OPNAME\" (upper case) -> the semantics DEFSPV registered")

  (defun spv-name-string (name)
    (if (symbolp name) (symbol-name name) name))

  (defun spv-getf (plist key)
    (if (null plist) nil (if (eq (car plist) key) (car (cdr plist)) (spv-getf (cdr (cdr plist)) key))))

  (defun spv-str-member (s list)
    (if (null list) nil (if (string-equal s (car list)) t (spv-str-member s (cdr list)))))

  ;; an entry is (name ...); OPTS-AT is the number of positional fields,
  ;; after which come the options (with :aliases)
  (defun spv-lookup (name entries opts-at)
    (if (null entries)
        nil
        (if (if (string-equal name (car (car entries)))
                t
                (spv-str-member name (spv-getf (nthcdr opts-at (car entries)) :aliases)))
            (car entries)
            (spv-lookup name (cdr entries) opts-at))))

  ;; ---- operand kinds: (name category bases . enumerants)
  (defun spvk-name (k) (first k))
  (defun spvk-category (k) (second k))
  (defun spvk-bases (k) (third k))
  (defun spvk-enumerants (k) (nthcdr 3 k))

  ;; ---- enumerants: (name value . options)
  (defun spve-name (e) (first e))
  (defun spve-value (e) (second e))
  (defun spve-params (e) (spv-getf (cddr e) :params))
  (defun spve-caps (e) (spv-getf (cddr e) :caps))
  (defun spve-exts (e) (spv-getf (cddr e) :exts))
  (defun spve-version (e) (spv-getf (cddr e) :version))

  ;; ---- instructions: core (name opcode class operands . options),
  ;; extended (name opcode operands . options); found as
  ;; (set . entry) so that both read alike
  (defun spvi-set (i) (car i))
  (defun spvi-name (i) (first (cdr i)))
  (defun spvi-opcode (i) (second (cdr i)))
  (defun spvi-class (i) (if (car i) "ExtInst" (third (cdr i))))
  (defun spvi-operands (i) (if (car i) (third (cdr i)) (fourth (cdr i))))
  (defun spvi-options (i) (nthcdr (if (car i) 3 4) (cdr i)))
  (defun spvi-caps (i) (spv-getf (spvi-options i) :caps))
  (defun spvi-exts (i) (spv-getf (spvi-options i) :exts))
  (defun spvi-version (i) (spv-getf (spvi-options i) :version))

  (defun spv-inst-key (set name)
    (if set
        (concatenate 'string (string-upcase set) "/" (string-upcase name))
        (string-upcase name)))

  (defun spvi-sem (i)
    (gethash (spv-inst-key (spvi-set i) (spvi-name i)) *spv-sems*))

  (defun spv-find-kind (name &optional (errorp t))
    (or (spv-lookup (spv-name-string name) *spv-kinds* 100000)
        (and errorp (error "unknown SPIR-V operand kind ~A" name))))

  (defun spv-find-inst (name &optional set (errorp t))
    "-> (set . entry) for instruction NAME (or an alias) of extended set SET"
    (let* ((name (spv-name-string name))
           (e (if set
                  (spv-lookup name (cddr (assoc set *spv-ext-sets* :test #'string-equal)) 3)
                  (spv-lookup name *spv-inst-list* 4))))
      (if e
          (cons set e)
          (and errorp (error "unknown SPIR-V instruction ~A~@[ in ~A~]" name set)))))

  (defun spv-find-enum (kind name &optional (errorp t))
    "the enumerant NAME (string or symbol, or an alias) of operand kind KIND"
    (let ((k (spv-find-kind kind)))
      (or (spv-lookup (spv-name-string name) (spvk-enumerants k) 2)
          (and errorp (error "~A is not an enumerant of ~A" name (spvk-name k))))))

  (defun spv-enum-value (kind names)
    "the value of an enumerant, or of a list of BitEnum enumerants ORed"
    (if (listp names)
        (let ((v 0))
          (dolist (n names v) (setq v (logior v (spve-value (spv-find-enum kind n))))))
        (spve-value (spv-find-enum kind names)))))

(defmacro spv-grammar (&rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *spv-grammar* ',plist)
     nil))

(defmacro spv-kinds (&rest kinds)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *spv-kinds* ',kinds)
     nil))

(defmacro spv-insts (&rest insts)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *spv-inst-list* ',insts)
     nil))

(defmacro spv-ext-insts (set plist &rest insts)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *spv-ext-sets* (cons '(,set ,plist ,@insts)
                                (remove ,set *spv-ext-sets* :key #'car :test #'string=)))
     nil))

;; compile-time constants for run-time code
(defmacro spv-opcode (name &optional set)
  "the opcode of instruction NAME (in extended set SET)"
  (spvi-opcode (spv-find-inst name set)))

(defmacro spv-enum (kind &rest names)
  "the value of enumerant NAME of KIND; several names (a BitEnum) are ORed"
  (spv-enum-value kind names))
