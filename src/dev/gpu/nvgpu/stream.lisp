;;;; stream.lisp - live Maxwell/Ampere GPFIFO command-stream bridge into core:stream-exec / core:streamplan.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Connects real nvgpu (GM20B Maxwell & GA10F Ampere) GPFIFO execution (maxwell-run)
;;;; directly to the exact same arch-neutral zero-allocation command-stream resolver used
;;;; by PS3 RSX (src/core/gfx/streamexec.lisp + src/core/streamplan.lisp).
;;;;
;;;; Queue mapping:
;;;;   Queue 0  3D & Compute graphics pipeline (draws, clears, QMD launches, 3D/channel signals)
;;;;   Queue 1  GPFIFO puller syncpoint & semaphore wait queue (host1x fences, SEMAPHORED waits)
;;;;   Queue 2  Async DMA / Copy Engine / Inline-to-Memory / 2D blit upload & detile engine
;;;;
;;;; Syncpoint ID mapping (0..63, disjoint namespaces):
;;;;   0..31    host1x syncpoint IDs (mod 32)
;;;;   32..63   GPU VA memory semaphores (hashed into 32..63 so they never collide with host1x)
;;;;
;;;; Memory space mapping (via GMMU PTE kind):
;;;;   0        Pitch-linear staging / host-visible memory (+GMMU-KIND-PITCH+)
;;;;   1        Block-linear tiled GPU VRAM surface (/= +GMMU-KIND-PITCH+)
;;;;
;;;; All scheduling, syncpoint elision, signal coalescing, bubble hoisting, and CPU/GPU/Pair-Split
;;;; multiplexing policy lives strictly in arch-neutral src/core/. Zero heap allocation (ctil C99).

(in-package :dev.gpu.nvgpu)

(defconstant +mx-q-3d+   0 "3D & Compute graphics queue.")
(defconstant +mx-q-sync+ 1 "GPFIFO puller syncpoint & semaphore wait queue.")
(defconstant +mx-q-dma+  2 "Copy Engine DMA / I2M / 2D blit async transfer queue.")

(defstruct (mx-stream-ctx (:conc-name mxs-))
  "Zero-allocation live nvgpu -> core:stream-exec context and lifetime telemetry."
  (sx               (make-stream-exec) :type stream-exec)
  (tbl              (make-pp-rt-table) :type pp-rt-table)
  (enabled          1 :type u32)
  (flushed          0 :type u32)
  (next-tag         1 :type u32)
  (rt-mask          0 :type u64)        ; latest active 3D render-target resource mask
  ;; Runtime-probed host domain load & VRAM headroom (reconfigurable at runtime)
  (cpu-busy-pm      50       :type u64)
  (gpu-busy-pm      100      :type u64)
  (vram-free        67108864 :type u64) ; 64 MiB default headroom
  (wide-stall-ns    80000    :type u64)
  (split-overhead   1500     :type u64)
  ;; Cumulative lifetime telemetry across resolved GPFIFO runs
  (batches          0 :type u32)
  (cmds-in          0 :type u32)
  (cmds-live        0 :type u32)
  (elided-syncs     0 :type u32)
  (coalesced-syncs  0 :type u32)
  (hoisted-bubbles  0 :type u32)
  (cpu-dispatches   0 :type u32)
  (gpu-dispatches   0 :type u32)
  (split-dispatches 0 :type u32)
  (cpu-items        0 :type u64)
  (gpu-items        0 :type u64)
  (saved-cost-ns    0 :type u64))

(declaim (type mx-stream-ctx *mx-stream*))
(defvar *mx-stream* (make-mx-stream-ctx))

