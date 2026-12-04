;;;; cost.lisp - the SuperH models' cycles per instruction as facts, and the host's prices from them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A SuperH model's cost is its cycles (docs/cost.md: a host whose
;;;; timing is known needs no generic model). The counts are those of the
;;;; timing model of [MAME] (commit 9827254c): every instruction takes one
;;;; cycle (sh2.cpp and sh4.cpp execute_run: icount-- per instruction) and
;;;; the instructions below take the more their functions subtract
;;;; (sh.cpp, sh2.cpp, sh4.cpp: icount -= n); sh.cpp's comment tables give
;;;; the same counts ("3/1" for BT: 3 taken, 1 not). The extra of a
;;;; conditional branch taken is named, not added (:taken n).
;;;;
;;;; Gap: the SH-4 is superscalar (two instructions an issue, a latency
;;;; per group: [SH4SM] 8 *(unverified)*); MAME times it as one instruction
;;;; a cycle with these extras, and so do these facts. A model of its
;;;; issue groups and latencies is the next step.

(in-package :isa.sh)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; (name cycles extras levels): levels nil = every model
  (defparameter *sh-cycles*
    '((and.b.i.r0gbr 3 () nil) (or.b.i.r0gbr 3 () nil) (xor.b.i.r0gbr 3 () nil) (tst.b.i.r0gbr 3 () nil)
      (bt.d 1 (:taken 2) nil) (bf.d 1 (:taken 2) nil) (bt.s.d 1 (:taken 1) nil) (bf.s.d 1 (:taken 1) nil)
      (bra.d 2 () nil) (braf.n 2 () nil) (bsr.d 2 () nil) (bsrf.n 2 () nil)
      (jmp.atn 2 () nil) (jsr.atn 2 () nil) (rts 2 () nil)
      (dmuls.l.m.n 2 () nil) (dmulu.l.m.n 2 () nil) (mul.l.m.n 2 () nil)
      (mac.l.pim.pin 3 () nil) (mac.w.pim.pin 3 () nil)
      (ldc.l.pin.gbr 3 () nil) (ldc.l.pin.vbr 3 () nil)
      (stc.l.sr.pdn 2 () nil) (stc.l.gbr.pdn 2 () nil) (stc.l.vbr.pdn 2 () nil)
      (tas.b.atn 4 () nil) (sleep 3 () nil)
      (ldc.l.pin.sr 3 () nil)
      (rte 4 () (1 2)) (rte 2 () (3 4))
      (trapa.i 8 () nil)
      (stc.l.bank.pdn 2 () (3 4))))

  (defun sh-insn-cycles (m name)
    "-> the cycles of instruction NAME on model M (a keyword) and its extras
     ((:taken n): n more when a conditional branch is taken); nil when M
     has no such instruction"
    (when (sh-encoding-entry name m)
      (let* ((level (model-prop (sh-model-isa m) :level))
             (row (find-if (lambda (r) (and (eq (first r) name)
                                            (or (null (fourth r)) (member level (fourth r)))))
                           *sh-cycles*)))
        (if row (values (second row) (third row)) (values 1 nil)))))

  (defun sh-insn-cost-units (m name)
    "the price of instruction NAME on model M: its cycles (nil when M has no NAME)"
    (values (sh-insn-cycles m name))))
