;;;; ptl.lisp - the Intel GPU model ptl: Panther Lake (Xe3): Intel Arc B390.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, XE3_FEATURES: .ver 30, .verx10 300):
;;;; xe3.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (gen_compact.cpp: 20 <= ver < 35 is Xe2).
;;;; :device-id is one of ptl's PCI ids, 8086:B080, which iris_pci_ids.h names ptl, "Intel(R) Arc(tm) B390"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.
;;;; :pat-wc is the PAT index of a buffer the CPU writes combined, the GPU reads (intel_device_info.c,
;;;; XE2_PAT_ENTRIES: .writecombining = PAT_ENTRY(0, WC)): the xe driver's VM_BIND takes it.

(in-package :isa.i915)

(defmodel ptl :family i915 :isa i915 :role :gpu
  :doc "Panther Lake (Xe3): Intel Arc B390"
  :gen 300 :eu-encoding "Xe2" :device-id #xB080 :platform "PTL" :pat-wc 0)
