;;;; ppcx86p.lisp - PowerPC -> x86-64: every covering proved equal to the PPU semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each covering of PPU-X86-TILINGS (ppcx86.lisp), PROVE-SAME (prove.lisp)
;;;; compares, for every value of the registers, fields and memory:
;;;;
;;;;  - the guest side: what the PPU instruction writes, as symexec finds it
;;;;    (rc = oe = 0, register fields nonzero and distinct), (wrap 64 ...) for
;;;;    a register; guest memory through MEM-READ / MEM-WRITE (big-endian
;;;;    bytes at addresses modulo 2^32);
;;;;  - the host side: the plan's x86 forms composed, each operand as the
;;;;    machine holds it: a register (wrap 64 x), an immediate of w bits its
;;;;    low w bits, sign-extended for a :sext operand; memory through X86-MEM /
;;;;    X86-STORE (little-endian bytes at the same addresses).
;;;;
;;;; WIP: written against ppcx86.lisp before the native merge (X86-TILES,
;;;; one result per covering); it must follow the x86 host layer (x86.lisp),
;;;; variants and state slots before tests/isel/prove.lisp calls it again.
;;;;
;;;; So the memory model of ppcx86.lisp (GUEST-MEMORY-MODEL) and the
;;;; normalisations of SIMP are checked too, not assumed.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(prove-ppu-x86 print-ppu-x86-proofs))

  (defun x86-operand-value (kind x)
    "operand X as an x86 form sees it, for an operand of KIND"
    (cond ((eq kind :i64) `(wrap 64 ,x))
          ((and (consp kind) (eq (car kind) :imm))
           (if (eq (third kind) :sext)
               `(sext ,(second kind) (wrap ,(second kind) ,x))
               `(wrap ,(second kind) ,x)))
          (t x)))

  (defun prove-ppu-covering (name plan dest)
    "-> the status of PROVE-SAME for PPU instruction NAME and its x86 PLAN"
    (let* ((insn (find-insn 'isa.ppc::ppu name))
           (e (nth-value 1 (ppu-result insn)))
           (fields (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn)))
           (host (catch 'unprovable (plan-expr plan (x86-tiles) #'x86-operand-value))))
      (cond ((eq (car host) :unsupported) host)
            (dest (prove-same `(wrap 64 ,e) host :fields fields))
            (t (prove-store-same e host :fields fields)))))

  (defun prove-ppu-x86 ()
    "((name status microseconds) ...) for every PPU covering"
    (loop for (name cost plan dest) in (ppu-x86-tilings)
          when plan
            collect (multiple-value-bind (r us) (timed (prove-ppu-covering name plan dest))
                      (list name r us))))

  (defun print-ppu-x86-proofs ()
    (prove-report "ppu -> x86-64" (prove-ppu-x86))))
