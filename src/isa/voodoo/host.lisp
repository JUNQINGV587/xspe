;;;; host.lisp - the platform: a Voodoo card's registers, memory-mapped through PCI.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The card is a PCI device of vendor #x121A, device #x0001 (Voodoo Graphics) or #x0002
;;;; (Voodoo2) whose BAR0 maps its 16 MiB: registers, the LFB, the texture window ([SST1] 4,
;;;; 6; the scan as [OPTN64]'s driver does it). The resolute tools/ctil/resolute/voodoo
;;;; finds it (FreeBSD's /dev/pci, PCIOCGETCONF), maps BAR0 through /dev/mem and writes
;;;; initEnable (configuration register #x40) = 3 ([SST1] 6: FIFO and register writes
;;;; enabled). Without a resolute, the reference bodies below are the card: none
;;;; (HOST-VD-OPEN 0), so a build runs on the reference Voodoo (raster.lisp) instead.
;;;;
;;;;   (host-vd-open device)        ; 1 when a card of DEVICE (1 or 2) is mapped, else 0
;;;;   (host-vd-write32 offset v)   ; a 32-bit write at OFFSET of BAR0
;;;;   (host-vd-read32 offset)      ; a 32-bit read
;;;;   (host-vd-close)

(in-package :isa.voodoo)

(defhost host-vd-open ((device u32)) u32 0)
(defhost host-vd-write32 ((offset u32) (v u32)) nil nil)
(defhost host-vd-read32 ((offset u32)) u32 0)
(defhost host-vd-close () nil nil)

;; the card's model's device number ([SST1] 6, [V2SPEC] 6: the device ID register)
(defconstant +vd-pci-device+ (with-model (voodoo) (model-value :pci-device)))
