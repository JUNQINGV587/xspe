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
;;;;  - Floating point. F0-F31 are the ISA's second register class (DEFREGS
;;;;    :role :fpr; host.lisp): an F register numbered by a field is an
;;;;    operand or result of kind :fpr. An IEEE or VAX operation reads FPCR
;;;;    (DNZ, DYN for /D) and sets its exception bits: the tile reads the
;;;;    host's FPCR, which holds the guest's on an Alpha host (the
;;;;    maintainer chose decision M: the F file a register class of the
;;;;    generic matcher), and its write falls away as a clobber
;;;;    (:clobbers (:fpcr)); a translator keeps a live guest FPCR in the
;;;;    host's. On a model before the EV6 an FP trap is held in the shadow
;;;;    (other state): no tile there.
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

  (defun fpcr-read-p (x)
    "is X a read of FPCR or of one of its fields?"
    (and (consp x) (member (car x) '(:rf :flag)) (symbolp (second x))
         (string= (symbol-name (second x)) "FPCR")))

  (defun alpha-reads-other-p (x isa)
    "does X read state a tile does not carry: other than a GPR, an F register
     numbered by a field, and FPCR (header)?"
    (labels ((drop (y)
               (cond ((fpcr-read-p y) 0)
                     ((or (atom y) (eq (car y) 'quote)) y)
                     (t (mapcar #'drop y)))))
      (reads-other-state-p (drop x) isa)))

  (defvar *alpha-insn-results* (make-hash-table :test 'eq)
    "an instruction -> ALPHA-INSN-RESULT's values, as a list: the pair asks for an instruction's
     several times (its tile, its guest side, its clobbers)")

  (defun alpha-insn-result (insn)
    "-> the key of INSN's one write besides the cycle counter's, the lock's
     and FPCR's ((:reg f), (:rf f f) or (:effect mem-write)), its value, the
     trap conditions, and the clobbers (:pcc, :lock, :fpcr); nil when it
     writes anything else or reads other state"
    (values-list (or (gethash insn *alpha-insn-results*)
                     (setf (gethash insn *alpha-insn-results*) (multiple-value-list (alpha-insn-result-1 insn))))))

  (defun alpha-insn-result-1 (insn)
    "ALPHA-INSN-RESULT, without the memo"
    (multiple-value-bind (w traps) (guest-writes insn (guest-assumptions insn) :traps t)
      (let* ((isa (insn-isa insn))
             (lock (some (lambda (x) (alpha-rf-write-p x "LOCK")) w))
             (fpcr (some (lambda (x) (alpha-rf-write-p x "FPCR")) w))
             (w (remove-if (lambda (x) (or (alpha-rf-write-p x "PCC") (alpha-rf-write-p x "LOCK")
                                           (alpha-rf-write-p x "FPCR")))
                           w))
             (key (and w (result-key (first w) isa))) (e (cdr (first w))))
        (when (and (= (length w) 1) (not (eq e :unknown)) (consp key) (not (member :unknown traps))
                   (not (alpha-reads-other-p e isa)) (notany (lambda (tr) (alpha-reads-other-p tr isa)) traps)
                   (result-key-p key e))
          (values key e traps (append '(:pcc) (and lock '(:lock)) (and fpcr '(:fpcr))))))))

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
