;;;; ivb.lisp - the Intel GPU model ivb: Ivy Bridge GT2 (gen 7): Intel HD Graphics 4000.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, GFX7_FEATURES: .ver 7):
;;;; gen70.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen7 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of ivb_gt2's PCI ids, 8086:0162, which crocus_pci_ids.h names ivb_gt2, "Intel(R) HD Graphics 4000"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel ivb :family i915 :isa i915 :role :gpu
  :doc "Ivy Bridge GT2 (gen 7): Intel HD Graphics 4000"
  :gen 70 :eu-encoding "Gen7" :device-id #x0162 :platform "IVB GT2")
