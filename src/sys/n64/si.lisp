;;;; si.lisp - the serial interface: 64-byte DMA between RDRAM and the PIF's RAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/interfaces/si.c ([N64BREW] "Serial Interface"). At
;;;; 0480_0000h:
;;;;
;;;;   00h SI_DRAM_ADDR     the RDRAM address of a DMA
;;;;   04h SI_PIF_AD_RD64B  written: a DMA of PIF RAM's 64 bytes to RDRAM
;;;;                        (the PIF runs its command block first, pif.lisp)
;;;;   08h SI_PIF_AD_WR4B   written: a 4-byte write to PIF RAM
;;;;   10h SI_PIF_AD_WR64B  written: a DMA of 64 bytes from RDRAM to PIF RAM
;;;;                        (then the PIF acts on its control byte)
;;;;   14h SI_PIF_AD_RD4B   written: a 4-byte read of PIF RAM
;;;;   18h SI_STATUS        read: DMA busy (0), IO busy (1), DMA error (3),
;;;;                        interrupt (12); written: acknowledges it
;;;;
;;;; The data moves at once; the DMA ends (the SI interrupt) 4096 PClocks
;;;; later ([AETHER64]'s round figure for the slow serial link; a gap: the
;;;; joybus's real timing per byte is not described).
;;;;
;;;; Not modelled: the 4-byte transfers (as in [AETHER64]; refused, said
;;;; once). LLE only: nothing.

(in-package :sys.n64)

(defconstant +si-dma-cycles+ 4096)

(declaim (type u32 *si-dram* *si-status*) (type u8 *si-4b-said*))
(defparameter *si-dram* 0)
(defparameter *si-status* 0)
(defparameter *si-4b-said* 0)

(defun si-reset ()
  (setq *si-dram* 0 *si-status* 0)
  nil)

(defun si-dma (to-rdram)
  (declare (type u8 to-rdram))
  (let ((dram (logand *si-dram* #x00FFFFF8)))
    (cond ((> (+ dram 64) *rdram-size*)
           (say 1 "si: a DMA at " (hex dram 8) " outside RDRAM"))
          ((= to-rdram 1)
           (pif-poll)
           (guest-move dram +pif-ram+ 64))
          (t
           (guest-move +pif-ram+ dram 64)
           (pif-process))))
  (setq *si-status* (logior *si-status* 1))
  (sched-in ev-si-dma +si-dma-cycles+))

(defun si-dma-event ()
  (setq *si-status* (logand *si-status* (lognot 3)))
  (mi-raise +mi-si+))

(defun si-read (p)
  (declare (type u32 p))
  (case (ash (logand p #x1F) -2)
    (0 *si-dram*)
    (6 (logior *si-status* (if (logbitp +mi-si+ *mi-intr*) #x1000 0)))
    (t 0)))

(defun si-write (p v)
  (declare (type u32 p v))
  (case (ash (logand p #x1F) -2)
    (0 (setq *si-dram* (logand v #x00FFFFF8)))
    (1 (si-dma 1))
    (4 (si-dma 0))
    ((2 5) (when (= *si-4b-said* 0)
             (setq *si-4b-said* 1)
             (say 0 "si: the 4-byte PIF transfers are not modelled; refused")))
    (6 (mi-clear +mi-si+))
    (t nil))
  nil)
