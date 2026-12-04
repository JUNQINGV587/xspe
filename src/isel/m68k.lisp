;;;; m68k.lisp - the 680x0 as an isel host: tiles from any model's DEFM68K semantics, for any guest.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host layer of src/isa/m68k (docs/isa.md, "As a host"), written once
;;;; for every 680x0 model: a model's tiles are made from that model's own
;;;; semantics by the builder every DEFINSN host shares (host.lisp:
;;;; INSN-TILES, INSN-LEAF-P, WIDTH-NORMAL), with what is the 680x0's own:
;;;;
;;;;  - The condition codes. Almost every 680x0 instruction that writes a
;;;;    data register also writes the CCR (X N Z V C). A tile is the
;;;;    register's value; the CCR writes fall away from it and the tile
;;;;    says that it clobbers the CCR (:clobbers (:ccr)), so a translator
;;;;    keeps a live guest CCR out of the host's across it. An instruction
;;;;    that reads a condition code (ADDX, ROXL: X) reads other state and
;;;;    is no tile.
;;;;  - The data registers are the GPRs (:reg f), 32 bits. A byte or word
;;;;    operation writes the low part and keeps the rest: its value is
;;;;    (dpb v (byte n 0) (:reg f)), which reads the register too.
;;;;  - The effective address. An instruction with a general operand (the
;;;;    field ea) computes it through its model's function M-EA (ea.lisp),
;;;;    a call symexec cannot see into: such instructions are no tiles yet.
;;;;    Gap: the register-direct forms of ADD, AND, MOVE ... (ea mode 0) are
;;;;    tiles only when the effective address is read symbolically.
;;;;
;;;; Prices: src/isa/m68k/cost.lisp (core's generic CPU model on each
;;;; instruction's semantics).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(m68k-insn-result m68k-host m68k-tiles))

  (defun ccr-write-p (w)
    "is W (a symexec write) a write of a condition code: (:place (:flag sr f))?"
    (and (consp (car w)) (eq (caar w) :place) (consp (second (car w)))
         (eq (car (second (car w))) :flag)
         (string= (symbol-name (second (second (car w)))) "SR")))

  (defun m68k-insn-result (insn)
    "-> the key of INSN's one write besides the CCR ((:reg f) or (:effect
     mem-write)), its value, the trap conditions, and whether it writes the
     CCR; nil when it writes anything else or reads other state (the CCR)"
    (multiple-value-bind (w traps) (guest-writes insn (guest-assumptions insn) :traps t)
      (let* ((ccr (some #'ccr-write-p w))
             (w (remove-if #'ccr-write-p w))
             (key (car (first w))) (e (cdr (first w))))
        (when (and (= (length w) 1) (not (eq e :unknown)) (consp key) (not (member :unknown traps))
                   (not (reads-other-state-p e)) (notany #'reads-other-state-p traps)
                   (or (and (eq (car key) :reg) (symbolp (second key)))
                       (and (eq (car key) :effect) (eq (second key) 'mem-write) (consp e))))
          (values key e traps ccr)))))

  (defvar *m68k-tiles* (make-hash-table :test 'eq) "a model's ISA -> its tiles")

  (defun m68k-tiles (isa)
    "the tiles of 680x0 model ISA, each with :clobbers (:ccr) when its
     instruction writes the CCR"
    (or (gethash isa *m68k-tiles*)
        (setf (gethash isa *m68k-tiles*)
              (loop for i in (isa-insn-list isa)
                    for tl = (insn-tile i #'m68k-insn-result)
                    when tl
                      collect (if (nth-value 3 (m68k-insn-result i))
                                  (append tl (list :clobbers '(:ccr)))
                                  tl)))))

  (defun m68k-tile-cost (isa)
    "a tile's price: its instruction's semantics under core's generic CPU
     model (src/isa/m68k/cost.lisp), 2 more for one that can trap"
    (let ((m (intern (symbol-name isa) :keyword)))
      (lambda (op kind)
        (declare (ignore kind))
        (let ((tl (find op (m68k-tiles isa) :key (lambda (x) (getf x :op)))))
          (+ (or (isa.m68k:m68k-insn-cost-units m op) 1)
             (if (and tl (getf tl :traps)) 2 0))))))

  (defun m68k-host (isa)
    "the host table (tile.lisp) of 680x0 model ISA: a DEFINSN host's, with
     its tiles (CCR writes apart) and prices"
    (insn-host isa :tiles (lambda () (m68k-tiles isa)) :cost (m68k-tile-cost isa))))
