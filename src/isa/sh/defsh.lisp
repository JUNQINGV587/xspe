;;;; defsh.lisp - SuperH encodings (generated, gen/opcodes.lisp) and DEFSH, an instruction's semantics instantiated per model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings come from GNU binutils' opcode table (opcodes/sh-opc.h
;;;; [BINUTILS]) through tools/shgen, one line per encoding and set of
;;;; models,
;;;;
;;;;   (defshenc add.m.n "0011 n:4 m:4 1100" :in (:sh1 :sh2 :sh3 :sh4)
;;;;     :syntax "add Rm,Rn")
;;;;
;;;; in definsn's notation over the 16-bit word, with the models that have
;;;; it, binutils' syntax and (:also) its other spellings. DEFSHENC only
;;;; records it. The semantics name the instruction:
;;;;
;;;;   (defsh add.m.n (:doc "ADD Rm,Rn") body)
;;;;
;;;; is (definsn sh1 add.m.n "..." ...) and the same for every model whose
;;;; table has it, each body resolved for its model, inside a block SH-SEM
;;;; that a raise leaves. Options besides :doc:
;;;;
;;;;   (:only :sh3 :sh4)  instantiate for these models only
;;;;   (:no-slot)         the instruction changes the PC or SR: in a delay
;;;;                      slot it is a slot illegal instruction [SH4SM] 5.?
;;;;                      "Slot illegal instruction", [SH1SH2PM] 5.?
;;;;                      *(unverified)*
;;;;   (:privileged)      in user mode (SR.MD = 0, level 3 and 4) a general
;;;;                      illegal instruction, or in a delay slot a slot
;;;;                      illegal instruction
;;;;   (:fpu)             with SR.FD = 1 an FPU disable exception, or in a
;;;;                      delay slot a slot FPU disable exception [SH4SM]
;;;;                      5.? *(unverified)*

(in-package :isa.sh)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *sh-encodings* nil "((name encoding models syntax also) ...), the last defined first")

  (defun sh-encoding-entry (name m)
    "the table entry of instruction NAME in model M (a keyword), or nil"
    (find-if (lambda (e) (and (eq (first e) name) (member m (third e)))) *sh-encodings*))

  (defun sh-encoding (name m)
    "the encoding string of NAME in model M, or nil"
    (second (sh-encoding-entry name m)))

  (defun sh-encodings (&optional m)
    "every encoding read (of model M): ((name encoding models syntax also) ...) in order"
    (remove-if-not (lambda (e) (or (null m) (member m (third e)))) (reverse *sh-encodings*))))

(defmacro defshenc (name encoding &key in syntax also)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *sh-encodings*
           (cons (list ',name ,encoding ',in ,syntax ',also)
                 (remove-if (lambda (e) (and (eq (first e) ',name) (equal (third e) ',in)))
                            *sh-encodings*)))
     ',name))

;; the checks of the options (header), around BODY
(defmacro sh-guarded ((&key no-slot privileged fpu) &body body)
  (let ((b `(progn ,@body)))
    (when fpu
      (setq b `(if (= (reg-field sr fd) 1)
                   (if (= (sh-slot cpu) 1) (raise :slot-fpu-disable) (raise :fpu-disable))
                   ,b)))
    (when privileged
      (setq b `(if (privileged-p) ,b (if (= (sh-slot cpu) 1) (raise :slot-illegal) (raise :illegal)))))
    (when no-slot
      (setq b `(if (= (sh-slot cpu) 1) (raise :slot-illegal) ,b)))
    b))

(defmacro defsh (name &rest options-and-body)
  (let ((opts nil) (only nil) (guards nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (let ((o (pop body)))
               (case (car o)
                 (:only (setq only (cdr o)))
                 (:no-slot (setq guards (list* :no-slot t guards)))
                 (:privileged (setq guards (list* :privileged t guards)))
                 (:fpu (setq guards (list* :fpu t guards)))
                 (t (push o opts)))))
    (setq opts (nreverse opts))
    (unless (find name *sh-encodings* :key #'first)
      (error "DEFSH ~S: no such encoding in gen/opcodes.lisp" name))
    `(progn
       ,@(loop for m in (sh-models)
               for e = (sh-encoding-entry name m)
               when (and e (or (null only) (member m only)))
                 collect `(definsn ,(sh-model-isa m) ,name ,(second e) ,@opts
                            (block sh-sem
                              (sh-guarded ,guards ,@body)
                              0)))
       ',name)))

(defmacro defsh* (names &rest options-and-body)
  "DEFSH of each of NAMES with the same options and body"
  `(progn ,@(mapcar (lambda (n) `(defsh ,n ,@options-and-body)) names)))