(defun mx-stream-init-table (tbl xfer-launch xfer-kib)
  "Populate a 2-domain (host CPU = 0, host GPU = 1) PP-RT-TABLE for nvgpu stream multiplexing."
  (declare (type pp-rt-table tbl) (type u64 xfer-launch xfer-kib))
  (let ((ops (logior (ash 1 +pp-op-draw+) (ash 1 +pp-op-clear+)
                     (ash 1 +pp-op-dispatch+) (ash 1 +pp-op-copy+))))
    (declare (type u32 ops))
    (pp-rt-table-reset tbl 2 2)
    ;; Domain 0: Host CPU (mem 0 = pitch/host)
    (pp-rt-set-domain tbl 0 0 0 0 ops 100 1)
    (pp-rt-set-op-cost tbl 0 +pp-op-draw+     60 0)
    (pp-rt-set-op-cost tbl 0 +pp-op-clear+    20 0)
    (pp-rt-set-op-cost tbl 0 +pp-op-dispatch+ 40 0)
    (pp-rt-set-op-cost tbl 0 +pp-op-copy+     16 0)
    ;; Domain 1: Host GPU (mem 1 = block-linear/VRAM)
    (pp-rt-set-domain tbl 1 1 0 0 ops 8000 1)
    (pp-rt-set-op-cost tbl 1 +pp-op-draw+      8 2000)
    (pp-rt-set-op-cost tbl 1 +pp-op-clear+     2 1000)
    (pp-rt-set-op-cost tbl 1 +pp-op-dispatch+ 12 2000)
    (pp-rt-set-op-cost tbl 1 +pp-op-copy+      4 1000)
    (pp-rt-set-xfer tbl 0 1 xfer-launch xfer-kib 1)
    (pp-rt-set-xfer tbl 1 0 (+ xfer-launch 500) (+ xfer-kib 2) 1))
  nil)

(defun mx-stream-reset ()
  "Reset nvgpu's live stream-exec context, default cost table, and lifetime telemetry."
  (let ((st *mx-stream*))
    (sx-reset (mxs-sx st))
    (mx-stream-init-table (mxs-tbl st) 2500 12)
    (setf (mxs-enabled st) 1
          (mxs-flushed st) 0
          (mxs-next-tag st) 1
          (mxs-rt-mask st) 0
          (mxs-cpu-busy-pm st) 50
          (mxs-gpu-busy-pm st) 100
          (mxs-vram-free st) 67108864
          (mxs-wide-stall-ns st) 80000
          (mxs-split-overhead st) 1500
          (mxs-batches st) 0
          (mxs-cmds-in st) 0
          (mxs-cmds-live st) 0
          (mxs-elided-syncs st) 0
          (mxs-coalesced-syncs st) 0
          (mxs-hoisted-bubbles st) 0
          (mxs-cpu-dispatches st) 0
          (mxs-gpu-dispatches st) 0
          (mxs-split-dispatches st) 0
          (mxs-cpu-items st) 0
          (mxs-gpu-items st) 0
          (mxs-saved-cost-ns st) 0))
  nil)

(defun mx-stream-configure (cpu-busy-pm gpu-busy-pm vram-free wide-stall-ns split-overhead)
  "Update live host domain temperatures and VRAM headroom for nvgpu stream multiplexing."
  (declare (type u64 cpu-busy-pm gpu-busy-pm vram-free wide-stall-ns split-overhead))
  (let ((st *mx-stream*))
    (setf (mxs-cpu-busy-pm st) cpu-busy-pm
          (mxs-gpu-busy-pm st) gpu-busy-pm
          (mxs-vram-free st) vram-free
          (mxs-wide-stall-ns st) wide-stall-ns
          (mxs-split-overhead st) split-overhead))
  nil)

(defun mx-stream-res-bit (gva)
  "Map a GPU VA into a 64-bit page-granular resource bitmask (0 when GVA = 0)."
  (declare (type u64 gva))
  (if (= gva 0)
      0
      (let ((slot (logand (logxor (ash gva -12) (ash gva -20)) 63)))
        (declare (type u64 slot))
        (ash 1 slot))))

(defun mx-stream-mem-of (gva)
  "Return 0 for pitch-linear staging memory (+GMMU-KIND-PITCH+), 1 for tiled/block-linear VRAM."
  (declare (type u64 gva))
  (if (and (/= gva 0) (/= (gmmu-kind gva) +gmmu-kind-pitch+)) 1 0))

(defun mx-stream-sync-id-sp (sp-id)
  "Map a host1x syncpoint ID into syncpoint slot 0..31."
  (declare (type u32 sp-id))
  (logand sp-id 31))

(defun mx-stream-sync-id-gva (gva)
  "Map a GPU VA memory semaphore into syncpoint slot 32..63 (disjoint from host1x 0..31)."
  (declare (type u64 gva))
  (logior 32 (wrap 32 (logand (logxor (ash gva -4) (ash gva -12)) 31))))

