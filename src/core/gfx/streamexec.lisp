;;;; streamexec.lisp - zero-allocation Data-Oriented GFX command-stream execution bridge over streamplan.lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Connects guest graphics/compute command streams (draws, clears, texture transcodes,
;;;; copies, and monotonic cross-queue syncpoint signals/waits) directly to the arch-neutral
;;;; command-stream resolver (src/core/streamplan.lisp) in zero-allocation static-subset Lisp
;;;; lowered straight to native C99 by ctil.
;;;;
;;;; Three live runtime passes run over a flat SoA command batch (+SX-MAX-CMDS+ = 128):
;;;;   1. SX-PASS-ELIDE-SYNCS: coalesces superseded back-to-back producer signals and elides
;;;;      redundant same-queue or already-dominated monotonic waits via SP-RT-SYNC-TABLE.
;;;;   2. SX-PASS-HOIST-BUBBLES: computes per-syncpoint producer-guarded resource bitsets and
;;;;      hoists independent non-sync commands (such as texture transcodes or async copies)
;;;;      ahead of cross-queue sync waits to hide stall bubbles while preserving all
;;;;      RAW/WAR/WAW hazards, producer-guarded wait fences, and same-queue order.
;;;;   3. SX-PASS-MULTIPLEX: invokes SP-RT-CHOOSE for each active command against a runtime-
;;;;      probed PP-RT-TABLE, live CPU/GPU busy permille, wide-system stall penalty, and
;;;;      live remaining VRAM headroom (spilling or pair-splitting automatically as VRAM
;;;;      fills), accumulating exact dispatch and cost-savings telemetry.
;;;;
;;;; Also provides SX-STREAM->STREAMPLAN-OPS and SX-RESULT->STREAMPLAN-PLAN so any live
;;;; runtime batch can be independently checked by STREAMPLAN-VERIFY.

(in-package :core)

;;; ============================================================================
;;; Part 1: Static-subset constants & zero-allocation SoA stream state (C99)
;;; ============================================================================

(defconstant +sx-max-cmds+          128 "Maximum commands in one live stream batch.")
(defconstant +sx-cmd-none+          0   "Empty/unused command slot.")
(defconstant +sx-cmd-draw+          1   "Graphics draw command.")
(defconstant +sx-cmd-clear+         2   "Render-target clear command.")
(defconstant +sx-cmd-tex-transcode+ 3   "Texture upload / format transcode command.")
(defconstant +sx-cmd-copy+          4   "Buffer or image DMA copy command.")
(defconstant +sx-cmd-sync-signal+   5   "Monotonic syncpoint/semaphore signal.")
(defconstant +sx-cmd-sync-wait+     6   "Monotonic syncpoint/semaphore wait.")

(defconstant +sx-flag-splittable+   1   "Command items may be pair-split across CPU+GPU.")
(defconstant +sx-flag-wide-stall+   2   "Command imposes a wide-system stall barrier.")
(defconstant +sx-flag-elided+       4   "Wait elided as same-queue or monotonically dominated.")
(defconstant +sx-flag-coalesced+    8   "Signal coalesced into a later dominating signal.")
(defconstant +sx-flag-hoisted+      16  "Command hoisted ahead of a cross-queue wait bubble.")

