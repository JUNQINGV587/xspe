;;;; x87diff.lisp - the x87 forms (src/isa/x86/x87forms.lisp) on x86-64 against this machine's own x87.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; x87case.lisp's runner, in x86-64's package, through X86-STEP.

(in-package :isa.x86)

(define-x87diff :x86)
