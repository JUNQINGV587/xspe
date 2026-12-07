;;;; hsw.lisp - the Intel GPU model hsw: Haswell GT2 (gen 7.5): Intel HD Graphics 4600.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, HSW_FEATURES: GFX7_FEATURES, .verx10 75):
;;;; gen75.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen75 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of hsw_gt2's PCI ids, 8086:0412, which crocus_pci_ids.h names hsw_gt2, "Intel(R) HD Graphics 4600"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel hsw :family i915 :isa i915 :role :gpu
  :doc "Haswell GT2 (gen 7.5): Intel HD Graphics 4600"
  :gen 75 :eu-encoding "Gen75" :device-id #x0412 :platform "HSW GT2")
