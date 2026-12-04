;;;; cost.lisp - the 6502 family's cycles per instruction as facts, and the host's prices from them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A 6502's cost is its cycles: one bus access each, at the one clock
;;;; (docs/cost.md: a host whose own manual gives the cycles needs no
;;;; generic model). The counts are the data sheets': [MCS6500] appendix A
;;;; (and B, the cycle table) for the NMOS core, [64DOC] "Instruction timing"
;;;; for its undocumented opcodes, [W65C02S] table 5-7 for the 65C02, by
;;;; addressing mode and access (*M6502-MODE-CYCLES*) and, where an operation
;;;; takes its own count, by mnemonic and mode (*M6502-OP-CYCLES*). The
;;;; extras are named, not added: :cross (one more on a page crossing),
;;;; :taken (a branch taken: one more, :cross one more again), :decimal (the
;;;; 65C02's decimal ADC and SBC).
;;;;
;;;; The interpreter makes every cycle (cycle.lisp); the test m6502_cycles
;;;; checks these facts against it, every opcode of every model. A
;;;; recompiler counts the cycles of a block from them, as the interpreter's
;;;; CYC would.

(in-package :isa.m6502)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; (mode access nmos cmos extras): base cycles; nil: as nmos
  (defparameter *m6502-mode-cycles*
    '((:imp   :imp   2 nil ())
      (:acc   :rmw   2 nil ())
      (:acc   :rmws  2 nil ())
      (:imm   :read  2 nil ())
      (:zp    :read  3 nil ())
      (:zp    :write 3 nil ())
      (:zp    :rmw   5 nil ())
      (:zp    :rmws  5 nil ())
      (:zpx   :read  4 nil ())
      (:zpx   :write 4 nil ())
      (:zpx   :rmw   6 nil ())
      (:zpx   :rmws  6 nil ())
      (:zpy   :read  4 nil ())
      (:zpy   :write 4 nil ())
      (:abs   :read  4 nil ())
      (:abs   :write 4 nil ())
      (:abs   :rmw   6 nil ())
      (:abs   :rmws  6 nil ())
      (:absx  :read  4 nil (:cross))
      (:absx  :write 5 nil ())
      (:absx  :rmw   7 nil ())
      (:absx  :rmws  7 6 (:cmos-cross))
      (:absy  :read  4 nil (:cross))
      (:absy  :write 5 nil ())
      (:absy  :rmw   7 nil ())
      (:indx  :read  6 nil ())
      (:indx  :write 6 nil ())
      (:indx  :rmw   8 nil ())
      (:indy  :read  5 nil (:cross))
      (:indy  :write 6 nil ())
      (:indy  :rmw   8 nil ())
      (:zpi   :read  5 nil ())
      (:zpi   :write 5 nil ())))

  ;; (mnemonic mode nmos cmos extras) for the operations with counts of their own
  (defparameter *m6502-op-cycles*
    '((pha :imp 3 nil ()) (php :imp 3 nil ()) (phx :imp 3 nil ()) (phy :imp 3 nil ())
      (pla :imp 4 nil ()) (plp :imp 4 nil ()) (plx :imp 4 nil ()) (ply :imp 4 nil ())
      (jmp :abs 3 nil ()) (jmp :ind 5 6 ()) (jmp :absxi 6 6 ())
      (jsr :abs 6 nil ()) (rts :imp 6 nil ()) (rti :imp 6 nil ()) (brk :imp 7 nil ())
      (bpl :rel 2 nil (:taken)) (bmi :rel 2 nil (:taken)) (bvc :rel 2 nil (:taken))
      (bvs :rel 2 nil (:taken)) (bcc :rel 2 nil (:taken)) (bcs :rel 2 nil (:taken))
      (bne :rel 2 nil (:taken)) (beq :rel 2 nil (:taken)) (bra :rel 3 3 (:cross))
      (sha :absy 5 nil ()) (sha :indy 6 nil ()) (shx :absy 5 nil ()) (shy :absx 5 nil ())
      (tas :absy 5 nil ())
      (wai :imp 3 3 ()) (stp :imp 3 3 ())))

  (defun m6502-op-entry (model name)
    "the DEFOP entry of instruction NAME in MODEL (a keyword)"
    (find-if (lambda (o) (and (eq (m6502-op-name o) name) (member model (m6502-op-models o)))) *m6502-ops*))

  (defun m6502-insn-cycles (model op)
    "-> the base cycles of OP (an entry, or an instruction name) on MODEL and
     the extras it may take; nil for an instruction with no count (a JAM,
     which never ends)"
    (let* ((o (if (symbolp op) (m6502-op-entry model op) op))
           (mn (m6502-op-mnemonic o)) (mode (m6502-op-mode o)) (access (m6502-op-access o))
           (cmos (m6502-model-has model :cmos))
           (row (or (find-if (lambda (r) (and (string= (symbol-name (first r)) (symbol-name mn))
                                              (eq (second r) mode)))
                             *m6502-op-cycles*)
                    (find-if (lambda (r) (and (eq (first r) mode) (eq (second r) access)))
                             *m6502-mode-cycles*)))
           (extras (and row (fifth row))))
      (cond
        ((string= (symbol-name mn) "JAM") nil)
        ;; the 65C02's NOPs of its unused opcodes ([SST65X02]; cmos.lisp)
        ((and cmos (string= (symbol-name mn) "NOP") (eq access :none))
         (values (case mode (:imp 1) (t (if (and (= (logand (m6502-op-opcode o) #x0F) #x0F)
                                                  (evenp (ash (m6502-op-opcode o) -4)))
                                             3 4)))
                 nil))
        ((and cmos (member (symbol-name mn) '("BBR0" "BBR1" "BBR2" "BBR3" "BBR4" "BBR5" "BBR6" "BBR7"
                                              "BBS0" "BBS1" "BBS2" "BBS3" "BBS4" "BBS5" "BBS6" "BBS7")
                           :test #'string=))
         (values 5 '(:taken)))
        ((null row) (error "m6502: no cycle count of ~A ~S ~S" mn mode access))
        (t (values (if (and cmos (fourth row)) (fourth row) (third row))
                   (append (remove :cmos-cross extras)
                           (and cmos (member :cmos-cross extras) '(:cross))
                           (and cmos (member (symbol-name mn) '("ADC" "SBC") :test #'string=)
                                (m6502-model-has model :decimal) '(:decimal))))))))

  (defun m6502-insn-cost-units (model name)
    "the price of instruction NAME on MODEL: its base cycles (nil without a count)"
    (and (m6502-op-entry model name) (values (m6502-insn-cycles model name))))

  (defun m6502-insn-cost (model name)
    "-> the cycles of NAME on MODEL and its extras"
    (m6502-insn-cycles model name)))
