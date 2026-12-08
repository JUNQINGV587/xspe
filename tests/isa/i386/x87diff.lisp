;;;; x87diff.lisp - the x87 forms (src/isa/x86/x87forms.lisp) on IA-32 against this machine's own x87.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; tests/isa/x86/x87case.lisp's runner, in IA-32's package, through I386-STEP.

(in-package :isa.i386)

(isa.x86::define-x87diff :i386)
