;;;; snb.lisp - the Intel GPU model snb: Sandy Bridge GT2 (gen 6): Intel HD Graphics 3000.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, intel_device_info_snb_gt2: .ver 6):
;;;; gen60.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (elk (src/intel/compiler/elk) writes gens 4 to 8: its encoding Gen6 (gen/eu.lisp; elk_inst.h's ranges for this generation)).
;;;; :device-id is one of snb_gt2's PCI ids, 8086:0126, which crocus_pci_ids.h names snb_gt2, "Intel(R) HD Graphics 3000"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel snb :family i915 :isa i915 :role :gpu
  :doc "Sandy Bridge GT2 (gen 6): Intel HD Graphics 3000"
  :gen 60 :eu-encoding "Gen6" :device-id #x0126 :platform "SNB GT2")