(defun mx-stream-flush ()
  "Resolve the currently buffered nvgpu GPFIFO batch through core:sx-plan-stream
   (elide syncs, coalesce signals, hoist independent bubbles, multiplex CPU/GPU/Split)
   and accumulate lifetime telemetry. Keeps the last resolved snapshot intact until
   the next recorded command lazily resets SX. Returns live command count."
  (let* ((st *mx-stream*)
         (sx (mxs-sx st)))
    (when (or (= (mxs-enabled st) 0) (= (sxe-count sx) 0) (= (mxs-flushed st) 1))
      (return-from mx-stream-flush (sxe-live-count sx)))
    (when (= (pprt-ndomains (mxs-tbl st)) 0)
      (mx-stream-init-table (mxs-tbl st) 2500 12))
    (let ((live (sx-plan-stream sx (mxs-tbl st) 0 1
                                (mxs-cpu-busy-pm st) (mxs-gpu-busy-pm st)
                                (mxs-vram-free st) (mxs-wide-stall-ns st)
                                (mxs-split-overhead st))))
      (declare (type u32 live))
      (setf (mxs-flushed st) 1
            (mxs-batches st) (wrap 32 (+ (mxs-batches st) 1))
            (mxs-cmds-in st) (wrap 32 (+ (mxs-cmds-in st) (sxe-count sx)))
            (mxs-cmds-live st) (wrap 32 (+ (mxs-cmds-live st) live))
            (mxs-elided-syncs st) (wrap 32 (+ (mxs-elided-syncs st) (sxe-stat-elided sx)))
            (mxs-coalesced-syncs st) (wrap 32 (+ (mxs-coalesced-syncs st) (sxe-stat-coalesced sx)))
            (mxs-hoisted-bubbles st) (wrap 32 (+ (mxs-hoisted-bubbles st) (sxe-stat-hoisted sx)))
            (mxs-cpu-dispatches st) (wrap 32 (+ (mxs-cpu-dispatches st) (sxe-stat-cpu sx)))
            (mxs-gpu-dispatches st) (wrap 32 (+ (mxs-gpu-dispatches st) (sxe-stat-gpu sx)))
            (mxs-split-dispatches st) (wrap 32 (+ (mxs-split-dispatches st) (sxe-stat-split sx)))
            (mxs-cpu-items st) (pp-rt-sat-add (mxs-cpu-items st) (sxe-stat-cpu-items sx))
            (mxs-gpu-items st) (pp-rt-sat-add (mxs-gpu-items st) (sxe-stat-gpu-items sx))
            (mxs-saved-cost-ns st) (pp-rt-sat-add (mxs-saved-cost-ns st) (sxe-stat-saved-cost sx)))
      live)))

(defun mx-stream-prepare ()
  (let* ((st *mx-stream*)
         (sx (mxs-sx st)))
    (when (= (mxs-flushed st) 1)
      (sx-reset sx)
      (setf (mxs-flushed st) 0))
    (when (>= (sxe-count sx) +sx-max-cmds+)
      (mx-stream-flush)
      (sx-reset sx)
      (setf (mxs-flushed st) 0)))
  nil)

(defun mx-stream-next-tag ()
  (let* ((st *mx-stream*)
         (tag (mxs-next-tag st)))
    (declare (type u32 tag))
    (setf (mxs-next-tag st) (wrap 32 (+ tag 1)))
    tag))

(defun mx-stream-note-clear (w h wmask)
  "Record a 3D CLEAR_SURFACE operation on queue 0."
  (declare (type u32 w h) (type u64 wmask))
  (let ((st *mx-stream*))
    (when (= (mxs-enabled st) 1)
      (mx-stream-prepare)
      (setf (mxs-rt-mask st) wmask)
      (let* ((w64 w) (h64 h)
             (pixels (let ((p (* w64 h64))) (declare (type u64 p)) (if (> p 0) p 1)))
             (bytes (* pixels 4)))
        (declare (type u64 w64 h64 pixels bytes))
        (sx-rec-clear (mxs-sx st) +mx-q-3d+ pixels bytes bytes wmask (mx-stream-next-tag)))))
  nil)

(defun mx-stream-note-draw (vcount rmask wmask)
  "Record a 3D draw on queue 0 with texture/VB read mask and RT write mask."
  (declare (type u32 vcount) (type u64 rmask wmask))
  (let ((st *mx-stream*))
    (when (= (mxs-enabled st) 1)
      (mx-stream-prepare)
      (when (/= wmask 0) (setf (mxs-rt-mask st) wmask))
      (let* ((items (if (> vcount 0) vcount 1))
             (bytes (* items 32)))
        (declare (type u64 items bytes))
        (sx-rec-draw (mxs-sx st) +mx-q-3d+ items bytes bytes rmask wmask (mx-stream-next-tag)))))
  nil)

