;;;; pxc8i.lisp - the SPU model of the PowerXCell 8i's SPEs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SPU ISA 1.2 with its five optional instructions, the double-precision
;;;; compares and test of special values (:edp: dfceq, dfcmeq, dfcgt, dfcmgt,
;;;; dftsv; [SPUISA] pp. 226-230, "Optional v 1.2"), which the PowerXCell 8i's
;;;; enhanced double precision brought *(unverified: no such chip ran here)*.
;;;; No machine of xspe has it; its tests keep those five's semantics and
;;;; native forms proved.

(in-package :isa.spu)

(defmodel pxc8i :family spu :isa spu
  :doc "PowerXCell 8i SPU: SPU ISA 1.2 with its optional double-precision compares and test"
  :features (:edp))
