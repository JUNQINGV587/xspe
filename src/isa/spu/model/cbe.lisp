;;;; cbe.lisp - the SPU model of the Cell Broadband Engine's SPEs (the PS3's).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SPU ISA 1.2 without its five optional instructions (dfceq, dfcmeq, dfcgt,
;;;; dfcmgt, dftsv; [SPUISA] pp. 226-230, "Optional v 1.2"): on a PS3 each of
;;;; them is a word that is no instruction, the SPU stopping on it with LV2's
;;;; exception event, cause 0x4, as on any other such word (Amberlith's probe on
;;;; a console, HEN 4.92, 2026-12-06; src/sys/ps3/lv2/sputhr.lisp).

(in-package :isa.spu)

(defmodel cbe :family spu :isa spu
  :doc "Cell Broadband Engine SPU: SPU ISA 1.2, none of its optional instructions"
  :features ())
