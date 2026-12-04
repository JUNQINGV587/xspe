;;;; model.lisp - VAX CPU models: the VAX-11/780, MicroVAX II, VAX 8600 and NVAX from the one description, chosen at build time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One description serves the family [VAXARM]: each CPU is a model (core's
;;;; defmodel, docs/norm.md topic 9) and, as the 680x0's, its own ISA of one
;;;; state (VAX): every model file loaded is a model of the build
;;;; (XSPE_VAX_MODELS), and DEFVAX (defvax.lisp) defines an instruction once
;;;; per model, its body resolved for that model:
;;;;
;;;;   (defmodel uvax2 :family vax :pa-bits 22 :sid #x08000000 ...
;;;;     :features (:f-float :d-float :g-float :movc) :emulated (:string ...))
;;;;   (defisa uvax2 :width 16 :endian :little :state vax)
;;;;
;;;; The subsets [VAXARM], "Subsets" *(unverified)*. An implementation may
;;;; leave groups of instructions out of its hardware. What a model does with
;;;; an instruction of a group it lacks is the architecture's defined
;;;; behaviour, chosen at transpile time:
;;;;
;;;;   - a group in :emulated raises the emulation exception (SCB vector
;;;;     #xC8, or #xCC with PSL<FPD> set): the operands are evaluated and
;;;;     pushed with the opcode, for the operating system's emulator
;;;;     (exc.lisp, "the emulation frame");
;;;;   - another group the model lacks raises the reserved instruction fault
;;;;     (SCB vector #x10), which the operating system may also emulate.
;;;;
;;;; The groups (features: the model has them in hardware):
;;;;   :f-float :d-float :g-float :h-float   the floating data types' instructions
;;;;   :octaword   CLRO, MOVO, MOVAO, PUSHAO (and octaword operands)
;;;;   :movc       MOVC3 and MOVC5
;;;;   :string     the other character string instructions: CMPC3 CMPC5
;;;;               LOCC SKPC SCANC SPANC MATCHC MOVTC MOVTUC
;;;;   :crc        CRC
;;;;   :decimal    the packed decimal instructions (ADDP4 ... CVTTP), EDITPC
;;;;
;;;; and the properties
;;;;   :pa-bits    the physical address width: a physical address is cut to
;;;;               it before the bus sees it
;;;;   :sid        the system identification register's value (MFPR #62):
;;;;               the CPU type in bits 31-24 [VAXARM], "SID" *(unverified)*
;;;;   :iprs       the processor registers MTPR and MFPR reach beyond those
;;;;               every model has (vax-iprs), by number (sys.lisp); another
;;;;               number is a reserved operand fault
;;;;   :emulated   the groups the emulation exception serves (above)
;;;;   :float-errors  :fault or :trap: what a floating overflow, underflow
;;;;               or divide by zero is (fpu.lisp)
;;;;   :cycle-factor  the model's cycles per instruction against the
;;;;               VAX-11/780's, a percentage (cost.lisp, estimates)
;;;;
;;;; Everything is chosen at transpile time: the generated C has one
;;;; function per model and instruction and tests no model at run time
;;;; (docs/design.md, "Zero cost").

(in-package :isa.vax)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vax-models ()
    "the build's VAX models, as keywords, in load order"
    (mapcar (lambda (m) (intern (symbol-name m) :keyword)) (family-models 'vax)))

  (defun vax-model-isa (m)
    "the ISA symbol of model M (:uvax2 -> UVAX2), as DEFISA names it"
    (intern (symbol-name m) :isa.vax))

  (defun vax-sym (m suffix)
    "the symbol M-SUFFIX in ISA.VAX: a model's own function (uvax2-step)"
    (intern (concatenate 'string (symbol-name m) "-" (symbol-name suffix)) :isa.vax))

  ;; the processor registers every model has (sys.lisp): the stack
  ;; pointers 0-4, the page table registers 8-13, PCBB SCBB IPL ASTLVL
  ;; SIRR SISR 16-21, ICCS 24, TODR 27, MAPEN TBIA TBIS 56-58, SID 62
  ;; [VAXARM], "Processor Registers" *(unverified)*
  (defun vax-iprs (more)
    "the 64-bit set of the processor registers of a model with MORE"
    (let ((m 0))
      (dolist (n (append '(0 1 2 3 4 8 9 10 11 12 13 16 17 18 19 20 21 24 27 56 57 58 62) more))
        (setq m (logior m (ash 1 n))))
      m)))

(defmacro with-vax-model ((m) &body body)
  "BODY with model M's ISA (M a keyword) in scope"
  `(with-isa (,(vax-model-isa m)) ,@body))

;;; A model's own functions (as the 680x0's DEFM68KFN): (defvaxfn name
;;; (args) body) defines M-NAME for every model, BODY with the model's ISA
;;; in scope and in a block VAX-SEM, which a raise leaves; (mcall name
;;; args...) in a body calls the one of the model in scope.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *vax-fn-types* (make-hash-table :test #'equal) "a model function's result type, by name"))

;; NAME is a symbol, or (name type) with the type of its result (default
;; (unsigned-byte 32))
(defmacro defvaxfn (name-spec args &body body)
  (let ((decls (loop while (and (consp (car body)) (eq (caar body) 'declare)) collect (pop body)))
        (name (if (consp name-spec) (first name-spec) name-spec))
        (type (if (consp name-spec) (second name-spec) '(unsigned-byte 32))))
    (setf (gethash (symbol-name name) *vax-fn-types*) type)
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setf (gethash ,(symbol-name name) *vax-fn-types*) ',type))
       ,@(mapcar (lambda (m)
                   `(defun ,(vax-sym m name) (cpu ,@(mapcar (lambda (a) (if (consp a) (first a) a)) args))
                      (declare (type vax cpu)
                               ,@(loop for a in args when (consp a) collect `(type ,(second a) ,(first a))))
                      ,@decls
                      (the ,type
                           (with-isa (,(vax-model-isa m))
                             (block vax-sem ,@body)))))
                 (vax-models))
       ',name)))

(defmacro mcall (name &rest args &environment env)
  `(the ,(gethash (symbol-name name) *vax-fn-types* '(unsigned-byte 32))
        (,(vax-sym (isa-in-scope env `(mcall ,name)) name) cpu ,@args)))