(defun mx-stream-note-compute (grid-items rmask wmask)
  "Record a Compute QMD launch on queue 0."
  (declare (type u64 grid-items rmask wmask))
  (let ((st *mx-stream*))
    (when (= (mxs-enabled st) 1)
      (mx-stream-prepare)
      (let* ((items (if (> grid-items 0) grid-items 1))
             (bytes (* items 64)))
        (declare (type u64 items bytes))
        (sx-rec-tex-transcode (mxs-sx st) +mx-q-3d+ items bytes bytes 1 1
                              rmask wmask 0 (mx-stream-next-tag)))))
  nil)

(defun mx-stream-note-dma (src dst bytes swizzled)
  "Record a Copy Engine DMA copy (pitch or block-linear detile/swizzle) on async DMA queue 2."
  (declare (type u64 src dst bytes) (type u32 swizzled))
  (let ((st *mx-stream*))
    (when (and (= (mxs-enabled st) 1) (> bytes 0))
      (mx-stream-prepare)
      (let* ((sm (mx-stream-mem-of src))
             (dm (if (= swizzled 1) 1 (mx-stream-mem-of dst)))
             (rmask (mx-stream-res-bit src))
             (wmask (mx-stream-res-bit dst))
             (kib (ash (+ bytes 1023) -10))
             (items (if (> kib 0) kib 1))
             (splittable (if (or (= swizzled 1) (= sm 0) (= dm 0)) 1 0))
             (vram (if (or (= sm 1) (= dm 1)) bytes 0)))
        (declare (type u32 sm dm splittable) (type u64 rmask wmask kib items vram))
        (sx-rec-tex-transcode (mxs-sx st) +mx-q-dma+ items bytes vram sm dm
                              rmask wmask splittable (mx-stream-next-tag)))))
  nil)

(defun mx-stream-note-i2m (dst bytes is-blocklinear)
  "Record an Inline-to-Memory (I2M) host->GPU texture/buffer upload on async DMA queue 2."
  (declare (type u64 dst bytes) (type u32 is-blocklinear))
  (let ((st *mx-stream*))
    (when (and (= (mxs-enabled st) 1) (> bytes 0))
      (mx-stream-prepare)
      (let* ((dm (if (/= is-blocklinear 0) 1 (mx-stream-mem-of dst)))
             (wmask (mx-stream-res-bit dst))
             (kib (ash (+ bytes 1023) -10))
             (items (if (> kib 0) kib 1))
             (vram (if (= dm 1) bytes 0)))
        (declare (type u32 dm) (type u64 wmask kib items vram))
        (sx-rec-tex-transcode (mxs-sx st) +mx-q-dma+ items bytes vram 0 dm
                              0 wmask 1 (mx-stream-next-tag)))))
  nil)

(defun mx-stream-note-blit (src dst bytes)
  "Record a 2D engine blit on async DMA queue 2."
  (declare (type u64 src dst bytes))
  (mx-stream-note-dma src dst bytes 1))

(defun mx-stream-note-signal (queue sid val)
  "Record a monotonic host1x syncpoint increment or memory semaphore release on QUEUE."
  (declare (type u32 queue sid val))
  (let ((st *mx-stream*)
        (val64 val))
    (declare (type u64 val64))
    (when (= (mxs-enabled st) 1)
      (mx-stream-prepare)
      (sx-rec-sync-signal (mxs-sx st) queue sid val64 (mx-stream-next-tag))))
  nil)

(defun mx-stream-note-wait (queue sid val)
  "Record a monotonic host1x syncpoint wait or memory semaphore acquire on QUEUE."
  (declare (type u32 queue sid val))
  (let ((st *mx-stream*)
        (val64 val))
    (declare (type u64 val64))
    (when (= (mxs-enabled st) 1)
      (mx-stream-prepare)
      (sx-rec-sync-wait (mxs-sx st) queue sid val64 (mxs-rt-mask st) (mx-stream-next-tag))))
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mx-stream-verify ()
    "Independently verify nvgpu's last resolved live GPFIFO batch via core:sx-verify-live-plan."
    (let* ((st *mx-stream*)
           (prof (list :cpu-domain :cpu :gpu-domain :gpu
                       :cpu-busy-permille (mxs-cpu-busy-pm st)
                       :gpu-busy-permille (mxs-gpu-busy-pm st)
                       :vram-free-bytes (mxs-vram-free st))))
      (sx-verify-live-plan (mxs-sx st) prof)))
)
