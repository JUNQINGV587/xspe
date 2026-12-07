;;;; nvl.lisp - the Intel GPU model nvl: Nova Lake P (Xe3P): Intel Graphics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c, XE3P_FEATURES: .ver 35, .verx10 350):
;;;; xe3p.xml. :eu-encoding is the EU instruction encoding Mesa writes for it (gen_compact.cpp: ver >= 35 is Xe3P (Xe3P_64bit is a second form of it, not a device's)).
;;;; :device-id is one of nvl_p's PCI ids, 8086:D750, which iris_pci_ids.h names nvl_p, "Intel(R) Graphics"
;;;; ([MESAPCI]). Mesa marks its ids FORCE_PROBE: the driver takes them only when asked. Only the generation, the encoding and the id are given: the topology (slices,
;;;; EUs, threads) of intel_device_info.c is not described for this model yet.
;;;; :pat-wc is the PAT index of a buffer the CPU writes combined, the GPU reads (intel_device_info.c,
;;;; XE3P_PAT_ENTRIES: .writecombining = PAT_ENTRY(18, WC)): the xe driver's VM_BIND takes it.

(in-package :isa.i915)

(defmodel nvl :family i915 :isa i915 :role :gpu
  :doc "Nova Lake P (Xe3P): Intel Graphics"
  :gen 350 :eu-encoding "Xe3P" :device-id #xD750 :platform "NVL-P" :pat-wc 18)
