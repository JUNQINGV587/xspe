;;;; stream.lisp - live RSX FIFO command-stream bridge into core:stream-exec / core:streamplan.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Maps real RSX FIFO operations executed by RSX-RUN (NV4097 draws/clears/backend-syncs,
;;;; NV406E channel semaphores, NV0039 DMA transfers, NV3089/NV308A blits/swizzled texture
;;;; uploads, and NV4097_WAIT_FOR_IDLE barriers) into the arch-neutral zero-allocation
;;;; Data-Oriented command-stream resolver (src/core/gfx/streamexec.lisp + streamplan.lisp).
;;;;
;;;; Queue mapping:
;;;;   Queue 0  NV4097 3D pipeline (clears, draws, BACK_END_WRITE / TEXTURE_READ semaphore releases)
;;;;   Queue 1  NV406E channel host/sync queue (channel semaphore acquire & release)
;;;;   Queue 2  NV0039 / NV3089 / NV308A async DMA & texture transcode/upload engine
;;;;
;;;; Memory space mapping:
;;;;   0  Main memory (XDR / host-visible, address < RSX-LOCAL-BASE)
;;;;   1  Local memory (GDDR3 / device VRAM, address >= RSX-LOCAL-BASE)
;;;;
;;;; All planning policy (syncpoint elision, signal coalescing, bubble hoisting, and
;;;; CPU/GPU/Pair-Split multiplexing) lives strictly in arch-neutral src/core/streamplan.lisp
;;;; and src/core/gfx/streamexec.lisp. This file records declarative RSX descriptors and
;;;; flushes batches at frame/FIFO boundaries with zero heap allocation (ctil C99-lowerable).

(in-package :isa.rsx)

(defun rsx-stream-reset (rsx)
  "Reset RSX's live stream-exec context, default cost table, and lifetime telemetry."
  (declare (type rsx rsx))
  (rsx-stream-ctx-reset (rsx-stream rsx))
  nil)

(defun rsx-stream-configure (rsx cpu-busy-pm gpu-busy-pm vram-free wide-stall-ns split-overhead)
  "Update live host domain temperatures and VRAM headroom for RSX stream multiplexing."
  (declare (type rsx rsx) (type u64 cpu-busy-pm gpu-busy-pm vram-free wide-stall-ns split-overhead))
  (let ((st (rsx-stream rsx)))
    (setf (rss-cpu-busy-pm st) cpu-busy-pm
          (rss-gpu-busy-pm st) gpu-busy-pm
          (rss-vram-free st) vram-free
          (rss-wide-stall-ns st) wide-stall-ns
          (rss-split-overhead st) split-overhead))
  nil)

(defun rsx-stream-res-bit (addr)
  "Map a guest physical/effective address into a 64-bit page-granular resource bitmask."
  (declare (type u64 addr))
  (if (= addr 0)
      0
      (let ((slot (logand (logxor (ash addr -12) (ash addr -20)) 63)))
        (declare (type u64 slot))
        (ash 1 slot))))

(defun rsx-stream-mem-of (rsx addr)
  "Return 1 for RSX local VRAM (>= local-base), 0 for XDR main memory."
  (declare (type rsx rsx) (type u64 addr))
  (if (and (/= addr 0) (>= addr (rsx-local-base rsx))) 1 0))

