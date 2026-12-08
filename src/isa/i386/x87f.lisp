;;;; x87f.lisp - the x87's instruction forms on IA-32: src/isa/x86/x87forms.lisp's, and FXSAVE and FXRSTOR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The forms are src/isa/x86/x87forms.lisp's, one text for every x86
;;;; mode, defined here in the package of IA-32's mode. FXSAVE and FXRSTOR are this
;;;; table's rows (their names, m~3 and m~2, are those sdmgen gave IA-32's
;;;; misread operand 'm'); their images are x87stack.lisp's.

(in-package :isa.i386)

(define-x87-forms :i386)

(defx86 m~3 "NP 0F AE /0"
  ((dest :rm mem 8 :w))
  (:asm "FXSAVE m512byte") (:page "FXSAVE") (:opsize 32)
  (x87-fxsave cpu dest-ea))

(defx86 m~2 "NP 0F AE /1"
  ((src :rm mem 8 :r))
  (:asm "FXRSTOR m512byte") (:page "FXRSTOR") (:opsize 32)
  (x87-fxrstor cpu src-ea))
