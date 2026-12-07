;;;; g4x.lisp - the Intel GPU model g4x: Eaglelake, the G45/G43 (gen 4.5).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, intel_device_info_g4x: .ver 4, .verx10 45):
;;;; gen45.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen45 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of g4x's PCI ids, 8086:2E22, which crocus_pci_ids.h names g4x, "Intel(R) G45/G43"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel g4x :family i915 :isa i915 :role :gpu
  :doc "Eaglelake, the G45/G43 (gen 4.5)"
  :gen 45 :eu-encoding "Gen45" :device-id #x2E22 :platform "ELK")
