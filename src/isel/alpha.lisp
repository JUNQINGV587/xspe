;;;; alpha.lisp - the Alpha as an isel host: tiles from any model's DEFALPHA semantics, for any guest.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host layer of src/isa/alpha (docs/isa.md, "As a host"), written
;;;; once for every Alpha model: a model's tiles are made from its own
;;;; semantics by the builder every DEFINSN host shares (host.lisp:
;;;; INSN-TILES, INSN-LEAF-P, WIDTH-NORMAL), with what is the Alpha's own:
;;;;
;;;;  - The registers R0-R31 are the GPRs (:reg n), 64 bits; R31 reads as
;;;;    zero and a write to it is dropped (core's :zero), which the
;;;;    assumptions on register fields (guest.lisp) take care of. No
;;;;    condition codes: a compare writes a register.
;;;;  - The cycle counter. Every instruction adds its cycles to PCC's low
;;;;    bits (src/isa/alpha/lat.lisp). That write is not the instruction's
;;;;    result: it falls away from a tile, and the tile says it clobbers
;;;;    PCC (:clobbers (:pcc)); a translator adds a block's guest cycles
;;;;    itself.
;;;;  - The lock flag. A store clears it when it hits the locked range
;;;;    (src/isa/alpha/int.lisp, decision I). That write falls away from
;;;;    the store's tile, which says it clobbers the lock (:clobbers
;;;;    (:lock)).
;;;;  - Traps. An integer /V instruction on a model with :precise-traps
;;;;    (ev6 and later) raises: a tile with its trap condition. Before the
;;;;    EV6 the trap is held in the shadow (state.lisp): the instruction
;;;;    writes the summary and the shadow flag, other state, and is no
;;;;    tile.
;;;;  - Floating point. The F registers are a file of their own (:rf f n),
;;;;    not GPRs, and an IEEE or VAX operation writes FPCR and the trap
;;;;    state besides Fc: no FP instruction is a tile yet (gap: F as a
;;;;    second register class of the matcher).
;;;;
;;;; Prices: src/isa/alpha/cost.lisp (each model's repeat rate and
;;;; latency, decision J).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(alpha-insn-result alpha-host alpha-tiles))

  (defun alpha-rf-write-p (w name)
    "is W (a symexec write) a write of the Alpha register NAME: (:place (:rf NAME))?"
    (and (consp (car w)) (eq (caar w) :place) (consp (second (car w)))
         (eq (car (second (car w))) :rf)
         (string= (symbol-name (second (second (car w)))) name)
         (null (cddr (second (car w))))))

  (defun alpha-insn-result (insn)
    "-> the key of INSN's one write besides the cycle counter's and the
     lock's ((:reg f) or (:effect mem-write)), its value, the trap
     conditions, and the clobbers (:pcc, :lock); nil when it writes anything
     else or reads other state"
    (multiple-value-bind (w traps) (guest-writes insn (guest-assumptions insn) :traps t)
      (let* ((lock (some (lambda (x) (alpha-rf-write-p x "LOCK")) w))
             (w (remove-if (lambda (x) (or (alpha-rf-write-p x "PCC") (alpha-rf-write-p x "LOCK"))) w))
             (key (car (first w))) (e (cdr (first w))))
        (when (and (= (length w) 1) (not (eq e :unknown)) (consp key) (not (member :unknown traps))
                   (not (reads-other-state-p e)) (notany #'reads-other-state-p traps)
                   (or (and (eq (car key) :reg) (symbolp (second key)))
                       (and (eq (car key) :effect) (eq (second key) 'mem-write) (consp e))))
          (values key e traps (if lock '(:pcc :lock) '(:pcc)))))))

  (defvar *alpha-tiles* (make-hash-table :test 'eq) "a model's ISA -> its tiles")

  (defun alpha-tiles (isa)
    "the tiles of Alpha model ISA, each with its clobbers"
    (or (gethash isa *alpha-tiles*)
        (setf (gethash isa *alpha-tiles*)
              (loop for i in (isa-insn-list isa)
                    for tl = (insn-tile i #'alpha-insn-result)
                    when tl
                      collect (append tl (list :clobbers (nth-value 3 (alpha-insn-result i))))))))

  (defun alpha-tile-cost (isa)
    "a tile's price: its instruction's price on the model (src/isa/alpha/cost.lisp),
     2 more for one that can trap"
    (let ((m (intern (symbol-name isa) :keyword)))
      (lambda (op kind)
        (declare (ignore kind))
        (let ((tl (find op (alpha-tiles isa) :key (lambda (x) (getf x :op)))))
          (+ (or (isa.alpha::alpha-insn-cost-units m op) 1)
             (if (and tl (getf tl :traps)) 2 0))))))

  (defun alpha-host (isa)
    "the host table (tile.lisp) of Alpha model ISA: a DEFINSN host's, with
     its tiles (the cycle counter's and lock's writes apart) and prices"
    (insn-host isa :tiles (lambda () (alpha-tiles isa)) :cost (alpha-tile-cost isa))))