(defstruct (stream-exec (:conc-name sxe-))
  "Zero-allocation Data-Oriented command-stream batch, scheduler, and multiplexer."
  (count           0 :type u32)
  (live-count      0 :type u32)
  ;; Recorded command SoA (0..count-1)
  (cmd-kind        (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-op          (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-queue       (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-flags       (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-items       (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (cmd-bytes       (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (cmd-vram        (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (cmd-src-mem     (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-dst-mem     (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-read-mask   (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (cmd-write-mask  (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (cmd-sync-id     (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (cmd-sync-val    (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (cmd-tag         (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  ;; Resolved schedule order & multiplexing placements
  (order           (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (pick-mode       (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (pick-dom-a      (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (pick-dom-b      (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (pick-items-a    (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (pick-items-b    (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (pick-vram       (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (pick-cost       (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (pick-base-cost  (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  ;; Scratch bitsets for producer-guarded syncpoint dataflow
  (q-write-mask    (make-array 8   :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (8)))
  (sync-guard-mask (make-array 64  :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (64)))
  ;; Embedded zero-allocation streamplan runtime helpers
  (sync-tbl        (make-sp-rt-sync-table) :type sp-rt-sync-table)
  (dec             (make-sp-rt-decision)   :type sp-rt-decision)
  ;; Live batch telemetry
  (stat-elided     0 :type u32)
  (stat-coalesced  0 :type u32)
  (stat-hoisted    0 :type u32)
  (stat-cpu        0 :type u32)
  (stat-gpu        0 :type u32)
  (stat-split      0 :type u32)
  (stat-cpu-items  0 :type u64)
  (stat-gpu-items  0 :type u64)
  (stat-vram-used  0 :type u64)
  (stat-vram-rem   0 :type u64)
  (stat-total-cost 0 :type u64)
  (stat-saved-cost 0 :type u64))

(defun sx-reset (sx)
  "Reset a STREAM-EXEC batch for a new frame or command submission."
  (declare (type stream-exec sx))
  (setf (sxe-count sx) 0
        (sxe-live-count sx) 0
        (sxe-stat-elided sx) 0
        (sxe-stat-coalesced sx) 0
        (sxe-stat-hoisted sx) 0
        (sxe-stat-cpu sx) 0
        (sxe-stat-gpu sx) 0
        (sxe-stat-split sx) 0
        (sxe-stat-cpu-items sx) 0
        (sxe-stat-gpu-items sx) 0
        (sxe-stat-vram-used sx) 0
        (sxe-stat-vram-rem sx) 0
        (sxe-stat-total-cost sx) 0
        (sxe-stat-saved-cost sx) 0)
  (dotimes (i +sp-max-queues+)
    (setf (aref (sxe-q-write-mask sx) i) 0))
  (dotimes (i +sp-max-syncs+)
    (setf (aref (sxe-sync-guard-mask sx) i) 0))
  (sp-rt-sync-reset (sxe-sync-tbl sx))
  nil)

(defun sx-rec-cmd (sx kind op-kind queue items bytes vram src-mem dst-mem
                   read-mask write-mask sync-id sync-val flags tag)
  "Append one command to SX. Returns command index (0..127) or #xFFFFFFFF if batch is full."
  (declare (type stream-exec sx)
           (type u32 kind op-kind queue src-mem dst-mem sync-id flags tag)
           (type u64 items bytes vram read-mask write-mask sync-val))
  (let ((idx (sxe-count sx)))
    (declare (type u32 idx))
    (when (>= idx +sx-max-cmds+)
      (return-from sx-rec-cmd #xFFFFFFFF))
    (setf (aref (sxe-cmd-kind sx) idx) kind
          (aref (sxe-cmd-op sx) idx) op-kind
          (aref (sxe-cmd-queue sx) idx) queue
          (aref (sxe-cmd-flags sx) idx) flags
          (aref (sxe-cmd-items sx) idx) items
          (aref (sxe-cmd-bytes sx) idx) bytes
          (aref (sxe-cmd-vram sx) idx) vram
          (aref (sxe-cmd-src-mem sx) idx) src-mem
          (aref (sxe-cmd-dst-mem sx) idx) dst-mem
          (aref (sxe-cmd-read-mask sx) idx) read-mask
          (aref (sxe-cmd-write-mask sx) idx) write-mask
          (aref (sxe-cmd-sync-id sx) idx) sync-id
          (aref (sxe-cmd-sync-val sx) idx) sync-val
          (aref (sxe-cmd-tag sx) idx) tag
          (aref (sxe-pick-mode sx) idx) 0
          (aref (sxe-pick-dom-a sx) idx) 0
          (aref (sxe-pick-dom-b sx) idx) 0
          (aref (sxe-pick-items-a sx) idx) 0
          (aref (sxe-pick-items-b sx) idx) 0
          (aref (sxe-pick-vram sx) idx) 0
          (aref (sxe-pick-cost sx) idx) 0
          (aref (sxe-pick-base-cost sx) idx) 0
          (sxe-count sx) (+ idx 1))
    idx))

(defun sx-rec-draw (sx queue items bytes vram read-mask write-mask tag)
  "Record a graphics draw command."
  (declare (type stream-exec sx) (type u32 queue tag)
           (type u64 items bytes vram read-mask write-mask))
  (sx-rec-cmd sx +sx-cmd-draw+ +pp-op-draw+ queue items bytes vram 1 1
              read-mask write-mask 0 0 0 tag))

(defun sx-rec-clear (sx queue items bytes vram write-mask tag)
  "Record a render-target clear command."
  (declare (type stream-exec sx) (type u32 queue tag)
           (type u64 items bytes vram write-mask))
  (sx-rec-cmd sx +sx-cmd-clear+ +pp-op-clear+ queue items bytes vram 1 1
              0 write-mask 0 0 0 tag))

(defun sx-rec-tex-transcode (sx queue items bytes vram src-mem dst-mem
                             read-mask write-mask splittable tag)
  "Record a texture upload / format transcode command."
  (declare (type stream-exec sx) (type u32 queue src-mem dst-mem splittable tag)
           (type u64 items bytes vram read-mask write-mask))
  (sx-rec-cmd sx +sx-cmd-tex-transcode+ +pp-op-dispatch+ queue items bytes vram src-mem dst-mem
              read-mask write-mask 0 0 (if (/= splittable 0) +sx-flag-splittable+ 0) tag))

(defun sx-rec-copy (sx queue items bytes vram src-mem dst-mem
                    read-mask write-mask splittable tag)
  "Record a buffer/image DMA copy command."
  (declare (type stream-exec sx) (type u32 queue src-mem dst-mem splittable tag)
           (type u64 items bytes vram read-mask write-mask))
  (sx-rec-cmd sx +sx-cmd-copy+ +pp-op-copy+ queue items bytes vram src-mem dst-mem
              read-mask write-mask 0 0 (if (/= splittable 0) +sx-flag-splittable+ 0) tag))

(defun sx-rec-sync-signal (sx queue sync-id sync-val tag)
  "Record a monotonic syncpoint/semaphore signal on QUEUE."
  (declare (type stream-exec sx) (type u32 queue sync-id tag) (type u64 sync-val))
  (sx-rec-cmd sx +sx-cmd-sync-signal+ 0 queue 0 0 0 0 0 0 0 sync-id sync-val 0 tag))

(defun sx-rec-sync-wait (sx queue sync-id sync-val read-mask tag)
  "Record a monotonic syncpoint/semaphore wait on QUEUE."
  (declare (type stream-exec sx) (type u32 queue sync-id tag) (type u64 sync-val read-mask))
  (sx-rec-cmd sx +sx-cmd-sync-wait+ 0 queue 0 0 0 0 0 read-mask 0 sync-id sync-val 0 tag))

(defun sx-cmd-sync-p (kind)
  (declare (type u32 kind))
  (if (or (= kind +sx-cmd-sync-signal+) (= kind +sx-cmd-sync-wait+)) 1 0))

(defun sx-cmds-conflict-p (sx a b)
  "Return 1 when commands A and B have a RAW/WAR/WAW resource conflict, share a sync-id,
   or either imposes a wide-system stall barrier."
  (declare (type stream-exec sx) (type u32 a b))
  (let* ((ra (aref (sxe-cmd-read-mask sx) a))
         (wa (aref (sxe-cmd-write-mask sx) a))
         (rb (aref (sxe-cmd-read-mask sx) b))
         (wb (aref (sxe-cmd-write-mask sx) b))
         (fa (aref (sxe-cmd-flags sx) a))
         (fb (aref (sxe-cmd-flags sx) b))
         (ka (aref (sxe-cmd-kind sx) a))
         (kb (aref (sxe-cmd-kind sx) b)))
    (declare (type u64 ra wa rb wb) (type u32 fa fb ka kb))
    (if (or (/= (logand wa rb) 0)
            (/= (logand ra wb) 0)
            (/= (logand wa wb) 0)
            (/= (logand fa +sx-flag-wide-stall+) 0)
            (/= (logand fb +sx-flag-wide-stall+) 0)
            (and (= (sx-cmd-sync-p ka) 1)
                 (= (sx-cmd-sync-p kb) 1)
                 (= (aref (sxe-cmd-sync-id sx) a) (aref (sxe-cmd-sync-id sx) b))))
        1 0)))

(defun sx-wait-blocks-cmd-p (sx widx cidx)
  "Return 1 when sync-wait WIDX guards any resource read or written by CIDX."
  (declare (type stream-exec sx) (type u32 widx cidx))
  (let ((sid (aref (sxe-cmd-sync-id sx) widx)))
    (declare (type u32 sid))
    (if (>= sid +sp-max-syncs+)
        1
        (let ((gmask (aref (sxe-sync-guard-mask sx) sid))
              (cr (aref (sxe-cmd-read-mask sx) cidx))
              (cw (aref (sxe-cmd-write-mask sx) cidx)))
          (declare (type u64 gmask cr cw))
          (if (or (/= (logand gmask cr) 0) (/= (logand gmask cw) 0)) 1 0)))))

(defun sx-pass-elide-syncs (sx)
  "Pass 1: Coalesce superseded back-to-back signals and elide redundant same-queue or
   monotonically dominated waits using SP-RT-SYNC-TABLE. Populates ORDER[0..live-count-1]."
  (declare (type stream-exec sx))
  (let* ((n (sxe-count sx))
         (kinds (sxe-cmd-kind sx))
         (queues (sxe-cmd-queue sx))
         (sids (sxe-cmd-sync-id sx))
         (svals (sxe-cmd-sync-val sx))
         (flags (sxe-cmd-flags sx))
         (order (sxe-order sx))
         (st (sxe-sync-tbl sx))
         (live 0)
         (elided 0)
         (coalesced 0))
    (declare (type u32 n live elided coalesced))
    (sp-rt-sync-reset st)
    ;; Step 1a: Lookahead signal coalescing when no intervening wait observes the earlier threshold
    (dotimes (i n)
      (when (= (aref kinds i) +sx-cmd-sync-signal+)
        (let ((sid (aref sids i))
              (val (aref svals i))
              (q   (aref queues i))
              (done 0))
          (declare (type u32 sid q done) (type u64 val))
          (loop for j from (+ i 1) below n
                while (= done 0)
                do (let ((kj (aref kinds j)))
                     (declare (type u32 kj))
                     (cond
                       ((and (= kj +sx-cmd-sync-wait+) (= (aref sids j) sid))
                        (setq done 1))
                       ((and (= kj +sx-cmd-sync-signal+)
                             (= (aref sids j) sid)
                             (= (aref queues j) q)
                             (>= (aref svals j) val))
                        (setf (aref flags i) (logior (aref flags i) +sx-flag-coalesced+))
                        (setq coalesced (+ coalesced 1)
                              done 1))))))))
    ;; Step 1b: Monotonic syncpoint elision via SP-RT-SYNC-TABLE
    (dotimes (i n)
      (when (= (logand (aref flags i) +sx-flag-coalesced+) 0)
        (let ((k (aref kinds i))
              (q (aref queues i))
              (sid (aref sids i))
              (val (aref svals i)))
          (declare (type u32 k q sid) (type u64 val))
          (cond
            ((= k +sx-cmd-sync-signal+)
             (if (= (sp-rt-sync-signal st q sid val) 1)
                 (progn
                   (setf (aref order live) i)
                   (setq live (+ live 1)))
                 (progn
                   (setf (aref flags i) (logior (aref flags i) +sx-flag-coalesced+))
                   (setq coalesced (+ coalesced 1)))))
            ((= k +sx-cmd-sync-wait+)
             (if (= (sp-rt-sync-wait-needed-p st q sid val) 1)
                 (progn
                   (setf (aref order live) i)
                   (setq live (+ live 1)))
                 (progn
                   (setf (aref flags i) (logior (aref flags i) +sx-flag-elided+))
                   (setq elided (+ elided 1)))))
            (t
             (setf (aref order live) i)
             (setq live (+ live 1)))))))
    (setf (sxe-live-count sx) live
          (sxe-stat-elided sx) elided
          (sxe-stat-coalesced sx) coalesced)
    live))

(defun sx-pass-hoist-bubbles (sx)
  "Pass 2: Compute producer-guarded syncpoint resource masks and hoist independent non-sync
   commands ahead of live cross-queue sync waits to fill stall bubbles."
  (declare (type stream-exec sx))
  (let* ((live (sxe-live-count sx))
         (order (sxe-order sx))
         (kinds (sxe-cmd-kind sx))
         (queues (sxe-cmd-queue sx))
         (flags (sxe-cmd-flags sx))
         (sids (sxe-cmd-sync-id sx))
         (rmasks (sxe-cmd-read-mask sx))
         (wmasks (sxe-cmd-write-mask sx))
         (qw (sxe-q-write-mask sx))
         (sg (sxe-sync-guard-mask sx))
         (hoisted 0)
         (changed 1))
    (declare (type u32 live hoisted changed))
    ;; Build producer-guarded resource bitsets over original recorded stream
    (dotimes (q +sp-max-queues+) (setf (aref qw q) 0))
    (dotimes (s +sp-max-syncs+) (setf (aref sg s) 0))
    (dotimes (idx (sxe-count sx))
      (let ((k (aref kinds idx))
            (q (aref queues idx))
            (sid (aref sids idx)))
        (declare (type u32 k q sid))
        (cond
          ((= k +sx-cmd-sync-signal+)
           (when (and (< q +sp-max-queues+) (< sid +sp-max-syncs+))
             (setf (aref sg sid) (logior (aref sg sid) (aref qw q)))))
          ((= k +sx-cmd-sync-wait+)
           (when (< sid +sp-max-syncs+)
             (setf (aref sg sid) (logior (aref sg sid) (aref rmasks idx) (aref wmasks idx)))))
          (t
           (when (< q +sp-max-queues+)
             (setf (aref qw q) (logior (aref qw q) (aref wmasks idx))))))))
    ;; Fixed-point bubble hoisting over ORDER[0..live-1]
    (loop while (/= changed 0) do
      (setq changed 0)
      (let ((i 0))
        (declare (type u32 i))
        (loop while (and (< i live) (= changed 0)) do
          (let ((widx (aref order i)))
            (declare (type u32 widx))
            (when (= (aref kinds widx) +sx-cmd-sync-wait+)
              (let ((j (+ i 1)))
                (declare (type u32 j))
                (loop while (and (< j live) (= changed 0)) do
                  (let* ((cidx (aref order j))
                         (ck (aref kinds cidx))
                         (cf (aref flags cidx)))
                    (declare (type u32 cidx ck cf))
                    (when (and (= (sx-cmd-sync-p ck) 0)
                               (= (logand cf +sx-flag-wide-stall+) 0)
                               (= (logand cf +sx-flag-hoisted+) 0)
                               (= (sx-wait-blocks-cmd-p sx widx cidx) 0))
                      (let ((ok 1)
                            (k i))
                        (declare (type u32 ok k))
                        (loop while (and (< k j) (= ok 1)) do
                          (let ((midx (aref order k)))
                            (declare (type u32 midx))
                            (when (or (= (sx-cmds-conflict-p sx midx cidx) 1)
                                      (and (= (aref kinds midx) +sx-cmd-sync-wait+)
                                           (= (sx-wait-blocks-cmd-p sx midx cidx) 1))
                                      (and (= (aref queues midx) (aref queues cidx))
                                           (/= (aref kinds midx) +sx-cmd-sync-wait+)))
                              (setq ok 0)))
                          (setq k (+ k 1)))
                        (when (= ok 1)
                          ;; Shift order[i..j-1] right by 1 and place cidx at order[i]
                          (let ((m j))
                            (declare (type u32 m))
                            (loop while (> m i) do
                              (setf (aref order m) (aref order (- m 1)))
                              (setq m (- m 1))))
                          (setf (aref order i) cidx
                                (aref flags cidx) (logior cf +sx-flag-hoisted+))
                          (setq hoisted (+ hoisted 1)
                                changed 1)))))
                  (setq j (+ j 1))))))
          (setq i (+ i 1)))))
    (setf (sxe-stat-hoisted sx) hoisted)
    hoisted))

(defun sx-pass-multiplex (sx tbl cpu-dom gpu-dom cpu-busy-pm gpu-busy-pm
                          vram-free wide-stall-ns split-overhead)
  "Pass 3: Multiplex every active non-sync command across CPU, GPU, or concurrent Pair-Split
   using SP-RT-CHOOSE, live domain temperatures, and cumulative VRAM headroom."
  (declare (type stream-exec sx) (type pp-rt-table tbl)
           (type u32 cpu-dom gpu-dom)
           (type u64 cpu-busy-pm gpu-busy-pm vram-free wide-stall-ns split-overhead))
  (let* ((live (sxe-live-count sx))
         (order (sxe-order sx))
         (kinds (sxe-cmd-kind sx))
         (ops (sxe-cmd-op sx))
         (flags (sxe-cmd-flags sx))
         (items-arr (sxe-cmd-items sx))
         (bytes-arr (sxe-cmd-bytes sx))
         (vram-arr (sxe-cmd-vram sx))
         (smem-arr (sxe-cmd-src-mem sx))
         (dmem-arr (sxe-cmd-dst-mem sx))
         (dec (sxe-dec sx))
         (vram-rem vram-free)
         (vram-used 0)
         (n-cpu 0) (n-gpu 0) (n-split 0)
         (cpu-items 0) (gpu-items 0)
         (tot-cost 0) (saved-cost 0))
    (declare (type u32 live n-cpu n-gpu n-split)
             (type u64 vram-rem vram-used cpu-items gpu-items tot-cost saved-cost))
    (dotimes (pos live)
      (let* ((idx (aref order pos))
             (k (aref kinds idx)))
        (declare (type u32 idx k))
        (when (= (sx-cmd-sync-p k) 0)
          (let* ((it (aref items-arr idx))
                 (by (aref bytes-arr idx))
                 (vr (aref vram-arr idx))
                 (sm (aref smem-arr idx))
                 (dm (aref dmem-arr idx))
                 (spl (if (/= (logand (aref flags idx) +sx-flag-splittable+) 0) 1 0))
                 (mode (sp-rt-choose tbl (aref ops idx) it by vr sm dm
                                     cpu-dom gpu-dom cpu-busy-pm gpu-busy-pm vram-rem
                                     wide-stall-ns spl split-overhead dec))
                 (ia (sp-rt-decision-items-a dec))
                 (ib (sp-rt-decision-items-b dec))
                 (cost (sp-rt-decision-cost dec))
                 (ca (sp-rt-decision-cost-a dec))
                 (cb (sp-rt-decision-cost-b dec))
                 (base (if (< ca cb) ca cb))
                 (used-vr (cond ((= mode +sp-pick-gpu+) vr)
                                ((and (= mode +sp-pick-split+) (> it 0))
                                 (floor (pp-rt-sat-mul vr ib) it))
                                (t 0))))
            (declare (type u32 spl mode)
                     (type u64 it by vr ia ib cost ca cb base used-vr))
            (setf (aref (sxe-pick-mode sx) idx) mode
                  (aref (sxe-pick-dom-a sx) idx) (sp-rt-decision-dom-a dec)
                  (aref (sxe-pick-dom-b sx) idx) (sp-rt-decision-dom-b dec)
                  (aref (sxe-pick-items-a sx) idx) ia
                  (aref (sxe-pick-items-b sx) idx) ib
                  (aref (sxe-pick-vram sx) idx) used-vr
                  (aref (sxe-pick-cost sx) idx) cost
                  (aref (sxe-pick-base-cost sx) idx) base)
            (when (<= used-vr vram-rem)
              (setq vram-rem (- vram-rem used-vr)))
            (setq vram-used (pp-rt-sat-add vram-used used-vr)
                  tot-cost (pp-rt-sat-add tot-cost cost))
            (when (and (< base +sp-inf+) (> base cost))
              (setq saved-cost (pp-rt-sat-add saved-cost (- base cost))))
            (cond ((= mode +sp-pick-cpu+)
                   (setq n-cpu (+ n-cpu 1) cpu-items (pp-rt-sat-add cpu-items ia)))
                  ((= mode +sp-pick-gpu+)
                   (setq n-gpu (+ n-gpu 1) gpu-items (pp-rt-sat-add gpu-items ia)))
                  ((= mode +sp-pick-split+)
                   (setq n-split (+ n-split 1)
                         cpu-items (pp-rt-sat-add cpu-items ia)
                         gpu-items (pp-rt-sat-add gpu-items ib))))))))
    (setf (sxe-stat-cpu sx) n-cpu
          (sxe-stat-gpu sx) n-gpu
          (sxe-stat-split sx) n-split
          (sxe-stat-cpu-items sx) cpu-items
          (sxe-stat-gpu-items sx) gpu-items
          (sxe-stat-vram-used sx) vram-used
          (sxe-stat-vram-rem sx) vram-rem
          (sxe-stat-total-cost sx) tot-cost
          (sxe-stat-saved-cost sx) saved-cost)
    tot-cost))

(defun sx-plan-stream (sx tbl cpu-dom gpu-dom cpu-busy-pm gpu-busy-pm
                       vram-free wide-stall-ns split-overhead)
  "Run the complete 3-pass live command-stream pipeline: syncpoint elision + coalescing,
   stall-prevention bubble hoisting, and VRAM/temperature-aware CPU/GPU multiplexing.
   Returns live command count."
  (declare (type stream-exec sx) (type pp-rt-table tbl)
           (type u32 cpu-dom gpu-dom)
           (type u64 cpu-busy-pm gpu-busy-pm vram-free wide-stall-ns split-overhead))
  (sx-pass-elide-syncs sx)
  (sx-pass-hoist-bubbles sx)
  (sx-pass-multiplex sx tbl cpu-dom gpu-dom cpu-busy-pm gpu-busy-pm
                     vram-free wide-stall-ns split-overhead)
  (sxe-live-count sx))

;;; ============================================================================
;;; Part 2: AOT Streamplan Bridge & Independent Formal Verification
;;; ============================================================================

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun sx-mask->res-list (mask)
    "Expand 64-bit resource mask into list of resource slot indices."
    (let ((out nil))
      (dotimes (b 64 (nreverse out))
        (when (logbitp b mask)
          (push b out)))))

  (defun sx-op-code->kw (kind op-code)
    (cond ((= kind +sx-cmd-sync-signal+) :sync-signal)
          ((= kind +sx-cmd-sync-wait+)   :sync-wait)
          ((= op-code +pp-op-draw+)      :draw)
          ((= op-code +pp-op-clear+)     :clear)
          ((= op-code +pp-op-copy+)      :copy)
          (t                             :dispatch)))

  (defun sx-mem-idx->kw (m)
    (if (= m 0) :host :vram))

  (defun sx-cmd->op-plist (sx idx)
    (let ((k (aref (sxe-cmd-kind sx) idx))
          (op (aref (sxe-cmd-op sx) idx))
          (fl (aref (sxe-cmd-flags sx) idx)))
      (list :id (aref (sxe-cmd-tag sx) idx)
            :op (sx-op-code->kw k op)
            :queue (aref (sxe-cmd-queue sx) idx)
            :items (aref (sxe-cmd-items sx) idx)
            :bytes (aref (sxe-cmd-bytes sx) idx)
            :vram-bytes (aref (sxe-cmd-vram sx) idx)
            :src-mem (sx-mem-idx->kw (aref (sxe-cmd-src-mem sx) idx))
            :dst-mem (sx-mem-idx->kw (aref (sxe-cmd-dst-mem sx) idx))
            :reads (sx-mask->res-list (aref (sxe-cmd-read-mask sx) idx))
            :writes (sx-mask->res-list (aref (sxe-cmd-write-mask sx) idx))
            :sync-id (and (= (sx-cmd-sync-p k) 1) (aref (sxe-cmd-sync-id sx) idx))
            :sync-value (and (= (sx-cmd-sync-p k) 1) (aref (sxe-cmd-sync-val sx) idx))
            :splittable (/= (logand fl +sx-flag-splittable+) 0)
            :stall-scope (when (/= (logand fl +sx-flag-wide-stall+) 0) :wide-system))))

  (defun sx-stream->streamplan-ops (sx)
    "Convert all recorded commands in SX to STREAMPLAN-RESOLVE / STREAMPLAN-VERIFY op plists."
    (let ((out nil))
      (dotimes (i (sxe-count sx) (nreverse out))
        (push (sx-cmd->op-plist sx i) out))))

  (defun sx-result->streamplan-plan (sx cpu-dom-kw gpu-dom-kw)
    "Convert the live runtime schedule and placements of SX into a STREAMPLAN-VERIFY plan plist."
    (let ((ordered nil)
          (placements nil))
      (dotimes (pos (sxe-live-count sx))
        (let* ((idx (aref (sxe-order sx) pos))
               (k (aref (sxe-cmd-kind sx) idx))
               (op-pl (sx-cmd->op-plist sx idx))
               (m (aref (sxe-pick-mode sx) idx)))
          (push op-pl ordered)
          (if (= (sx-cmd-sync-p k) 1)
              (push (list :id (getf op-pl :id) :op (getf op-pl :op)
                          :dispatch :static :mode :sync
                          :queue (getf op-pl :queue)
                          :sync-id (getf op-pl :sync-id)
                          :sync-value (getf op-pl :sync-value))
                    placements)
              (let ((mode-kw (cond ((= m +sp-pick-cpu+) :cpu)
                                   ((= m +sp-pick-gpu+) :gpu)
                                   ((= m +sp-pick-split+) :split)
                                   (t nil)))
                    (ci (cond ((= m +sp-pick-cpu+) (aref (sxe-pick-items-a sx) idx))
                              ((= m +sp-pick-split+) (aref (sxe-pick-items-a sx) idx))
                              (t 0)))
                    (gi (cond ((= m +sp-pick-gpu+) (aref (sxe-pick-items-a sx) idx))
                              ((= m +sp-pick-split+) (aref (sxe-pick-items-b sx) idx))
                              (t 0))))
                (push (list :id (getf op-pl :id) :op (getf op-pl :op)
                            :dispatch :static :mode mode-kw
                            :cpu-domain cpu-dom-kw :gpu-domain gpu-dom-kw
                            :cpu-items ci :gpu-items gi
                            :cost (aref (sxe-pick-cost sx) idx)
                            :vram-used (aref (sxe-pick-vram sx) idx))
                      placements)))))
      (list :order (nreverse ordered)
            :placements (nreverse placements)
            :vram-remaining (sxe-stat-vram-rem sx))))

  (defun sx-verify-live-plan (sx profile)
    "Independently verify the live runtime schedule and placements of SX via STREAMPLAN-VERIFY."
    (let ((orig (sx-stream->streamplan-ops sx))
          (plan (sx-result->streamplan-plan sx
                                            (or (getf profile :cpu-domain) :cpu)
                                            (or (getf profile :gpu-domain) :gpu))))
      (streamplan-verify orig plan profile)))
)
