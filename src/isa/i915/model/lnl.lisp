;;;; lnl.lisp - the Intel GPU model lnl: Lunar Lake (Xe2): Intel Graphics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, XE2_FEATURES: .ver 20, .verx10 200):
;;;; xe2.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (gen_compact.cpp: 20 <= ver < 35 is Xe2).
;;;; :device-id is one of lnl's PCI ids, 8086:64A0, which iris_pci_ids.h names lnl, "Intel(R) Graphics"
;;;; ([MESAPCI]). Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.
;;;; :pat-wc is the PAT index of a buffer the CPU writes combined, the GPU reads (intel_device_info.c,
;;;; XE2_PAT_ENTRIES: .writecombining = PAT_ENTRY(0, WC)): the xe driver's VM_BIND takes it.

(in-package :isa.i915)

(defmodel lnl :family i915 :isa i915 :role :gpu
  :doc "Lunar Lake (Xe2): Intel Graphics"
  :gen 200 :eu-encoding "Xe2" :device-id #x64A0 :platform "LNL" :pat-wc 0)
