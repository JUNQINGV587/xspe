;;;; model.lisp - SuperH CPU models: every member of the family from the one description, chosen at build time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One description serves the family: the SH-1 (SH7032 class), the SH-2
;;;; (SH7604, the Sega Saturn's two CPUs), the SH-3 (SH7708/SH7709 class,
;;;; without DSP and FPU) and the SH-4 (SH7750/SH7091, the Dreamcast's
;;;; CPU) [SH1SH2PM] [SH3SM] [SH4SM]. Each is a model (core's defmodel,
;;;; docs/norm.md topic 9) and, as the 680x0's, its own ISA of one state
;;;; (SH): every model file loaded is a model of the build
;;;; (XSPE_SH_MODELS), and DEFSH (defsh.lisp) defines an instruction once
;;;; per model whose encoding table (gen/opcodes.lisp) has it:
;;;;
;;;;   (defmodel sh4 :family sh :level 4 :endian :little :fpu t :mmu :sh4 ...)
;;;;   (defisa sh4 :width 16 :endian :little :state sh)
;;;;
;;;; What differs between the models is a property or a feature, read in a
;;;; body by model-value, model-has, feature-case and model-case:
;;;;
;;;;   :level      1 2 3 4: the SH-1's to the SH-4's programming model. Level
;;;;               3 and up have banked registers, SSR and SPC, and the
;;;;               exception model of EXPEVT, INTEVT and VBR offsets; level
;;;;               1 and 2 stack SR and PC and read a vector table
;;;;   :endian     :big or :little, the byte order of every access. The
;;;;               SH-1 and SH-2 are big-endian; the SH-3 and SH-4 choose by
;;;;               a pin at reset, which a model fixes [SH4SM] 2.? *(unverified)*
;;;;   :addr-mask  level 1 and 2: the bits of an address below #x40000000
;;;;               that reach the bus (the cache areas mirror) [MAME] sh7604.cpp
;;;;   :sr-mask    the bits of SR that the model has [MAME] sh.h, sh4comn.h
;;;;   :fpu        t when the model has the SH-4's FPU (fpu.lisp)
;;;;   :mmu        nil, :sh3 or :sh4: the MMU the model has (mmu.lisp)
;;;;   :ccn-base   level 3 and 4: the address of the control registers of
;;;;               the CPU core (PTEH ...): #xFFFFFFF0's area on the SH-3,
;;;;               #xFF000000 on the SH-4 [MAME] sh4.cpp ccn_map
;;;;
;;;; Everything is chosen at transpile time: the generated C has one
;;;; function per model and instruction and tests no model at run time
;;;; (docs/design.md, "Zero cost").

(in-package :isa.sh)

;; the build's models of the family (src/core/model.lisp, cmake/models.cmake); each names its own ISA
(define-model-family sh)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun sh-models ()
    "the build's SuperH models, as keywords, in load order"
    (mapcar (lambda (m) (intern (symbol-name m) :keyword)) (family-models 'sh)))

  (defun sh-model-isa (m)
    "the ISA symbol of model M (:sh4 -> SH4), as DEFISA names it"
    (model-isa-of m (intern (symbol-name m) :isa.sh)))

  (defun sh-sym (m suffix)
    "the symbol M-SUFFIX in ISA.SH: a model's own function (sh4-step)"
    (intern (concatenate 'string (symbol-name m) "-" (symbol-name suffix)) :isa.sh)))

(defmacro with-sh-model ((m) &body body)
  "BODY with model M's ISA (M a keyword) in scope"
  `(with-isa (,(sh-model-isa m)) ,@body))

;;; A model's own functions. A helper that needs the model (its address
;;; map, its MMU) and is too large to be a macro is a function per model:
;;;
;;;   (defshfn read32 (a) body...)     SH1-READ32, SH4-READ32 ...
;;;   (mcall read32 a)                 in a body: the model's own
;;;
;;; DEFSHFN defines (M-NAME cpu args...) for every model, BODY with the
;;; model's ISA in scope and in a block SH-SEM, which a raise leaves
;;; (state.lisp's defexceptions :exit). Both are resolved at transpile
;;; time.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *sh-fn-types* (make-hash-table :test #'equal) "a model function's result type, by name"))

;; NAME is a symbol, or (name type) with the type of its result (the
;; default: (unsigned-byte 32)); an argument is a symbol (32 bits) or
;; (name type)
(defmacro defshfn (name-spec args &body body)
  (let ((decls (loop while (and (consp (car body)) (eq (caar body) 'declare)) collect (pop body)))
        (name (if (consp name-spec) (first name-spec) name-spec))
        (type (if (consp name-spec) (second name-spec) '(unsigned-byte 32))))
    (setf (gethash (symbol-name name) *sh-fn-types*) type)
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setf (gethash ,(symbol-name name) *sh-fn-types*) ',type))
       ,@(mapcar (lambda (m)
                   `(defun ,(sh-sym m name) (cpu ,@(mapcar (lambda (a) (if (consp a) (first a) a)) args))
                      (declare (type sh cpu)
                               ,@(loop for a in args
                                       collect (if (consp a)
                                                   `(type ,(second a) ,(first a))
                                                   `(type (unsigned-byte 32) ,a))))
                      ,@decls
                      (the ,type
                           (with-isa (,(sh-model-isa m))
                             (block sh-sem ,@body)))))
                 (sh-models))
       ',name)))

(defmacro mcall (name &rest args &environment env)
  `(the ,(gethash (symbol-name name) *sh-fn-types* '(unsigned-byte 32))
        (,(sh-sym (isa-in-scope env `(mcall ,name)) name) cpu ,@args)))

;; the clause of CLAUSES whose key (a value or a list of values, t the
;; default) holds the model's property KEY: chosen at transpile time
(defmacro prop-case (key &rest clauses &environment env)
  (let* ((v (model-prop (isa-model (isa-in-scope env `(prop-case ,key))) key))
         (c (find-if (lambda (c) (or (eq (car c) t) (eql (car c) v)
                                     (and (consp (car c)) (member v (car c)))))
                     clauses)))
    (and c `(progn ,@(cdr c)))))
