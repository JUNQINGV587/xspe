;;;; mc.lisp - Tegra's memory controller (MC) and external memory controller (EMC) with its DRAM's mode registers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MC: the arbiter between the SoC's clients and DRAM. [HEKATE] bdk/mem/mc.c
;;;; and mc_t210.h (the T210 TRM "MC", not read here: *unverified* beyond
;;;; that use): its registers are configuration a driver writes and reads
;;;; back (the carveouts, the video protect region, the arbitration), with
;;;; these that do something:
;;;;
;;;;   10h SMMU_CONFIG: 1 turns on the SMMU's translation for the clients
;;;;       that use it: refused (said once), the clients' addresses then
;;;;       taken as physical
;;;;   50h EMEM_CFG: the DRAM's size in MiB, which the machine reads to place
;;;;       its memory (MC-DRAM-MIB)
;;;;   65Ch IRAM_BOM, 660h IRAM_TOM: the window of IRAM the AHB clients
;;;;       reach (kept; every client of this model reaches all memory)
;;;;
;;;; EMC: the DRAM's controller, [HEKATE] bdk/mem/sdram.c and emc_t210.h:
;;;; the timing and pad registers a DRAM bring-up writes are kept; these do
;;;; something:
;;;;
;;;;   28h TIMING_CONTROL: 1 latches the shadowed timings: done at once
;;;;   ECh MRR: a write (rank 31:30, mode register 23:16) reads the DRAM's
;;;;       mode register into its data (15:0) and sets MRR_DIVLD; a read
;;;;       clears it
;;;;   2B4h EMC_STATUS: MRR_DIVLD (20)
;;;;
;;;; The DRAM's mode registers (JESD209-4 LPDDR4, *unverified*): MR5 its
;;;; manufacturer (the model: 01h, Samsung), MR6 and MR7 revisions (0), MR8
;;;; its type, density and width (the model: 10h, 8 Gb per channel, x16).
;;;; Each of EMC0 and EMC1 (the two channels) is an instance of its own.

(in-package :dev.tegra)

(defstruct (tegra-mc (:include dev) (:conc-name tmc-)))

(defun tmc-read (m off)
  (declare (type tegra-mc m) (type u32 off))
  (dev-read m off))

(defun tmc-write (m off v mask)
  (declare (type tegra-mc m) (type u32 off v mask))
  (dev-store m off v mask)
  (when (and (= off #x10) (logbitp 0 (dev-reg m #x10)))
    (dev-refuse m 0 "tegra mc: the SMMU's translation is not described: clients' addresses are taken as physical"))
  nil)

(defun tmc-dram-mib (m)
  "the DRAM's size in MiB, as EMEM_CFG says"
  (declare (type tegra-mc m))
  (dev-reg m #x50))

(defstruct (tegra-emc (:include dev) (:conc-name temc-)))

(defun temc-mode-register (n)
  "the DRAM's mode register N, as MRR reads it"
  (declare (type u32 n))
  (cond ((= n 5) #x01)
        ((= n 8) #x10)
        (t 0)))

(defun temc-read (e off)
  "the DRAM interface settled at once: INTSTATUS (00h) CLKCHANGE_COMPLETE (4); EMC_STATUS (2B4h) no timing
   update stalled (23), no power-down (5:4), no self-refresh (9:8), the request FIFO empty (0); DIG_DLL_STATUS
   (2C4h) the DLL locked (15) and its lock done (17) ([HEKATE] modules/hekate_libsys_minerva waits on these)"
  (declare (type tegra-emc e) (type u32 off))
  (cond ((= off #xEC)
         (let ((v (dev-reg e off)))
           (dev-clear-bits e #x2B4 (ash 1 20))
           v))
        ((= off #x28) 0)
        ((= off #x00) (logior (dev-read e off) #x10))
        ((= off #x2B4) (logior (logand (dev-read e off) (lognot (logior (ash 1 23) #x330))) 1))
        ((= off #x2C4) (logior (dev-read e off) #x28000))
        (t (dev-read e off))))

(defun temc-write (e off v mask)
  (declare (type tegra-emc e) (type u32 off v mask))
  (cond ((= off #xEC)
         (let ((w (dev-merge (dev-reg e off) v mask)))
           (setf (dev-reg e off) (logior (logand w #xFFFF0000) (temc-mode-register (ldb (byte 8 16) w))))
           (dev-set-bits e #x2B4 (ash 1 20))))
        ((= off #x2B4) nil)
        ((= off #x00) (dev-w1c e off v mask))
        (t (dev-store e off v mask)))
  nil)
