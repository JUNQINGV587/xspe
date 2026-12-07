;;;; ilk.lisp - the Intel GPU model ilk: Ironlake (gen 5): Intel HD Graphics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, intel_device_info_ilk: .ver 5):
;;;; gen50.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen5 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of ilk's PCI ids, 8086:0042, which crocus_pci_ids.h names ilk, "Intel(R) HD Graphics"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel ilk :family i915 :isa i915 :role :gpu
  :doc "Ironlake (gen 5): Intel HD Graphics"
  :gen 50 :eu-encoding "Gen5" :device-id #x0042 :platform "ILK")
