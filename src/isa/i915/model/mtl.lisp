;;;; mtl.lisp - the Intel GPU model mtl: Meteor Lake U (gen 12.5, Xe-LPG): Intel Graphics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, MTL_CONFIG: XEHP_FEATURES, .verx10 125):
;;;; gen125.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (gen_compact.cpp: 12 <= ver < 20 is Xe).
;;;; :device-id is one of mtl_u's PCI ids, 8086:7D40, which iris_pci_ids.h names mtl_u, "Intel(R) Graphics"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.
;;;; :pat-wc is the PAT index of a buffer the CPU writes combined, the GPU reads (intel_device_info.c,
;;;; MTL_CONFIG's .pat: .writecombining = PAT_ENTRY(1, WC)): the xe driver's VM_BIND takes it.

(in-package :isa.i915)

(defmodel mtl :family i915 :isa i915 :role :gpu
  :doc "Meteor Lake U (gen 12.5, Xe-LPG): Intel Graphics"
  :gen 125 :eu-encoding "Xe" :device-id #x7D40 :platform "MTL" :pat-wc 1)
