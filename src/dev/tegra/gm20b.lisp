;;;; gm20b.lisp - Tegra X1's GPU, the GM20B: its register window (BAR0) as far as its identity.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GPU's MMIO is 5700_0000h-5FFF_FFFFh ([T210TRM] 2.1, the GART
;;;; region and its note 1); Horizon's nvservices maps two 16 MiB windows of
;;;; it, 5700_0000h (the registers, BAR0) and 5800_0000h (BAR1), seen as
;;;; its QueryIoMapping SVCs. The TRM does not describe the GPU's registers.
;;;;
;;;; Described: NV_PMC_BOOT_0 (BAR0 0h), the GPU's identity, read only:
;;;; 12B000A1h, the architecture 12h (28:24), the implementation Bh (23:20),
;;;; the revision A1h (7:0), as a Switch's GM20B reports itself to Linux's
;;;; nouveau ([NXDMESG]: "57000000.gpu: NVIDIA GM20B (12b000a1)"); the field
;;;; layout as nouveau decodes it *(unverified: not read in nouveau's
;;;; source here)*. Horizon's nvservices reads it first, and with 0 there
;;;; finds no GPU and faults on a null pointer.
;;;;
;;;; Every other register of both windows holds what is written to it, as
;;;; a block of the SoC that is not described (sys/nx/soc): no engine, no
;;;; Falcon (PMU, FECS, GPCCS) and no memory interface yet.

(in-package :dev.tegra)

(defconstant +gm20b-boot0+ #x12B000A1)

(defun tgm20b-read (off plain)
  "the word at byte offset OFF of BAR0 (24 bits), PLAIN what the window holds there"
  (declare (type u32 off plain))
  (if (= off 0) +gm20b-boot0+ plain))

(defun tgm20b-writable-p (off)
  "whether a write to byte offset OFF of BAR0 is kept (NV_PMC_BOOT_0 is read only)"
  (declare (type u32 off))
  (/= off 0))
