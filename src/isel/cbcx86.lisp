;;;; cbcx86.lisp - the C bitcode -> x86-64: a client of the generic front (front.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair the maintainer chose on #214 for the bitcode tools/xcc lowers C
;;;; to (src/isa/cbc): cbc as a guest of the recompiler. Its instructions are
;;;; small, one operator of C each, so every one of them is searched; what
;;;; has no covering runs in the interpreter, called from its block. The
;;;; floating ones carry the bitcode's NaN rule (src/isa/cbc/float.lisp),
;;;; which the plans must give: x86's own, so a plan needs no fix-up for it.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(cbc-x86-search cbc-x86-tilings prove-cbc-x86 print-cbc-x86 print-cbc-x86-proofs))

  (defvar *cbc-x86-tilings* nil
    "precomputed cbc -> x86-64 plans when generated at build time")

  (defun cbc-x86-search (&optional names (strategy :cover))
    "cbc -> x86-64 variants via the generic DEFINSN front (GUEST-SEARCH): every instruction but hcall, or
     NAMES. hcall has no plan: the JIT runs it in the interpreter (no host function there), and an
     ahead-of-time object writes the host call itself; a search would sample the host's answer"
    (if names
        (guest-search 'isa.cbc::cbc (isel-host :x86) :names names :strategy strategy)
        (append (guest-search 'isa.cbc::cbc (isel-host :x86)
                              :names (remove "HCALL" (mapcar #'insn-name (isa-insn-list 'isa.cbc::cbc))
                                             :key #'symbol-name :test #'string=)
                              :strategy strategy)
                (list (list 'isa.cbc::hcall)))))

  (defun cbc-x86-proved (tilings)
    "TILINGS with every variant the prover did not prove taken out; an instruction left with none (its name
     kept, as the search gives it) runs in the interpreter. The samples alone passed utof32 (from 64 bits) onto VCVTUSI2SS's 32-bit form, which
     converts the low half: rec_cbc_x86 showed it, and the prover has no spelling for that conversion"
    (loop for (name . variants) in tilings
          for kept = (remove-if-not (lambda (v)
                                      (eq (car (prove-guest-variant 'isa.cbc::cbc (isel-host :x86) name v)) :proved))
                                    variants)
          collect (cons name kept)))

  (defun cbc-x86-tilings ()
    "the recompiler's plans: CBC-X86-SEARCH of every instruction, the proved ones (CBC-X86-PROVED), from
     the build's search cache when it has them (PAIR-SEARCH)"
    (or *cbc-x86-tilings* (pair-search "cbc -> x86-64" (lambda () (cbc-x86-proved (cbc-x86-search))))))

  (defun prove-cbc-x86 (&optional (tilings (cbc-x86-tilings)))
    (prove-guest-tilings 'isa.cbc::cbc (isel-host :x86) tilings))

  (defun print-cbc-x86 (&optional (samples 0) names)
    (print-guest-tilings 'isa.cbc::cbc (isel-host :x86)
                         (if names (cbc-x86-search names) (cbc-x86-tilings))
                         :samples samples))

  (defun print-cbc-x86-proofs (&optional names)
    (print-guest-proofs "cbc -> x86-64" 'isa.cbc::cbc (isel-host :x86)
                        (if names (cbc-x86-search names) (cbc-x86-tilings)))))
