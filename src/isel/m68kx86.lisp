;;;; m68kx86.lisp - 68000 -> x86-64: client of the generic front (front.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair front-end of the Motorola 68000 (src/isa/m68k, model m68000) as
;;;; a guest and x86-64 (src/isa/x86) as a host, over the generic DEFINSN
;;;; front (front.lisp): every covering covers both the register results
;;;; (D0-D7, A0-A7, NPC) and the exact 16-bit SR (CCR) update, and is proved
;;;; by SAT (prove.lisp) and checked on random inputs (verify.lisp).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(m68k-x86-search m68k-x86-tilings m68k-x86-names *m68k-x86-groups*
            verify-m68k-x86 prove-m68k-variant prove-m68k-x86
            print-m68k-x86 print-m68k-x86-proofs dump-m68k-x86-tilings
            *m68k-x86-tilings*))

  (defvar *m68k-x86-tilings* nil
    "precomputed m68000 -> x86-64 plans when generated at build time")

  ;; The 68000 instructions the recompiler takes plans for, by group: single-word
  ;; register and control-flow instructions whose coverings (including SR/CCR)
  ;; are fast to search and proved by SAT (isel_m68kx86). Instructions with
  ;; effective-address calls (mcall ea) or wide shift flag trees stay in the
  ;; interpreter until symexec/front covers them cleanly; EXG D,D and EXG D,A
  ;; stay in the interpreter until gen.lisp copies hot GPR alias inputs before
  ;; writing a second target that aliases the first's source.
  (defparameter *m68k-x86-groups*
    '((:core isa.m68k::nop isa.m68k::moveq.i.d isa.m68k::extw.d isa.m68k::extl.d
       isa.m68k::swap.d isa.m68k::exg.a.a isa.m68k::bras.rel))
    "(group name ...) ...: the m68000 instructions the recompiler takes plans for")

  (defun m68k-x86-names ()
    "the instructions of every group of *M68K-X86-GROUPS*, in order"
    (loop for g in *m68k-x86-groups* append (cdr g)))

  (defun m68k-x86-search (&optional names (strategy :cover) &key drop-flags)
    "m68000 -> x86-64 variants via the generic DEFINSN front (GUEST-SEARCH)"
    (guest-search 'isa.m68k::m68000 (isel-host :x86)
                  :names names :strategy strategy :drop-flags drop-flags))

  (defun m68k-x86-tilings ()
    "the recompiler's plans: M68K-X86-SEARCH of its groups, from the build's
     search cache when it has them (PAIR-SEARCH)"
    (or *m68k-x86-tilings*
        (pair-search "m68000 -> x86-64" (lambda () (m68k-x86-search (m68k-x86-names))))))

  (defun verify-m68k-x86 (name variant samples)
    (verify-guest-variant 'isa.m68k::m68000 (isel-host :x86) name variant samples))

  (defun prove-m68k-variant (name variant)
    (prove-guest-variant 'isa.m68k::m68000 (isel-host :x86) name variant))

  (defun prove-m68k-x86 (&optional (tilings (m68k-x86-tilings)))
    (prove-guest-tilings 'isa.m68k::m68000 (isel-host :x86) tilings))

  (defun print-m68k-x86 (&optional (samples 0) names)
    (print-guest-tilings 'isa.m68k::m68000 (isel-host :x86)
                         (if names (m68k-x86-search names) (m68k-x86-tilings))
                         :samples samples))

  (defun print-m68k-x86-proofs (&optional names)
    (print-guest-proofs "m68000 -> x86-64" 'isa.m68k::m68000 (isel-host :x86)
                        (if names (m68k-x86-search names) (m68k-x86-tilings))))

  (defun dump-m68k-x86-tilings ()
    (dump-guest-tilings 'isel::*m68k-x86-tilings* (m68k-x86-search (m68k-x86-names))
                        "m68kx86pl.lisp - the m68000 -> x86-64 plans of this build. GENERATED.")))
