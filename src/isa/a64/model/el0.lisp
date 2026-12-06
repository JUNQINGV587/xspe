;;;; el0.lisp - the A64 model of a program at EL0 under an HLE system (Horizon's): no exception levels above it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The default model (XSPE_A64_MODEL, src/isa/a64/files.cmake): A64 at EL0
;;;; as ScarletNX's nx.sail fixes it ([SCARLETNX]), with no state of EL1 to
;;;; EL3. An exception the program raises is left for the machine in
;;;; A64-EXC: SVC raises :syscall with the pc on the SVC (Horizon's HLE reads
;;;; the immediate there), BRK :breakpoint, an undefined encoding :illegal.
;;;; Memory is the core's wide space (state.lisp, DEFMEM), with no
;;;; translation; the system registers are those of EL0 (sys.lisp). None of
;;;; the a57 model's features (model/a57.lisp), so el.lisp, mmu.lisp and
;;;; bus.lisp define nothing here, and the generated code is the code of
;;;; the ISA before the models. Its features: the ordered accesses after
;;;; ARMv8.0 that the Switch 2's CPU has (ldst.lisp): :lor (LDLAR, STLLR,
;;;; ARMv8.1), :rcpc (LDAPR, ARMv8.3), :rcpc2 (LDAPUR, STLUR, ARMv8.4); and
;;;; its atomics (lse.lisp): :lse (CAS, CASP, LDADD .. LDUMIN, SWP, ARMv8.1).

(in-package :isa.a64)

(defmodel el0 :family a64 :isa a64
  :doc "A64 at EL0 under an HLE system: no EL1-EL3, no translation, SVC left to the machine"
  :features (:lor :rcpc :rcpc2 :lse))
