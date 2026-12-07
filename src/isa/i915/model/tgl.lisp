;;;; tgl.lisp - the Intel GPU model tgl: Tiger Lake GT2, the Iris Xe Graphics (gen 12, Xe-LP).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :gen is the genxml generation, Mesa's verx10 ([MESAINTEL] intel_device_info.c: GFX12_FEATURES, .ver
;;;; 12, verx10 ver * 10): gen120.xml. :eu-encoding is the EU instruction encoding Mesa writes for it
;;;; (gen_compact.cpp: 12 <= ver < 20 is Xe). :device-id is one of tgl_gt2's PCI ids, 8086:9A49
;;;; (iris_pci_ids.h: tgl_gt2, "Intel(R) Iris(R) Xe Graphics" [MESAPCI]; 9A40 is the same GPU). The rest are intel_device_info_tgl_gt2's (GFX12_GT_CONFIG(2)): one slice of 6 dual
;;;; subslices of 16 EUs (96), 8 L3 banks, 7 threads per EU, 32-byte GRF registers, a 12.5 MHz timestamp
;;;; (GFX11_FEATURES), the thread limits of GFX12_MAX_THREADS (max-cs-threads per dual subslice), the
;;;; aux map, no 64-bit float or integer (GFX11_FEATURES).
;;;; :pat-wc is the PAT index of a buffer the CPU writes combined, the GPU reads (intel_device_info.c,
;;;; GFX12_PAT_ENTRIES: .writecombining = PAT_ENTRY(1, WC)): the xe driver's VM_BIND takes it.

(in-package :isa.i915)

(defmodel tgl :family i915 :isa i915 :role :gpu
  :doc "Tiger Lake GT2 (gen 12, Xe-LP): Intel Iris Xe Graphics"
  :gen 120 :eu-encoding "Xe" :device-id #x9A49 :platform "TGL" :gt 2
  :num-slices 1 :num-subslices 6 :max-eus-per-subslice 16 :l3-banks 8 :num-thread-per-eu 7 :grf-size 32
  :timestamp-frequency 12500000 :max-vs-threads 546 :max-gs-threads 336 :max-tcs-threads 336
  :max-tes-threads 546 :max-cs-threads 112 :has-llc t :has-64bit-float nil :has-64bit-int nil :has-aux-map t :pat-wc 1)
