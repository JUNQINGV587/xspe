;;;; host.lisp - the platform: a Voodoo card's registers, memory-mapped through PCI.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The card is a PCI device of vendor #x121A, device #x0001 (Voodoo Graphics) or #x0002
;;;; (Voodoo2) whose BAR0 maps its 16 MiB: registers, the LFB, the texture window ([SST1] 4,
;;;; 6). The steps are described here, once, for every platform ([OPTN64] core/dos/voodoo.s
;;;; does the same on MS-DOS): find the device on the PCI bus, read BAR0 (configuration
;;;; register #x10, the BIOS placed it), set initEnable (configuration register #x40) to 3 so
;;;; that register and FIFO writes are taken ([SST1] 6), map BAR0's physical range, then read
;;;; and write words in it. A resolute gives the platform's primitives, no more:
;;;;
;;;;   (host-pci-find vendor device)        ; the function's address (bus << 16 | dev << 11 |
;;;;                                        ; fn << 8: configuration mechanism #1's), or
;;;;                                        ; #xFFFFFFFF when none
;;;;   (host-pci-read32 address reg)        ; a configuration dword
;;;;   (host-pci-write32 address reg v)
;;;;   (host-phys-map phys bytes)           ; 1 when the range is mapped, uncached, as the
;;;;                                        ; window HOST-VD-WRITE32 and -READ32 reach
;;;;   (host-vd-write32 offset v) (host-vd-read32 offset) (host-phys-unmap)
;;;;   (host-vd-write16 offset v)           ; a 16-bit write: one pixel of a 16-bit LFB format
;;;;                                        ; ([SST1] 5.20: the byte lanes of a PCI write)
;;;;
;;;; Resolutes: tools/ctil/resolute/voodoo (FreeBSD: /dev/pci's PCIOCGETCONF, PCIOCREAD,
;;;; PCIOCWRITE; /dev/mem's mmap). An MS-DOS resolute gives the same with configuration
;;;; mechanism #1 (ports #xCF8 and #xCFC: [OPTN64] scans bus 0 so) or the PCI BIOS (INT 1Ah,
;;;; B1xxh), and maps through its DOS extender (DPMI function 0800h, or [OPTN64]'s
;;;; O64_MAPPHYS). Without a resolute the reference bodies say there is no card, and a build
;;;; runs on the reference Voodoo (raster.lisp).

(in-package :isa.voodoo)

(defhost host-pci-find ((vendor u32) (device u32)) u32 #xFFFFFFFF)
(defhost host-pci-read32 ((address u32) (reg u32)) u32 0)
(defhost host-pci-write32 ((address u32) (reg u32) (v u32)) nil nil)
(defhost host-phys-map ((phys u64) (bytes u32)) u32 0)
(defhost host-phys-unmap () nil nil)
(defhost host-vd-write32 ((offset u32) (v u32)) nil nil)
(defhost host-vd-write16 ((offset u32) (v u32)) nil nil)
(defhost host-vd-read32 ((offset u32)) u32 0)

;; the card's model's device number ([SST1] 6, [V2SPEC] 6: the device ID register)
(defconstant +vd-pci-device+ (with-model (voodoo) (model-value :pci-device)))

(defun vd-card-open ()
  "find the build's model's card, enable it, map BAR0: 1 when there is one ([SST1] 4, 6)"
  (let ((a (host-pci-find #x121A +vd-pci-device+)))
    (if (= a #xFFFFFFFF)
        0
        (let ((bar (logand (host-pci-read32 a #x10) #xFFFFFFF0)))
          (host-pci-write32 a #x40 3)
          (host-phys-map bar #x1000000)))))
