;;;; defi386.lisp - IA-32's forms on defx86's machinery: the mode :i386 and its DEFX86.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (defx86 add.r/m32.r32 "01 /r" ((dest :rm gpr 32 :rw :mem 32) (src :reg gpr 32 :r)) ...)
;;;;
;;;; is src/isa/x86's form (defx86.lisp, src/isa/x86/README.md "The form")
;;;; for the description of mode :i386: the package ISA.I386, the state I386,
;;;; the GPRs EAX..EDI (32 bits, a write of 32 bits is the whole register),
;;;; EFLAGS, EIP, 32-bit effective addresses. Its forms come from the SDM's
;;;; rows valid in 32-bit protected mode (sdmgen --mode 32, gen/*.lisp). Each
;;;; form's (:cpuid ...) is the features it needs (model.lisp): the SDM's
;;;; CPUID column, and its page's processor. The form's function is defined
;;;; only when the build's model has them (model.lisp's header).

(in-package :isa.i386)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (define-x86-mode :i386 :package :isa.i386 :state 'i386
    :gprs '(eax ecx edx ebx esp ebp esi edi) :width 32 :flags 'eflags :pc 'eip :ea-type 'u32)

  (defun i386-form (name) (isa.x86::find-x86-form name (x86-mode :i386)))
  (defun i386-form-list () (isa.x86::x86-form-list (x86-mode :i386))))

(defmacro defx86 (name opcode operands &rest options-and-body)
  (let* ((options (loop for x in options-and-body while (and (consp x) (keywordp (car x))) collect x))
         (body (nthcdr (length options) options-and-body))
         (page (or (second (assoc :page options)) ""))
         (asm (or (second (assoc :asm options)) ""))
         (features (i386-form-features page asm (cdr (assoc :cpuid options))))
         (options (append (remove :cpuid options :key #'car) (when features `((:cpuid ,@features)))))
         (present (model-has-all (i386-model) features)))
    (if present
        `(defx86-in :i386 ,name ,opcode ,operands ,@options ,@body)
        ;; a form the model hasn't: registered (the decoder knows its bytes), no function
        `(progn
           (eval-when (:compile-toplevel :load-toplevel :execute)
             (isa.x86::register-x86-form ',name ,opcode ',operands ',(append options '((:absent t))) ',body
                                         (x86-mode :i386)))
           ',name))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun i386-form-refusal (f)
    "why form F (an x86-form) can't be named by code of the build's model, or nil"
    (unless (i386-form-in-model-p f)
      (format nil "the i386 form ~(~A~) needs ~S, which the model ~(~A~) hasn't" (x86f-name f) (x86f-cpuid f)
              (i386-model)))))

(defmacro i386-form-index (name)
  "the index of form NAME (read in any package), a constant; an error when the build's model hasn't it:
   no code names a form its CPU lacks"
  (let* ((n (if (and (consp name) (eq (car name) 'quote)) (second name) name))
         (f (i386-form (intern (symbol-name n) :isa.i386)))
         (why (i386-form-refusal f)))
    (when why (error "~A" why))
    (x86f-index f)))