(defun rsx-stream-sync-id (rsx addr)
  "Map an RSX semaphore/label address into a monotonic syncpoint ID in 0..63."
  (declare (type rsx rsx) (type u32 addr))
  (let ((lbase (rsx-label-base rsx)))
    (declare (type u32 lbase))
    (if (and (/= lbase 0) (>= addr lbase) (< addr (+ lbase #x1000)))
        (logand (ash (- addr lbase) -4) 63)
        (logand (logxor (ash addr -4) (ash addr -12)) 63))))

(defun rsx-stream-rt-write-mask (rsx)
  "64-bit resource bitmask of currently bound RSX color and depth attachments."
  (declare (type rsx rsx))
  (let ((g (rsx-gfx rsx))
        (m 0))
    (declare (type u64 m))
    (dotimes (i 4)
      (let ((a (gfx-ref g attachment i address)))
        (declare (type u64 a))
        (when (/= a 0)
          (setq m (logior m (rsx-stream-res-bit a))))))
    (let ((za (gfx-ref g depth-attachment address)))
      (declare (type u64 za))
      (when (/= za 0)
        (setq m (logior m (rsx-stream-res-bit za)))))
    m))

(defun rsx-stream-draw-read-mask (rsx)
  "64-bit resource bitmask of enabled textures, vertex buffers, and index buffer."
  (declare (type rsx rsx))
  (let ((g (rsx-gfx rsx))
        (m 0))
    (declare (type u64 m))
    (dotimes (u 16)
      (when (= (gfx-ref g texture u enable) 1)
        (setq m (logior m (rsx-stream-res-bit (gfx-ref g texture u address))))))
    (dotimes (a 16)
      (when (= (gfx-ref g vertex-attribute a enable) 1)
        (setq m (logior m (rsx-stream-res-bit (gfx-ref g vertex-buffer a address))))))
    (let ((ia (gfx-ref g index address)))
      (declare (type u64 ia))
      (when (/= ia 0)
        (setq m (logior m (rsx-stream-res-bit ia)))))
    m))

(defun rsx-stream-flush (rsx)
  "Resolve the currently buffered RSX command stream through core:sx-plan-stream
   (elide syncs, coalesce signals, hoist independent bubbles, multiplex CPU/GPU/Split)
   and accumulate lifetime telemetry. Keeps the resolved stream-exec snapshot intact
   until the next recorded command lazily starts a fresh batch. Returns live command count."
  (declare (type rsx rsx))
  (let* ((st (rsx-stream rsx))
         (sx (rss-sx st)))
    (when (or (= (rss-enabled st) 0) (= (sxe-count sx) 0) (= (rss-flushed st) 1))
      (return-from rsx-stream-flush (sxe-live-count sx)))
    (when (= (pprt-ndomains (rss-tbl st)) 0)
      (rsx-stream-init-table (rss-tbl st) 2500 12))
    (let ((live (sx-plan-stream sx (rss-tbl st) 0 1
                                (rss-cpu-busy-pm st) (rss-gpu-busy-pm st)
                                (rss-vram-free st) (rss-wide-stall-ns st)
                                (rss-split-overhead st))))
      (declare (type u32 live))
      (setf (rss-flushed st) 1
            (rss-batches st) (wrap 32 (+ (rss-batches st) 1))
            (rss-cmds-in st) (wrap 32 (+ (rss-cmds-in st) (sxe-count sx)))
            (rss-cmds-live st) (wrap 32 (+ (rss-cmds-live st) live))
            (rss-elided-syncs st) (wrap 32 (+ (rss-elided-syncs st) (sxe-stat-elided sx)))
            (rss-coalesced-syncs st) (wrap 32 (+ (rss-coalesced-syncs st) (sxe-stat-coalesced sx)))
            (rss-hoisted-bubbles st) (wrap 32 (+ (rss-hoisted-bubbles st) (sxe-stat-hoisted sx)))
            (rss-cpu-dispatches st) (wrap 32 (+ (rss-cpu-dispatches st) (sxe-stat-cpu sx)))
            (rss-gpu-dispatches st) (wrap 32 (+ (rss-gpu-dispatches st) (sxe-stat-gpu sx)))
            (rss-split-dispatches st) (wrap 32 (+ (rss-split-dispatches st) (sxe-stat-split sx)))
            (rss-cpu-items st) (pp-rt-sat-add (rss-cpu-items st) (sxe-stat-cpu-items sx))
            (rss-gpu-items st) (pp-rt-sat-add (rss-gpu-items st) (sxe-stat-gpu-items sx))
            (rss-saved-cost-ns st) (pp-rt-sat-add (rss-saved-cost-ns st) (sxe-stat-saved-cost sx)))
      live)))

(defun rsx-stream-prepare (rsx)
  "Ensure SX has room for a new command, lazily resetting after a previous flush or
   auto-flushing when the batch hits +SX-MAX-CMDS+."
  (declare (type rsx rsx))
  (let* ((st (rsx-stream rsx))
         (sx (rss-sx st)))
    (when (= (rss-flushed st) 1)
      (sx-reset sx)
      (setf (rss-flushed st) 0))
    (when (>= (sxe-count sx) +sx-max-cmds+)
      (rsx-stream-flush rsx)
      (sx-reset sx)
      (setf (rss-flushed st) 0)))
  nil)

(defun rsx-stream-next-tag (rsx)
  (declare (type rsx rsx))
  (let* ((st (rsx-stream rsx))
         (tag (rss-next-tag st)))
    (declare (type u32 tag))
    (setf (rss-next-tag st) (wrap 32 (+ tag 1)))
    tag))

(defun rsx-stream-note-clear (rsx w h bpp)
  "Record an NV4097_CLEAR_SURFACE operation on the 3D queue."
  (declare (type rsx rsx) (type u32 w h bpp))
  (let ((st (rsx-stream rsx)))
    (when (= (rss-enabled st) 1)
      (rsx-stream-prepare rsx)
      (let* ((w64 w) (h64 h) (b64 (if (> bpp 0) bpp 1))
             (pixels (let ((p (* w64 h64))) (declare (type u64 p)) (if (> p 0) p 1)))
             (bytes (* pixels b64))
             (wmask (rsx-stream-rt-write-mask rsx)))
        (declare (type u64 w64 h64 b64 pixels bytes wmask))
        (sx-rec-clear (rss-sx st) +rsx-q-3d+ pixels bytes bytes wmask (rsx-stream-next-tag rsx)))))
  nil)

(defun rsx-stream-note-draw (rsx vcount)
  "Record an NV4097 3D draw on the 3D queue with texture/VB read masks and RT write masks."
  (declare (type rsx rsx) (type u32 vcount))
  (let ((st (rsx-stream rsx)))
    (when (= (rss-enabled st) 1)
      (rsx-stream-prepare rsx)
      (let* ((items (if (> vcount 0) vcount 1))
             (bytes (* items 32))
             (rmask (rsx-stream-draw-read-mask rsx))
             (wmask (rsx-stream-rt-write-mask rsx)))
        (declare (type u64 items bytes rmask wmask))
        (sx-rec-draw (rss-sx st) +rsx-q-3d+ items bytes bytes rmask wmask (rsx-stream-next-tag rsx)))))
  nil)

(defun rsx-stream-note-xfer (rsx src dst bytes)
  "Record an NV0039 memory-to-memory DMA transfer on the async DMA queue.
   Cross-memory or main-memory transfers are marked splittable across host CPU and GPU."
  (declare (type rsx rsx) (type u32 src dst) (type u64 bytes))
  (let ((st (rsx-stream rsx)))
    (when (and (= (rss-enabled st) 1) (> bytes 0))
      (rsx-stream-prepare rsx)
      (let* ((src64 src) (dst64 dst)
             (sm (rsx-stream-mem-of rsx src64))
             (dm (rsx-stream-mem-of rsx dst64))
             (rmask (rsx-stream-res-bit src64))
             (wmask (rsx-stream-res-bit dst64))
             (kib (ash (+ bytes 1023) -10))
             (items (if (> kib 0) kib 1))
             (splittable (if (or (= sm 0) (= dm 0)) 1 0))
             (vram (if (or (= sm 1) (= dm 1)) bytes 0)))
        (declare (type u32 sm dm splittable) (type u64 src64 dst64 rmask wmask kib items vram))
        (sx-rec-tex-transcode (rss-sx st) +rsx-q-dma+ items bytes vram sm dm
                              rmask wmask splittable (rsx-stream-next-tag rsx)))))
  nil)

(defun rsx-stream-note-blit (rsx src dst w h bpp swizzled)
  "Record an NV3089/NV308A 2D image blit or Morton-swizzled texture upload on the async DMA queue."
  (declare (type rsx rsx) (type u32 src dst w h bpp swizzled))
  (let ((st (rsx-stream rsx)))
    (when (and (= (rss-enabled st) 1) (> w 0) (> h 0))
      (rsx-stream-prepare rsx)
      (let* ((src64 src) (dst64 dst) (w64 w) (h64 h) (b64 (if (> bpp 0) bpp 1))
             (sm (rsx-stream-mem-of rsx src64))
             (dm (rsx-stream-mem-of rsx dst64))
             (bytes (* (* w64 h64) b64))
             (kib (ash (+ bytes 1023) -10))
             (items (if (> kib 0) kib 1))
             (rmask (rsx-stream-res-bit src64))
             (wmask (rsx-stream-res-bit dst64))
             (splittable (if (or (= swizzled 1) (= sm 0) (= dm 0)) 1 0)))
        (declare (type u32 sm dm splittable) (type u64 src64 dst64 w64 h64 b64 bytes kib items rmask wmask))
        (sx-rec-tex-transcode (rss-sx st) +rsx-q-dma+ items bytes bytes sm dm
                              rmask wmask splittable (rsx-stream-next-tag rsx)))))
  nil)

(defun rsx-stream-note-signal (rsx queue addr val)
  "Record a monotonic RSX semaphore release on QUEUE."
  (declare (type rsx rsx) (type u32 queue addr val))
  (let ((st (rsx-stream rsx))
        (val64 val))
    (declare (type u64 val64))
    (when (= (rss-enabled st) 1)
      (rsx-stream-prepare rsx)
      (sx-rec-sync-signal (rss-sx st) queue (rsx-stream-sync-id rsx addr) val64
                          (rsx-stream-next-tag rsx))))
  nil)

(defun rsx-stream-note-wait (rsx queue addr val)
  "Record a monotonic RSX semaphore acquire on QUEUE, guarding active render-target reads."
  (declare (type rsx rsx) (type u32 queue addr val))
  (let ((st (rsx-stream rsx))
        (val64 val))
    (declare (type u64 val64))
    (when (= (rss-enabled st) 1)
      (rsx-stream-prepare rsx)
      (sx-rec-sync-wait (rss-sx st) queue (rsx-stream-sync-id rsx addr) val64
                        (rsx-stream-rt-write-mask rsx) (rsx-stream-next-tag rsx))))
  nil)

(defun rsx-stream-note-idle (rsx)
  "Record an NV4097_WAIT_FOR_IDLE wide-system pipeline stall barrier."
  (declare (type rsx rsx))
  (let ((st (rsx-stream rsx)))
    (when (= (rss-enabled st) 1)
      (rsx-stream-prepare rsx)
      (sx-rec-cmd (rss-sx st) +sx-cmd-copy+ +pp-op-copy+ +rsx-q-3d+ 1 0 0 1 1
                  0 0 0 0 +sx-flag-wide-stall+ (rsx-stream-next-tag rsx))))
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rsx-stream-verify (rsx)
    "Independently verify RSX's last resolved live command-stream batch via core:sx-verify-live-plan."
    (let* ((st (rsx-stream rsx))
           (prof (list :cpu-domain :cpu :gpu-domain :gpu
                       :cpu-busy-permille (rss-cpu-busy-pm st)
                       :gpu-busy-permille (rss-gpu-busy-pm st)
                       :vram-free-bytes (rss-vram-free st))))
      (sx-verify-live-plan (rss-sx st) prof)))
)
