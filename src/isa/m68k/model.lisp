;;;; model.lisp - 680x0 CPU models: every member of the family from the one description, chosen at build time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One description serves the whole family [M68000PM]: the 68000, 68008,
;;;; 68010, 68EC020, 68020, 68EC030, 68030, 68EC040, 68LC040, 68040,
;;;; 68EC060, 68LC060, 68060, the CPU32 (68332 class) and the SCC68070.
;;;; Each is a model (core's defmodel, docs/norm.md topic 9) and, as MIPS's
;;;; models, its own ISA of one state (M68K): every model file loaded is a
;;;; model of the build (XSPE_M68K_MODELS), and DEFM68K (defm68k.lisp)
;;;; defines an instruction once per model whose encoding table
;;;; (gen/opcodes.lisp) has it, its body resolved for that model:
;;;;
;;;;   (defmodel m68030 :family m68k :level 2 :addr-bits 32 :frames :m68020
;;;;     :fpu :68882 :mmu :68030 :features (:vbr :msp :t0 ...))
;;;;   (defisa m68030 :width 32 :endian :big :state m68k)
;;;;
;;;; What differs between the models is a property or a feature, read in a
;;;; body by model-value, model-has, feature-case and model-case:
;;;;
;;;;   :level      0 the 68000's programming model (no VBR, 3-word frames),
;;;;               1 the 68010's, 2 the 68020's and later (scaled index,
;;;;               the full extension word, 32-bit multiply and divide ...)
;;;;   :addr-bits  the address bus: 24 (68000, 68010, 68EC020, CPU32,
;;;;               SCC68070), 20 (68008 in its 48-pin package), 32; an
;;;;               address is cut to it before the bus sees it
;;;;   :frames     the stack frames of exceptions: :m68000 :m68010 :m68020
;;;;               (68020 and 68030) :m68040 :m68060 :cpu32 :scc68070 (exc.lisp)
;;;;   :sr-mask    the status register bits the model implements
;;;;   :fpu        nil (none), :68881 or :68882 (a coprocessor at ID 1; they differ in
;;;;               their FSAVE frames), :m68040
;;;;               or :m68060 (the built-in subsets, fpu.lisp)
;;;;   :mmu        nil (none), :68851 (with a 68020), :68030, :68040, :68060 (mmu.lisp)
;;;;   :cacr-mask  the CACR bits the model implements
;;;; and the features
;;;;   :odd-fault  a word or long access at an odd address is an address
;;;;               error (68000, 68008, 68010, CPU32, SCC68070); the 68020
;;;;               and later access any alignment, but fetch only even
;;;;   :vbr        the vector base register (68010 and later, CPU32)
;;;;   :msp        the master stack pointer and SR's M bit (68020, 68030, 68040)
;;;;   :t0         SR's T0, trace on a change of flow (68020 to 68040, CPU32)
;;;;   :caar       the cache address register (68020, 68030)
;;;;   :scaled     the index of a brief extension word is scaled (level 2, CPU32)
;;;;   :full-ext   the full extension word (base and outer displacements,
;;;;               memory indirect: level 2, not the CPU32)
;;;;   :mul64      MULU.L/MULS.L and DIVU.L/DIVS.L with a 64-bit operand in
;;;;               hardware (the 68060 traps them as unimplemented integer)
;;;;   :unimp-int  the 68060's unimplemented integer instructions, which it
;;;;               traps to vector 61: MOVEP, CAS2, CHK2/CMP2, the 64-bit
;;;;               MULL/DIVL, CAS on a misaligned operand [MC68060UM] 1.6.1
;;;;               *(unverified)*
;;;;
;;;; Everything is chosen at transpile time: the generated C has one
;;;; function per model and instruction and tests no model at run time
;;;; (docs/design.md, "Zero cost").

(in-package :isa.m68k)

;; the build's models of the family (src/core/model.lisp, cmake/models.cmake); each names its own ISA
(define-model-family m68k)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun m68k-models ()
    "the build's 680x0 models, as keywords, in load order"
    (mapcar (lambda (m) (intern (symbol-name m) :keyword)) (family-models 'm68k)))

  (defun m68k-model-isa (m)
    "the ISA symbol of model M (:m68030 -> M68030), as DEFISA names it"
    (model-isa-of m (intern (symbol-name m) :isa.m68k)))

  (defun m68k-sym (m suffix)
    "the symbol M-SUFFIX in ISA.M68K: a model's own function (m68030-step)"
    (intern (concatenate 'string (symbol-name m) "-" (symbol-name suffix)) :isa.m68k)))

(defmacro with-m68k-model ((m) &body body)
  "BODY with model M's ISA (M a keyword) in scope"
  `(with-isa (,(m68k-model-isa m)) ,@body))

;;; A model's own functions. A helper that needs the model (its address
;;; bus, its MMU, its frames) and is too large to be a macro is a function
;;; per model, as the step is:
;;;
;;;   (defm68kfn ea (mode reg size) body...)     M68000-EA, M68030-EA ...
;;;   (mcall ea mode reg size)                   in a body: the model's own
;;;
;;; DEFM68KFN defines (M-NAME cpu args...) for every model, BODY with the
;;; model's ISA in scope and in a block M68K-SEM, which a raise leaves
;;; (state.lisp's defexceptions :exit); MCALL calls the function of the
;;; model in scope. Both are resolved at transpile time.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *m68k-fn-types* (make-hash-table :test #'equal) "a model function's result type, by name"))

;; NAME is a symbol, or (name type) with the type of its result, which
;; MCALL then declares (the default: (unsigned-byte 32))
(defmacro defm68kfn (name-spec args &body body)
  (let ((decls (loop while (and (consp (car body)) (eq (caar body) 'declare)) collect (pop body)))
        (name (if (consp name-spec) (first name-spec) name-spec))
        (type (if (consp name-spec) (second name-spec) '(unsigned-byte 32))))
    (setf (gethash (symbol-name name) *m68k-fn-types*) type)
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setf (gethash ,(symbol-name name) *m68k-fn-types*) ',type))
       ,@(mapcar (lambda (m)
                   `(defun ,(m68k-sym m name) (cpu ,@(mapcar (lambda (a) (if (consp a) (first a) a)) args))
                      (declare (type m68k cpu)
                               ,@(loop for a in args when (consp a) collect `(type ,(second a) ,(first a))))
                      ,@decls
                      (the ,type
                           (with-isa (,(m68k-model-isa m))
                             (block m68k-sem ,@body)))))
                 (m68k-models))
       ',name)))

(defmacro mcall (name &rest args &environment env)
  `(the ,(gethash (symbol-name name) *m68k-fn-types* '(unsigned-byte 32))
        (,(m68k-sym (isa-in-scope env `(mcall ,name)) name) cpu ,@args)))

;; the clause of CLAUSES whose key (a value or a list of values, t the
;; default) holds the model's property KEY: chosen at transpile time
(defmacro prop-case (key &rest clauses &environment env)
  (let* ((v (model-prop (isa-model (isa-in-scope env `(prop-case ,key))) key))
         (c (find-if (lambda (c) (or (eq (car c) t) (eql (car c) v)
                                     (and (consp (car c)) (member v (car c)))))
                     clauses)))
    (and c `(progn ,@(cdr c)))))
