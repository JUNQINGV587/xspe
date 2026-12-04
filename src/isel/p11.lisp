;;;; p11.lisp - the PDP-11 as an isel host: tiles from any model's DEFPDP11 semantics, for any guest.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host layer of src/isa/pdp11 (docs/isa.md, "As a host"; pair name
;;;; p11, src/isa/pdp11/files.cmake), written once for every PDP-11 model:
;;;; a model's tiles are made from its own semantics by the builder every
;;;; DEFINSN host shares (host.lisp: INSN-TILES, INSN-LEAF-P,
;;;; WIDTH-NORMAL), with what is the PDP-11's own:
;;;;
;;;;  - The condition codes. An instruction that writes a register also
;;;;    writes N Z V C, fields of the PSW. A tile is the register's value;
;;;;    the PSW writes fall away from it and the tile says it clobbers them
;;;;    (:clobbers (:psw)). An instruction that reads C (ADC, SBC, ROR,
;;;;    ROL) reads other state and is no tile.
;;;;  - R0-R6 are the GPRs, 16 bits; R7 is the PC (state.lisp), so a write
;;;;    of a register field is a branch when the field is 7: the guards
;;;;    (/= dd 7), (/= r 7) leave it out. Gap: a host register allocator
;;;;    must not give R6 or R7 to a tile's operand; no tile says so yet.
;;;;  - The operands. ss and dd are operand specifiers (DEFSPECIFIERS,
;;;;    guest.lisp): where the mode is 0 (the guard (< dd 8)) the body
;;;;    reads and writes the field's register (ea.lisp's WITH-OPERAND), so
;;;;    the register forms are tiles. Another mode goes through the
;;;;    model's M-OPERAND, a call symexec does not see into: no tile.
;;;;  - An instruction that traps in every instance the assumptions allow
;;;;    (WRTLCK, whose register mode is illegal) has no result.
;;;;
;;;; Prices: src/isa/pdp11/cost.lisp (each model's instruction times from
;;;; [PDP11PH] Appendix B, in ns; 1 where a model has no table).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(p11-insn-result p11-host p11-tiles))

  (defun psw-write-p (w)
    "is W (a symexec write) a write of a condition code: (:place (:flag psw f))?"
    (and (consp (car w)) (eq (caar w) :place) (consp (second (car w)))
         (eq (car (second (car w))) :flag)
         (string= (symbol-name (second (second (car w)))) "PSW")))

  (defun p11-insn-result (insn)
    "-> the key of INSN's one write besides the condition codes ((:reg f)
     or (:effect mem-write)), its value, the trap conditions, and whether
     it writes a condition code; nil when it writes anything else or reads
     other state (C)"
    (multiple-value-bind (w traps) (guest-writes insn (guest-assumptions insn) :traps t)
      (let* ((always (let ((*assume* (guest-assumptions insn)))
                       ;; a trap every instance takes (WRTLCK's register
                       ;; mode, under the mode 0 of its specifier): no result
                       (some (lambda (tr) (eq (fold-test tr) :true)) traps)))
             (w (if always nil w))
             (psw (some #'psw-write-p w))
             (w (remove-if #'psw-write-p w))
             (key (car (first w))) (e (cdr (first w))))
        (when (and (= (length w) 1) (not (eq e :unknown)) (consp key) (not (member :unknown traps))
                   (not (reads-other-state-p e)) (notany #'reads-other-state-p traps)
                   (or (and (eq (car key) :reg) (symbolp (second key)))
                       (and (eq (car key) :effect) (eq (second key) 'mem-write) (consp e))))
          (values key e traps psw)))))

  (defvar *p11-tiles* (make-hash-table :test 'eq) "a model's ISA -> its tiles")

  (defun p11-tiles (isa)
    "the tiles of PDP-11 model ISA, each with :clobbers (:psw) when its
     instruction writes the PSW's condition codes"
    (or (gethash isa *p11-tiles*)
        (setf (gethash isa *p11-tiles*)
              (loop for i in (isa-insn-list isa)
                    for tl = (insn-tile i #'p11-insn-result)
                    when tl
                      collect (if (nth-value 3 (p11-insn-result i))
                                  (append tl (list :clobbers '(:psw)))
                                  tl)))))

  (defun p11-tile-cost (isa)
    "a tile's price: its instruction's time on the model with register
     operands (src/isa/pdp11/cost.lisp, ns; 1 without a table), 2 more for
     one that can trap"
    (let ((m (intern (symbol-name isa) :keyword)))
      (lambda (op kind)
        (declare (ignore kind))
        (let ((tl (find op (p11-tiles isa) :key (lambda (x) (getf x :op)))))
          (+ (or (isa.pdp11:pdp11-insn-cost-units m op) 1)
             (if (and tl (getf tl :traps)) 2 0))))))

  (defun p11-host (isa)
    "the host table (tile.lisp) of PDP-11 model ISA: a DEFINSN host's, with
     its tiles (PSW writes apart) and prices"
    (insn-host isa :tiles (lambda () (p11-tiles isa)) :cost (p11-tile-cost isa))))
