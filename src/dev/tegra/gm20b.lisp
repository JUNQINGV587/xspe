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
;;;; BAR1 (5800_0000h, 16 MiB): an access at offset O goes to the GPU's
;;;; virtual address O of the address space that BUS_BAR1_BLOCK (1704h)
;;;; names: MODE (31) virtual, TARGET (29:28), PTR (27:0) the instance
;;;; block's address >> 12 ([NVGPU] hw_bus_gm20b.h). The instance block's
;;;; word 128 holds the page directory's target (1:0), the big page size
;;;; (11: 0 128 KiB, 1 64 KiB) and its address 31:12, word 129 its bits
;;;; 39:32 ([NVGPU] hw_ram_gm20b.h). The walk is the GM20B GMMU's two
;;;; levels (src/isa/sm53/mmu.lisp, gen/gmmu.lisp: an 8-byte dual PDE, its
;;;; big table's aperture 1:0 and address 31:4, its small table's 33:32
;;;; and 63:36; an 8-byte PTE, VALID 0, address 31:4, each address >> 12;
;;;; the directory's index va 39:27 with 128 KiB big pages, 39:26 with 64
;;;; KiB, the small table's down to 12, the big one's down to 17 or 16,
;;;; [NOUVEAU-VMM]); the big page's entry is read first. Every address the
;;;; GPU reads or makes is a device address of the SMMU's GPU client
;;;; (GPUB, src/dev/tegra/mc.lisp). An access to an unmapped page reads 0
;;;; and drops a write (said once). The apertures (video or system memory,
;;;; coherent or not) are one memory here, as on the T210, which has no
;;;; video memory. A BAR1 block not virtual (MODE 0) is refused (said
;;;; once) and reads 0.
;;;;
;;;; Not described: every engine, the Falcons (PMU, FECS, GPCCS), the
;;;; memory interface.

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

;;; ---- BAR1 ----------------------------------------------------------------------------------------

(defconstant +gm20b-bar1-none+ #xFFFFFFFFFFFFFFFF)
(declaim (type u32 *gm20b-bar1-said*))
(defparameter *gm20b-bar1-said* 0)

(defmacro tgm20b-dev-read32 (m iova) `(dev-dma-read32 (tmc-translate ,m #xAAC ,iova)))

(defun tgm20b-bar1-pa (m off)
  "the physical address of BAR1's byte offset OFF through the GMMU and the SMMU (MC M), or +GM20B-BAR1-NONE+"
  (declare (type tegra-mc m) (type u64 off))
  (let ((blk (tgm20b-word #x1704)))
    (if (not (logbitp 31 blk))
        (progn (when (= *gm20b-bar1-said* 0)
                 (setq *gm20b-bar1-said* 1)
                 (say 1 "tegra gm20b: BAR1 in physical mode is not described: reads 0"))
               +gm20b-bar1-none+)
        (let* ((inst (ash (ldb (byte 28 0) blk) 12))
               (w128 (tgm20b-dev-read32 m (+ inst #x200)))
               (w129 (tgm20b-dev-read32 m (+ inst #x204)))
               (pdb (logior (ash (ldb (byte 8 0) w129) 32) (logand w128 #xFFFFF000)))
               (big64 (logbitp 11 w128))
               (pdshift (if big64 26 27))
               (bigshift (if big64 16 17))
               (pde (+ pdb (* 8 (logand (ash off (- pdshift)) (- (ash 1 (- 40 pdshift)) 1)))))
               (pd0 (tgm20b-dev-read32 m pde))
               (pd1 (tgm20b-dev-read32 m (+ pde 4)))
               (pa +gm20b-bar1-none+))
          ;; the big page's entry first
          (when (/= (ldb (byte 2 0) pd0) 0)
            (let* ((pte (+ (ash (ldb (byte 28 4) pd0) 12)
                           (* 8 (logand (ash off (- bigshift)) (- (ash 1 (- pdshift bigshift)) 1)))))
                   (e (tgm20b-dev-read32 m pte)))
              (when (logbitp 0 e)
                (setq pa (+ (ash (ldb (byte 28 4) e) 12) (logand off (- (ash 1 bigshift) 1)))))))
          (when (and (= pa +gm20b-bar1-none+) (/= (ldb (byte 2 0) pd1) 0))
            (let* ((pte (+ (ash (ldb (byte 28 4) pd1) 12)
                           (* 8 (logand (ash off -12) (- (ash 1 (- pdshift 12)) 1)))))
                   (e (tgm20b-dev-read32 m pte)))
              (when (logbitp 0 e)
                (setq pa (+ (ash (ldb (byte 28 4) e) 12) (ldb (byte 12 0) off))))))
          (if (= pa +gm20b-bar1-none+)
              (progn (when (= (logand *gm20b-bar1-said* 2) 0)
                       (setq *gm20b-bar1-said* (logior *gm20b-bar1-said* 2))
                       (say 1 "tegra gm20b: BAR1 offset " (hex off 6) " is not mapped: reads 0 (said once)"))
                     pa)
              (tmc-translate m #xAAC pa))))))

(defun tgm20b-bar1-read (m off)
  "the word at BAR1's byte offset OFF (aligned)"
  (declare (type tegra-mc m) (type u64 off))
  (let ((pa (tgm20b-bar1-pa m off)))
    (if (= pa +gm20b-bar1-none+) 0 (dev-dma-read32 pa))))

(defun tgm20b-bar1-write (m off v mask)
  (declare (type tegra-mc m) (type u64 off) (type u32 v mask))
  (let ((pa (tgm20b-bar1-pa m off)))
    (unless (= pa +gm20b-bar1-none+) (dev-dma-write32 pa (dev-merge (dev-dma-read32 pa) v mask))))
  nil)

(defun tgm20b-write (off v mask)
  "the lanes MASK selects of V to byte offset OFF of BAR0 (NV_PMC_BOOT_0 read only)"
  (declare (type u32 off v mask))
  (unless (or (= off 0) (tgm20b-ptop-p off))
    (let ((pa (+ +gm20b-bar0+ off)))
      (dev-dma-write32 pa (dev-merge (dev-dma-read32 pa) v mask))))
  nil)
