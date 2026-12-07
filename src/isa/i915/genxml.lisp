;;;; genxml.lisp - Intel's genxml as Lisp: DEFI915-ENUM, -STRUCT, -CMD, -REG, their lookups and the packing of a dword.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/structs.lisp, gen/cmds.lisp and gen/mmio.lisp (tools/i915gen, from Mesa's genxml [MESAINTEL]) are
;;;; one form per item of each generation's description, one form for every generation where it reads
;;;; the same (:gens, Mesa's verx10):
;;;;
;;;;   (defi915-enum "3D_Compare_Function" :gens (...) :prefix "COMPAREFUNCTION" ("ALWAYS" 0) ...)
;;;;   (defi915-struct "VERTEX_BUFFER_STATE" :length 4 :gens (90) ("Buffer Pitch" 0 11 "uint") ...)
;;;;   (defi915-cmd "3DSTATE_VF" :length 2 :bias 2 :engine "render" :gens (90)
;;;;     ("DWord Length" 0 7 "uint" :default 0) ... ("Cut Index" 32 63 "uint"))
;;;;   (defi915-reg "CS_GPR" #x2600 :length 2 :gens (...) ...)
;;;;
;;;; A field is (name low high type . plist): its bits from the element's bit 0 (dword * 32 + bit), its
;;;; type a builtin (uint int bool float address offset mbo mbz), a fixed-point uM.N or sM.N, or the
;;;; name of an enum or a struct; the plist :default, :prefix, :nonzero, :values (inline enum values,
;;;; (name number [:dont-use t])) and :outside (the field lies past the element's :length: Mesa's pack
;;;; writes the length only). A group is (:group start count size [:outside t] item ...), its items'
;;;; bits relative to each element's start (start + i * size); a count of 0 repeats to the command's end.
;;;;
;;;; At compile time, for the build's model (its :gen):
;;;;   (i915-cmd-spec "3DSTATE_VF") (i915-struct-spec N) (i915-reg-spec N) (i915-enum-spec N)
;;;;                                       the form on the generation, (name plist . items)
;;;;   (i915-field-spec spec "Cut Index")  a field of the form's top level
;;;;   (i915-enum-value-of "3D_Compare_Function" "LESS")   a value, named without the enum's :prefix
;;;;   (i915-pack-dword spec d '(("Cut Index" 5)))   dword D of the element: the defaults, the mbo bits,
;;;;                                       the values given (a number, or a name of the field's enum
;;;;                                       or of its inline values)
;;;;   (i915-cmd-opcode spec)              (opcode mask): what identifies a command's header
;;;;   (i915-cmd-of word engine)           the commands a header dword can be on an engine
;;;; and for run time, macros that leave constants:
;;;;   (i915-cmd-header "MI_NOOP")         the header dword (dword 0 with its defaults)
;;;;   (i915-cmd-length "3DSTATE_VF")      its length in dwords
;;;;   (i915-dword :cmd "3DSTATE_VF" 1 ("Cut Index" x))  a dword with fields set (a form's low bits)
;;;;   (i915-reg "CS_GPR")                 a register's MMIO offset (bytes)
;;;;   (i915-field :reg "L3CNTLREG" "URB Allocation" word)  a field of a dword (its dword's bits)
;;;;   (i915-enum-value "3D_Prim_Topo_Type" "TRILIST")
;;;; Each refuses, naming what it was given and what the generation has.

(in-package :isa.i915)

;;; ---- the model ------------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun i915-model ()
    "the build's Intel GPU model (model/<name>.lisp): its name"
    (let ((ms (family-models 'i915 :gpu)))
      (cond ((null ms) (error "no Intel GPU model is loaded (src/isa/i915/model/<name>.lisp)"))
            ((cdr ms) (error "two Intel GPU models are loaded (~{~(~A~)~^, ~}): a build has one" ms))
            (t (first ms)))))

  (defun i915-gen ()
    "the model's genxml generation, Mesa's verx10 (90 for gen 9 and 9.5, 120 for gen 12)"
    (model-prop (i915-model) :gen))

  (defun i915-encoding ()
    "the model's EU instruction encoding (gen/eu.lisp: \"Pre_Xe\", \"Xe\")"
    (model-prop (i915-model) :eu-encoding)))

;;; ---- the tables -----------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *i915-enums* nil "((name plist value...) ...), the last defined first; a value (name number . plist)")
  (defvar *i915-structs* nil "((name plist item...) ...), the last defined first")
  (defvar *i915-cmds* nil "((name plist item...) ...), the last defined first")
  (defvar *i915-regs* nil "((name plist item...) ...), the last defined first; the plist has :num")

  (defun i915-split-options (args)
    "ARGS as (keyword value ...) then lists: (values plist lists)"
    (let ((plist nil))
      (loop while (and args (keywordp (car args)))
            do (push (pop args) plist) (push (pop args) plist))
      (values (nreverse plist) args))))

(defmacro defi915-enum (name &rest args)
  (multiple-value-bind (plist values) (i915-split-options args)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (push '(,name ,plist ,@values) *i915-enums*)
       ,name)))

(defmacro defi915-struct (name &rest args)
  (multiple-value-bind (plist items) (i915-split-options args)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (push '(,name ,plist ,@items) *i915-structs*)
       ,name)))

(defmacro defi915-cmd (name &rest args)
  (multiple-value-bind (plist items) (i915-split-options args)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (push '(,name ,plist ,@items) *i915-cmds*)
       ,name)))

(defmacro defi915-reg (name num &rest args)
  (multiple-value-bind (plist items) (i915-split-options args)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (push '(,name (:num ,num ,@plist) ,@items) *i915-regs*)
       ,name)))

;;; ---- lookups (compile time) -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun i915-table (kind)
    (ecase kind (:enum *i915-enums*) (:struct *i915-structs*) (:cmd *i915-cmds*) (:reg *i915-regs*)))

  (defun i915-kind-text (kind)
    (ecase kind (:enum "enum") (:struct "struct") (:cmd "command") (:reg "register")))

  (defun i915-forms-on (kind &optional (gen (i915-gen)))
    "every form of KIND (:enum :struct :cmd :reg) on GEN, in the files' order"
    (remove-if-not (lambda (f) (member gen (getf (second f) :gens))) (reverse (i915-table kind))))

  (defun i915-spec (kind name &optional (gen (i915-gen)))
    "the form of KIND named NAME on GEN; an error naming the generations it is on when GEN has none"
    (let* ((all (remove-if-not (lambda (f) (string= (first f) name)) (reverse (i915-table kind))))
           (here (remove-if-not (lambda (f) (member gen (getf (second f) :gens))) all)))
      (cond ((null all) (error "no ~A ~A in Mesa's genxml (src/isa/i915/gen)" (i915-kind-text kind) name))
            ((null here)
             (error "the ~A ~A does not exist on gen ~D (it exists on gen~{ ~D~})" (i915-kind-text kind) name gen
                    (sort (copy-list (reduce #'append (mapcar (lambda (f) (getf (second f) :gens)) all))) #'<)))
            ((cdr here) (error "the ~A ~A has ~D forms on gen ~D" (i915-kind-text kind) name (length here) gen))
            (t (first here)))))

  (defun i915-enum-spec (name &optional (gen (i915-gen))) (i915-spec :enum name gen))
  (defun i915-struct-spec (name &optional (gen (i915-gen))) (i915-spec :struct name gen))
  (defun i915-cmd-spec (name &optional (gen (i915-gen))) (i915-spec :cmd name gen))
  (defun i915-reg-spec (name &optional (gen (i915-gen))) (i915-spec :reg name gen))

  (defun i915-spec-fields (spec)
    "the fields of a struct's, command's or register's form SPEC at its top level (not in a group)"
    (remove-if (lambda (i) (eq (first i) :group)) (cddr spec)))

  (defun i915-field-spec (spec field)
    "field FIELD (name low high type . plist) of form SPEC's top level"
    (or (find field (i915-spec-fields spec) :key #'first :test #'string=)
        (error "~A has no field ~S (its fields: ~{~S~^ ~})" (first spec) field
               (mapcar #'first (i915-spec-fields spec)))))

  (defun i915-enum-value-of (enum value &optional (gen (i915-gen)))
    "the number of value VALUE of ENUM on GEN; a value Mesa marks dont_use is refused, as its pack asserts"
    (let* ((e (i915-enum-spec enum gen))
           (v (find value (cddr e) :key #'first :test #'string=)))
      (cond ((null v) (error "the enum ~A has no value ~A on gen ~D (its values: ~{~A~^ ~})" enum value gen
                             (mapcar #'first (cddr e))))
            ((getf (cddr v) :dont-use)
             (error "the enum ~A's value ~A is marked dont_use in genxml (Mesa's pack refuses it)" enum value))
            (t (second v)))))

  (defun i915-field-value (field value gen owner)
    "VALUE for FIELD: a number checked against the field's width, or a name of its inline values or of its
     type's enum"
    (destructuring-bind (name lo hi type &rest plist) field
      (let ((w (1+ (- hi lo))))
        (cond ((integerp value)
               (let ((v (if (and (< value 0) (member type '("int") :test #'string=)) (ldb (byte w 0) value) value)))
                 (unless (< -1 v (ash 1 w))
                   (error "~A.~A holds ~D bit~A: ~D does not fit" owner name w (if (= w 1) "" "s") value))
                 v))
              ((stringp value)
               (let ((iv (find value (getf plist :values) :key #'first :test #'string=)))
                 (cond (iv (when (getf (cddr iv) :dont-use)
                             (error "~A.~A's value ~A is marked dont_use in genxml" owner name value))
                           (i915-field-value field (second iv) gen owner))
                       ((find-if (lambda (e) (and (string= (first e) type) (member gen (getf (second e) :gens))))
                                 *i915-enums*)
                        (i915-field-value field (i915-enum-value-of type value gen) gen owner))
                       (t (error "~A.~A (type ~A) has no value named ~A" owner name type value)))))
              (t (error "~A.~A: ~S is no number or name" owner name value))))))

  (defun i915-pack-dword (spec dword values &optional (gen (i915-gen)) (defaults t))
    "dword DWORD of form SPEC with VALUES ((field value) ...) set, the other fields at their :default (none
     when DEFAULTS is nil), the mbo fields all ones (gen_pack_header.py's pack); fields of the top level only"
    (dolist (v values) (i915-field-spec spec (first v)))
    (let ((word 0) (base (* 32 dword)))
      (dolist (f (i915-spec-fields spec) word)
        (destructuring-bind (name lo hi type &rest plist) f
          (when (and (<= lo (+ base 31)) (>= hi base))
            (let* ((given (assoc name values :test #'string=))
                   (v (cond (given (i915-field-value f (second given) gen (first spec)))
                            ((string= type "mbo") (1- (ash 1 (1+ (- hi lo)))))
                            (defaults (getf plist :default))))
                   (from (max lo base)) (to (min hi (+ base 31))))
              (when v
                (setq word (logior word (ash (ldb (byte (1+ (- to from)) (- from lo)) v) (- from base)))))))))))

  (defun i915-cmd-opcode (spec)
    "(opcode mask) of command form SPEC as Mesa's decoder reads a header (intel_decoder.c): the defaults of
     dword 0's fields that lie in bits 16 to 31"
    (let ((op 0) (mask 0))
      (dolist (f (i915-spec-fields spec) (list op mask))
        (destructuring-bind (name lo hi type &rest plist) f
          (declare (ignore name type))
          (when (and (>= lo 16) (<= hi 31) (getf plist :default))
            (let ((m (ash (1- (ash 1 (1+ (- hi lo)))) lo)))
              (setq mask (logior mask m) op (logior op (logand m (ash (getf plist :default) lo))))))))))

  (defun i915-cmd-engines (spec)
    "the engines a command runs on: its :engine's names, every engine without one (intel_decoder.c)"
    (let ((e (getf (second spec) :engine)) (out nil) (start 0))
      (if (null e)
          (list "render" "compute" "video" "blitter")
          (loop for i from 0 to (length e)
                do (when (or (= i (length e)) (char= (char e i) #\|))
                     (push (subseq e start i) out)
                     (setq start (1+ i)))
                finally (return (nreverse out))))))

  (defun i915-cmd-of (word engine &optional (gen (i915-gen)))
    "the names of the commands on ENGINE (\"render\", \"compute\", \"video\", \"blitter\") whose header WORD
     can be, in the files' order"
    (let ((out nil))
      (dolist (c (i915-forms-on :cmd gen) (nreverse out))
        (destructuring-bind (op mask) (i915-cmd-opcode c)
          (when (and (/= mask 0) (= (logand word mask) op) (member engine (i915-cmd-engines c) :test #'string=))
            (push (first c) out)))))))

;;; ---- run-time macros ------------------------------------------------------------------------------

(defmacro i915-reg (name)
  "a register's MMIO offset in bytes"
  (getf (second (i915-reg-spec name)) :num))

(defmacro i915-cmd-length (name)
  "a command's length in dwords (its fixed part)"
  (or (getf (second (i915-cmd-spec name)) :length) (error "the command ~A has no length in genxml" name)))

(defmacro i915-cmd-header (name)
  "a command's header: dword 0 with its defaults (its opcode and its DWord Length)"
  (i915-pack-dword (i915-cmd-spec name) 0 nil))

(defmacro i915-dword (kind name dword &rest values)
  "dword DWORD of the KIND (:cmd :struct :reg) NAME with VALUES ((field value) ...): constants packed now; a
   form's low bits go to a field that lies in the dword"
  (let* ((spec (i915-spec kind name))
         (consts (remove-if-not (lambda (v) (or (integerp (second v)) (stringp (second v)))) values))
         (forms (remove-if (lambda (v) (or (integerp (second v)) (stringp (second v)))) values))
         (word (i915-pack-dword spec dword consts))
         (terms nil))
    (dolist (v forms)
      (destructuring-bind (fname lo hi &rest rest) (i915-field-spec spec (first v))
        (declare (ignore rest))
        (unless (and (>= lo (* 32 dword)) (<= hi (+ 31 (* 32 dword))))
          (error "~A.~A (bits ~D..~D) is not in dword ~D alone: give it as a constant" name fname lo hi dword))
        ;; the field's default bits go: the form gives the field
        (setq word (logandc2 word (ash (1- (ash 1 (1+ (- hi lo)))) (- lo (* 32 dword)))))
        (push `(ash (ldb (byte ,(1+ (- hi lo)) 0) ,(second v)) ,(- lo (* 32 dword))) terms)))
    (cond ((null terms) word)
          ((= word 0) (if (cdr terms) `(logior ,@(reverse terms)) (first terms)))
          (t `(logior ,word ,@(reverse terms))))))

(defmacro i915-field (kind name field word)
  "field FIELD of KIND (:cmd :struct :reg) NAME read from WORD, the dword that holds it"
  (destructuring-bind (fname lo hi &rest rest) (i915-field-spec (i915-spec kind name) field)
    (declare (ignore rest))
    (unless (= (floor lo 32) (floor hi 32))
      (error "~A.~A (bits ~D..~D) spans dwords" name fname lo hi))
    `(bit-field ,word ,(mod lo 32) ,(1+ (- hi lo)))))

(defmacro i915-enum-value (enum value)
  (i915-enum-value-of enum value))
