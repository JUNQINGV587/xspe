;;;; i965.lisp - the Intel GPU model i965: Broadwater, the 965G (gen 4).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, intel_device_info_i965: .ver 4):
;;;; gen40.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen4 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of i965's PCI ids, 8086:29A2, which crocus_pci_ids.h names i965, "Intel(R) 965G"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel i965 :family i915 :isa i915 :role :gpu
  :doc "Broadwater, the 965G (gen 4)"
  :gen 40 :eu-encoding "Gen4" :device-id #x29A2 :platform "BW")
