;;;; gm20b.lisp - Tegra X1's GPU, the GM20B: its register window (BAR0): its identity and its GPC PLL.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GPU's MMIO is 5700_0000h-5FFF_FFFFh ([T210TRM] 2.1, the GART
;;;; region and its note 1); Horizon's nvservices maps two 16 MiB windows of
;;;; it, 5700_0000h (the registers, BAR0) and 5800_0000h (BAR1), seen as
;;;; its QueryIoMapping SVCs. The TRM does not describe the GPU's registers.
;;;; Every register of BAR0 holds what is written to it (kept in the wide
;;;; space at its physical address, as a block of the SoC that is not
;;;; described, sys/nx/soc), except these, by byte offset in BAR0:
;;;;
;;;;   0h       NV_PMC_BOOT_0, read only: 12B000A1h, the GM20B's identity
;;;;            as a Switch's reports itself to Linux's nouveau ([NXDMESG]:
;;;;            "57000000.gpu: NVIDIA GM20B (12b000a1)"). Horizon's
;;;;            nvservices reads it first, and with 0 there finds no GPU.
;;;;   13_7000h GPCPLL_CFG: LOCK (17) reads 1 while ENABLE (0) is set, IDDQ
;;;;            (1) clear and lock detection on (LOCK_DET_OFF, 4, clear)
;;;;   13_7014h GPCPLL_DVFS1: DFS_CAL_DONE (31) reads as EN_DFS_CAL (30)
;;;;   13_28A0h GPC_BCAST_NDIV_SLOWDOWN_DEBUG: PLL_DYNRAMP_DONE_SYNCED (24)
;;;;            reads as GPCPLL_NDIV_SLOWDOWN's (13_701Ch) EN_DYNRAMP (31)
;;;;   7_0000h  FB_FLUSH, 7_0004h L2_SYSTEM_INVALIDATE, 7_000Ch
;;;;            L2_CLEAN_COMPTAGS, 7_0010h L2_FLUSH_DIRTY: PENDING (0) and
;;;;            OUTSTANDING (1) read 0, the flush done at once (no cache
;;;;            or memory interface is modelled to flush)
;;;;   10_0CD0h MMU_VPR_INFO: FETCH (2) reads 0, the fetch done at once
;;;;            (the fields it fetches read as written)
;;;;   10_0C80h MMU_CTRL: PRI_FIFO_EMPTY (15) reads 1 and PRI_FIFO_SPACE
;;;;            (23:16) 8, the MMU's request FIFO always empty; 8 is a
;;;;            model's value *(unverified: the FIFO's depth is not known;
;;;;            a driver waits only for a non-zero space)*
;;;;
;;;; The flush and VPR registers and fields are [NVGPU]'s
;;;; hw/gm20b/hw_flush_gm20b.h and hw_fb_gm20b.h.
;;;;
;;;; PTOP, the GPU's topology, read only (writes dropped). Its values were
;;;; not read from a GM20B: they are built from the drivers *(unverified,
;;;; the maintainer's choice until a dump of a real GM20B is had)*:
;;;;
;;;;   2_2430h NUM_GPCS 1, 2_2434h TPC_PER_GPC 2 (256 CUDA cores, [T210TRM]
;;;;           1, as two Maxwell SMs of 128), 2_2438h NUM_FBPS 1, 2_2450h
;;;;           LTC_PER_FBP 1, 2_2454h NUM_LTCS 1, 2_245Ch SLICES_PER_LTC 2
;;;;           *(the FB and L2 counts unverified)*
;;;;   2_2700h DEVICE_INFO, 64 words: two engines, as [NOUVEAU]'s GM20B
;;;;           (nv12b_chipset) has them, GR and CE2, each an ENUM word
;;;;           chained to an ENGINE_TYPE word (the format of [NOUVEAU]
;;;;           top/gk104.c gk104_top_parse and [NVGPU] hw_top_gm20b.h), the
;;;;           rest NOT_VALID:
;;;;           GR:  engine 0, runlist 0, intr 12, reset 12; type 0
;;;;           CE2: engine 1, runlist 0, reset 21, no intr given; type 3
;;;;           One runlist ([NVGPU] hw_fifo_gm20b.h, ENG_RUNLIST's size 1);
;;;;           the reset bits are MC_ENABLE's PGRAPH (12) and CE2 (21)
;;;;           ([NVGPU] hw_mc_gm20b.h); GR's intr is PGRAPH's pending bit
;;;;           (12) of the GK20A and the GF100 ([NVGPU] hw_mc_gk20a.h,
;;;;           [NOUVEAU] mc/gf100.c) *(unverified on the GM20B)*; the engine
;;;;           numbers *(unverified)*. No DATA word: [NVGPU]
;;;;           (gk20a_fifo_init_engine_info) then takes fault id 0 for GR
;;;;           and 1Bh for CE2 (the copy engine on GR's runlist), and pri
;;;;           base 0. CE2's intr left out rather than guessed (nvgpu keeps
;;;;           the previous engine's)
;;;;   2390h   PBDMA_MAP(0): 1, the one PBDMA ([NVGPU] PBDMA_MAP's size 1)
;;;;           serves runlist 0
;;;;
;;;; The GPC PLL's registers and bits are as [NOUVEAU] drives them
;;;; (nvkm/subdev/clk/gk20a.h, gk20a.c gk20a_pllg_enable, gm20b.c
;;;; gm20b_clk_init_dvfs and gm20b_pllg_slide), which wait up to 300 us for
;;;; the lock, 10 us for the calibration ("spec < 2us") and 500 us for the
;;;; ramp: here each is done at once, a model's choice. The VCO, its
;;;; coefficients and the calibration's ADC reading (GPCPLL_CFG3's
;;;; DFS_TESTOUT) are not described: they read as written. Pcv (the
;;;; process that serves clkrst) drives this PLL to set the GPU's clock.
;;;;
;;;; Not described: every engine, the Falcons (PMU, FECS, GPCCS), the
;;;; memory interface and BAR1.

(in-package :dev.tegra)

(defconstant +gm20b-bar0+ #x57000000)
(defconstant +gm20b-boot0+ #x12B000A1)

(defmacro tgm20b-word (off) `(dev-dma-read32 (+ +gm20b-bar0+ ,off)))

(defun tgm20b-ptop (off)
  "PTOP's word at byte offset OFF (2_2400h-2_27FFh), and 2390h PBDMA_MAP(0); 0 for one not described"
  (declare (type u32 off))
  (cond ((= off #x22430) 1) ((= off #x22434) 2) ((= off #x22438) 1)
        ((= off #x22450) 1) ((= off #x22454) 1) ((= off #x2245C) 2)
        ;; GR: ENUM (chained) engine 0 runlist 0 intr 12 reset 12; ENGINE_TYPE 0
        ((= off #x22700) (logior #x80000000 (ash 0 26) (ash 0 21) (ash 12 15) (ash 12 9) #x3C 2))
        ((= off #x22704) 3)
        ;; CE2: ENUM (chained) engine 1 runlist 0 reset 21 (no intr); ENGINE_TYPE 3
        ((= off #x22708) (logior #x80000000 (ash 1 26) (ash 0 21) (ash 21 9) #x34 2))
        ((= off #x2270C) (logior (ash 3 2) 3))
        ((= off #x2390) 1)
        (t 0)))

(defun tgm20b-ptop-p (off)
  (declare (type u32 off))
  (or (and (>= off #x22400) (< off #x22800)) (= off #x2390)))

(defun tgm20b-read (off)
  "the word at byte offset OFF of BAR0 (24 bits, aligned)"
  (declare (type u32 off))
  (let ((v (tgm20b-word off)))
    (cond ((= off 0) +gm20b-boot0+)
          ((tgm20b-ptop-p off) (tgm20b-ptop off))
          ((= off #x137000)
           (let ((lock (and (logbitp 0 v) (not (logbitp 1 v)) (not (logbitp 4 v)))))
             (logior (logand v (lognot (ash 1 17))) (if lock (ash 1 17) 0))))
          ((= off #x137014)
           (logior (logand v #x7FFFFFFF) (ash (ldb (byte 1 30) v) 31)))
          ((= off #x1328A0)
           (logior (logand v (lognot (ash 1 24))) (ash (ldb (byte 1 31) (tgm20b-word #x13701C)) 24)))
          ((or (= off #x70000) (= off #x70004) (= off #x7000C) (= off #x70010)) (logand v (lognot 3)))
          ((= off #x100CD0) (logand v (lognot 4)))
          ((= off #x100C80) (logior (logand v (lognot #xFF8000)) #x88000))
          (t v))))

(defun tgm20b-write (off v mask)
  "the lanes MASK selects of V to byte offset OFF of BAR0 (NV_PMC_BOOT_0 read only)"
  (declare (type u32 off v mask))
  (unless (or (= off 0) (tgm20b-ptop-p off))
    (let ((pa (+ +gm20b-bar0+ off)))
      (dev-dma-write32 pa (dev-merge (dev-dma-read32 pa) v mask))))
  nil)
