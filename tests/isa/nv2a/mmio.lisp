;;;; mmio.lisp - the NV2A's MMIO blocks on hand-made cases: identities, interrupts, lanes, PRAMIN, USER.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each line states what [XEMU] says the register does (pmc.c, pbus.c, pfifo.c,
;;;; ptimer.c, pfb.c, pgraph.c, pcrtc.c, pramdac.c, user.c, nv2a.c) and prints
;;;; what the description did. The golden file was checked against those
;;;; statements once and by the test since.

(in-package :isa.nv2a)

(declaim (type nv2a *g*))
(defvar *g* (make-nv2a))

;; the machine's hooks: a clock of one second
(defun nv2a-clock-ns () 1000000000)
(defun nv2a-ram-read32 (address) (declare (type u32 address) (ignorable address)) 0)
(defun nv2a-ram-size () #x4000000)

(defun show (what v)
  (declare (type string what) (type u64 v))
  (host-write-string what) (host-write-string ": ") (host-write-hex v 1) (host-newline))

(defun rd (off) (declare (type u32 off)) (nv2a-mmio-read *g* off 4))
(defun wr (off v) (declare (type u32 off v)) (nv2a-mmio-write *g* off 4 v))

(defun run-mmio ()
  (let ((g *g*))
    (nv2a-reset g)
    (show "PMC_BOOT_0 (02A000A3)" (rd #x0))
    (show "PBUS PCI_NV_0 vendor 10DE device 02A0 (02A010DE)" (rd #x1800))
    (show "PBUS PCI_NV_2 class VGA revision A1 (030000A1)" (rd #x1808))
    (show "PFIFO RUNOUT_STATUS low mark (10)" (rd #x2400))
    (show "PFIFO CACHE1_STATUS low mark: CACHE1 empty (10)" (rd #x3214))
    (show "PFIFO CACHE1_DMA_CTL reads VALID (80000000)" (rd #x3230))
    (show "PFB CSTATUS the RAM size (4000000)" (rd #x10020C))
    (show "PRAMDAC PLL_TEST_COUNTER locks (F8000000)" (rd #x680514))
    ;; PTIMER: 233333324 ticks in a second at the reset NVPLL, in units of 32: 233333324 * 32
    (show "PTIMER TIME_0 after 1 s (DE8624C * 32 = 1BD0C4980: BD0C4980)" (rd #x9400))
    (show "PTIMER TIME_1 (1)" (rd #x9410))
    ;; NVPLL: M 1, N 0x1C, P 1: 16666666 * 28 / 2 / 1 = 233333324 Hz; M 2, N 24, P 0: 199999992
    (wr #x680500 #x00001802)
    (show "core clock after NVPLL M 2 N 24 P 0 (BEBC1F8 = 199999992)" (nv2a-core-clock g))
    ;; the vblank: PCRTC INTR_0 bit 0; with INTR_EN its PMC bit 24; the line with PMC_INTR_EN_0
    (wr #x600140 1)
    (nv2a-vblank g)
    (show "PCRTC_INTR_0 after a vblank (1)" (rd #x600100))
    (show "PMC_INTR_0 (1000000)" (rd #x100))
    (show "irq with PMC_INTR_EN_0 0 (0)" (nv2a-irq g))
    (wr #x140 1)
    (show "irq with PMC_INTR_EN_0 1 (1)" (nv2a-irq g))
    (wr #x600100 1)
    (show "PMC_INTR_0 after the write-1 clear of PCRTC (0)" (rd #x100))
    (show "irq (0)" (nv2a-irq g))
    ;; lanes: a byte write at offset 1 changes bits 8-15 only; a 16-bit read at offset 2
    (wr #x600804 #x11223344)
    (nv2a-mmio-write g #x600805 1 #xAB)
    (show "PCRTC_CONFIG after a byte write at +1 (1122AB44)" (rd #x600804))
    (show "16-bit read at +2 (1122)" (nv2a-mmio-read g #x600806 2))
    (show "PCRTC_START masked to 27 bits (7FFFFFC)" (progn (wr #x600800 #xFFFFFFFC) (rd #x600800)))
    ;; PRAMIN
    (wr #x700010 #xCAFEF00D)
    (show "PRAMIN word 4 (CAFEF00D)" (aref (nv2a-ramin g) 4))
    (show "PRAMIN read (CAFEF00D)" (rd #x700010))
    ;; USER: channel 0 in DMA mode and current: DMA_PUT is CACHE1_DMA_PUT
    (wr #x2504 1)
    (wr #x3204 #x100)
    (wr #x800040 #x1234)
    (show "CACHE1_DMA_PUT after a USER write (1234)" (rd #x3240))
    (show "USER DMA_GET (0)" (rd #x800044))
    ;; PGRAPH INCREMENT: READ_3D + 1 mod MODULO_3D (2)
    (wr #x400710 #x20000000)
    (wr #x40071C 2)
    (show "PGRAPH_SURFACE after INCREMENT (21000000)" (rd #x400710))
    (wr #x40071C 2)
    (show "PGRAPH_SURFACE after a second INCREMENT: wraps (20000000)" (rd #x400710))
    ;; a block that is not described reads 0 and is said once
    (show "PVIDEO read (0)" (rd #x8100))
    (show "PVIDEO read again, said once (0)" (rd #x8104))
    (show "refused (2)" (nv2a-refused g))))

(define-entry main "main" ()
  (run-mmio))
