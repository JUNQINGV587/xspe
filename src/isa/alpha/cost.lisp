;;;; cost.lisp - what each Alpha instruction costs on each model: the price the matcher sums, from the chips' latency tables.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Decision J (the maintainer chose it): the Alpha's own cost model, from
;;;; the 21064, 21164 and 21264 tables of lat.lisp [EV4HRM] [EV5HRM]
;;;; [EV6HRM] *(unverified)*, not core's GENERIC-CPU on the semantics.
;;;;
;;;; The price is core's unit (COST-UNITS, src/core/cost.lisp): 1000 per
;;;; cycle of repeat rate, plus the latency as the tie-break. Gaps: the
;;;; issue rules (the 21164's four pipes, the 21264's clusters and the
;;;; cycle between them), the branch mispredict penalty, the 21064A's
;;;; faster divider.

(in-package :isa.alpha)

(defun alpha-insn-cost-units (m name)
  "the price of instruction NAME on model M (a keyword); nil when M has no NAME"
  (multiple-value-bind (lat rtp) (alpha-insn-timing m name)
    (and lat (+ (* 1000 rtp) lat))))
