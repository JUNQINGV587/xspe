;;;; grammar.lisp - the SPIR-V grammar as compile-time tables.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/kinds.lisp, gen/insts.lisp and gen/glsl450.lisp (generated from
;;;; SPIRV-Headers by tools/spvgen) are calls to the macros below. Each call
;;;; registers its entry at compile time and expands to nothing at run time:
;;;; the grammar is compile-time data for the semantics (sem.lisp) and the
;;;; encoder (emit.lisp), which turn names into opcodes and enumerant values
;;;; while they expand.
;;;;
;;;; Names are the grammar's ("OpIAdd", "StorageBuffer", "1D"), looked up
;;;; without case, so a symbol works where it reads as one: OpIAdd, 'Block.

(eval-when (:compile-toplevel :load-toplevel :execute)

  ;; an operand: (kind-name operand-name quantifier), quantifier nil, :? or :*
  (defstruct (spv-kind-info (:conc-name spvk-))
    name           ; "StorageClass"
    category       ; :bit-enum :value-enum :id :literal :composite
    bases          ; for :composite, the kinds of its parts
    enumerants)    ; list of spv-enum-info in grammar order

  (defstruct (spv-enum-info (:conc-name spve-))
    name value params caps exts version
    aliases)       ; upper-cased

  (defstruct (spv-inst-info (:conc-name spvi-))
    name           ; "OpIAdd" or, for an extended instruction, "FindUMsb"
    set            ; nil for core, else the set's name ("GLSL.std.450")
    opcode
    class          ; "Arithmetic" ...
    operands       ; ((kind name quantifier) ...)
    caps exts version
    sem)           ; the semantics registered by DEFSPV, or nil

  (defvar *spv-grammar* nil "(:magic m :version (major minor) :revision r)")
  (defvar *spv-kinds* (make-hash-table :test 'equal))
  (defvar *spv-insts* (make-hash-table :test 'equal))
  (defvar *spv-inst-list* nil "core instructions, newest first")
  (defvar *spv-ext-sets* nil "((set-name :version v :revision r) ...)")

  (defun spv-key (name)
    (string-upcase (if (symbolp name) (symbol-name name) name)))

  (defun spv-inst-key (set name)
    (if set (concatenate 'string (spv-key set) "/" (spv-key name)) (spv-key name)))

  (defun spv-find-kind (name &optional (errorp t))
    (or (gethash (spv-key name) *spv-kinds*)
        (and errorp (error "unknown SPIR-V operand kind ~S" name))))

  (defun spv-find-inst (name &optional set (errorp t))
    (or (gethash (spv-inst-key set name) *spv-insts*)
        (and errorp (error "unknown SPIR-V instruction ~A~@[ in ~A~]" name set))))

  (defun spv-find-enum (kind name &optional (errorp t))
    "the enumerant NAME (string or symbol, or an alias) of operand kind KIND"
    (let* ((k (spv-find-kind kind)) (key (spv-key name))
           (e (find-if (lambda (e) (or (string= (spv-key (spve-name e)) key)
                                       (member key (spve-aliases e) :test #'string=)))
                       (spvk-enumerants k))))
      (or e (and errorp (error "~A is not an enumerant of ~A" name (spvk-name k))))))

  (defun spv-enum-value (kind names)
    "the value of an enumerant, or of a list of BitEnum enumerants ORed"
    (if (listp names)
        (let ((v 0))
          (dolist (n names v) (setq v (logior v (spve-value (spv-find-enum kind n))))))
        (spve-value (spv-find-enum kind names))))

  (defun spv-split-options (rest)
    "(items... :key value ...) -> items, plist"
    (let ((items nil))
      (loop while (and rest (not (keywordp (car rest))))
            do (push (pop rest) items))
      (values (nreverse items) rest)))

  (defun spv-register-inst (set name opcode class operands options)
    (let* ((old (gethash (spv-inst-key set name) *spv-insts*))
           (i (make-spv-inst-info :name name :set set :opcode opcode :class class
                                  :operands operands
                                  :caps (getf options :caps) :exts (getf options :exts)
                                  :version (getf options :version)
                                  :sem (and old (spvi-sem old)))))
      (setf (gethash (spv-inst-key set name) *spv-insts*) i)
      (dolist (a (getf options :aliases))
        (setf (gethash (spv-inst-key set a) *spv-insts*) i))
      (unless (or set old) (push i *spv-inst-list*))
      i)))

(defmacro spv-grammar (&rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *spv-grammar* ',plist)
     nil))

;; (spv-kind "Name" :category [:bases (...)] (enumerant value options...) ...)
(defmacro spv-kind (name category &rest rest)
  (let ((bases nil))
    (when (eq (car rest) :bases)
      (setq bases (cadr rest) rest (cddr rest)))
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (setf (gethash (spv-key ,name) *spv-kinds*)
             (make-spv-kind-info
              :name ,name :category ,category :bases ',bases
              :enumerants
              (mapcar (lambda (e)
                        (let ((o (cddr e)))
                          (make-spv-enum-info :name (first e) :value (second e)
                                              :params (getf o :params) :caps (getf o :caps)
                                              :exts (getf o :exts)
                                              :aliases (mapcar #'spv-key (getf o :aliases))
                                              :version (getf o :version))))
                      ',rest)))
       nil)))

;; (spv-inst "OpName" opcode "Class" (operands...) options...)
(defmacro spv-inst (name opcode class operands &rest options)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (spv-register-inst nil ,name ,opcode ,class ',operands ',options)
     nil))

(defmacro spv-ext-set (name &rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *spv-ext-sets* (cons (cons ,name ',plist)
                                (remove ,name *spv-ext-sets* :key #'car :test #'string=)))
     nil))

;; (spv-ext-inst "Set" "Name" opcode (operands...) options...)
(defmacro spv-ext-inst (set name opcode operands &rest options)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (spv-register-inst ,set ,name ,opcode "ExtInst" ',operands ',options)
     nil))

;; compile-time constants for run-time code
(defmacro spv-opcode (name &optional set)
  "the opcode of instruction NAME (in extended set SET)"
  (spvi-opcode (spv-find-inst name set)))

(defmacro spv-enum (kind &rest names)
  "the value of enumerant NAME of KIND; several names (a BitEnum) are ORed"
  (spv-enum-value kind names))
