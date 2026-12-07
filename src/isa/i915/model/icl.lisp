;;;; icl.lisp - the Intel GPU model icl: Ice Lake GT2 (gen 11): Intel Iris Plus Graphics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, GFX11_FEATURES: .ver 11):
;;;; gen110.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (gen_compact.cpp: ver < 12 is Pre_Xe).
;;;; :device-id is one of icl_gt2's PCI ids, 8086:8A52, which iris_pci_ids.h names icl_gt2, "Intel(R) Iris(R) Plus Graphics"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.

(in-package :isa.i915)

(defmodel icl :family i915 :isa i915 :role :gpu
  :doc "Ice Lake GT2 (gen 11): Intel Iris Plus Graphics"
  :gen 110 :eu-encoding "Pre_Xe" :device-id #x8A52 :platform "ICL GT2")
