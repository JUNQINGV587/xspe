;;;; bdw.lisp - the Intel GPU model bdw: Broadwell GT2 (gen 8): Intel HD Graphics 5500.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, GFX8_FEATURES: .ver 8):
;;;; gen80.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen8 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of bdw_gt2's PCI ids, 8086:1616, which iris_pci_ids.h names bdw_gt2, "Intel(R) HD Graphics 5500"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel bdw :family i915 :isa i915 :role :gpu
  :doc "Broadwell GT2 (gen 8): Intel HD Graphics 5500"
  :gen 80 :eu-encoding "Gen8" :device-id #x1616 :platform "BDW GT2")
