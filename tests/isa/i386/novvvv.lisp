;;;; novvvv.lisp - a recompiler's vvvv on IA-32 (src/rec/emit.lisp's rec-emit-r and rec-emit-m call
;;;; i386-no-vvvv, src/isa/i386/enc.lisp): no form of 32-bit mode has one, so a register given there is said
;;;; with the form, and the run stops, where it was dropped before.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i386)

(i386-no-vvvv (i386-form-index addps.xmm.xmm/m128) 3)
(format t "NOT STOPPED~%")
