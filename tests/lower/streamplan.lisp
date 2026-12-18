;;;; streamplan.lisp - Lowered C99 test for src/core/streamplan.lisp (Data-Oriented runtime
;;;; command-stream multiplexing SP-RT-CHOOSE & monotonic syncpoint elision SP-RT-SYNC-*).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defvar *sp-tbl* (make-pp-rt-table))
(defvar *sp-dec* (make-sp-rt-decision))
(defvar *sp-sync* (make-sp-rt-sync-table))
(declaim (type pp-rt-table *sp-tbl*)
         (type sp-rt-decision *sp-dec*)
         (type sp-rt-sync-table *sp-sync*))

(defun show-sp32 (label v)
  (declare (type string label) (type u32 v))
  (host-write-string label)
  (host-write-udec v)
  (host-newline))

(defun show-sp64 (label v)
  (declare (type string label) (type u64 v))
  (host-write-string label)
  (host-write-udec v)
  (host-newline))

(defun sp-setup-dgpu (tbl xfer-launch xfer-kib)
  (declare (type pp-rt-table tbl) (type u64 xfer-launch xfer-kib))
  (let ((ops (logior (ash 1 +pp-op-dispatch+) (ash 1 +pp-op-copy+) (ash 1 +pp-op-draw+))))
    (declare (type u32 ops))
    (pp-rt-table-reset tbl 2 2)
    ;; Domain 0: CPU (mem 0 = host)
    (pp-rt-set-domain tbl 0 0 0 0 ops 100 1)
    (pp-rt-set-op-cost tbl 0 +pp-op-dispatch+ 40 0)
    ;; Domain 1: dGPU (mem 1 = vram)
    (pp-rt-set-domain tbl 1 1 0 0 ops 8000 1)
    (pp-rt-set-op-cost tbl 1 +pp-op-dispatch+ 12 2000)
    (pp-rt-set-xfer tbl 0 1 xfer-launch xfer-kib 1)
    (pp-rt-set-xfer tbl 1 0 (+ xfer-launch 500) (+ xfer-kib 2) 1))
  nil)

(define-entry main "main" ()
  ;; 1. Fast link, hot CPU + ample VRAM -> shove texture transcode to dGPU (+sp-pick-gpu+ = 2)
  (sp-setup-dgpu *sp-tbl* 2500 12)
  (let ((m1 (sp-rt-choose *sp-tbl* +pp-op-dispatch+ 4096 4194304 4194304
                          0 1 0 1 900 100 67108864 80000 1 1500 *sp-dec*)))
    (declare (type u32 m1))
    (show-sp32 "hot-cpu-mode: " m1)
    (show-sp64 "hot-cpu-items-a: " (sp-rt-decision-items-a *sp-dec*)))

  ;; 2. Cold CPU + warm dGPU + ample VRAM -> concurrent Pair-Split (+sp-pick-split+ = 3)
  (let ((m2 (sp-rt-choose *sp-tbl* +pp-op-dispatch+ 4096 4194304 4194304
                          0 1 0 1 50 450 67108864 80000 1 1500 *sp-dec*)))
    (declare (type u32 m2))
    (show-sp32 "split-mode: " m2)
    (show-sp64 "split-cpu-items: " (sp-rt-decision-items-a *sp-dec*))
    (show-sp64 "split-gpu-items: " (sp-rt-decision-items-b *sp-dec*))
    (show-sp32 "split-beats-both: "
               (if (and (< (sp-rt-decision-cost *sp-dec*) (sp-rt-decision-cost-a *sp-dec*))
                        (< (sp-rt-decision-cost *sp-dec*) (sp-rt-decision-cost-b *sp-dec*)))
                   1 0)))

  ;; 3. Partial VRAM pressure: 16 MiB batch with only 8 MiB free -> pair-splits within VRAM cap
  (let ((m3 (sp-rt-choose *sp-tbl* +pp-op-dispatch+ 8192 16777216 16777216
                          0 0 0 1 200 100 8388608 80000 1 1500 *sp-dec*)))
    (declare (type u32 m3))
    (show-sp32 "vram-cap-mode: " m3)
    (show-sp64 "vram-cap-cpu: " (sp-rt-decision-items-a *sp-dec*))
    (show-sp64 "vram-cap-gpu: " (sp-rt-decision-items-b *sp-dec*)))

  ;; 4. Slow link + cold CPU + host-resident texture -> keeps transcode on cold CPU (+sp-pick-cpu+ = 1)
  (sp-setup-dgpu *sp-tbl* 40000 240)
  (let ((m4 (sp-rt-choose *sp-tbl* +pp-op-dispatch+ 4096 4194304 4194304
                          0 0 0 1 50 200 67108864 80000 1 1500 *sp-dec*)))
    (declare (type u32 m4))
    (show-sp32 "slowlink-cpu-mode: " m4))

  ;; 5. Monotonic syncpoint elision & coalescing at runtime (zero allocation)
  (sp-rt-sync-reset *sp-sync*)
  (show-sp32 "sig-q0-v2: " (sp-rt-sync-signal *sp-sync* 0 1 2))
  (show-sp32 "sig-q0-v1-dup: " (sp-rt-sync-signal *sp-sync* 0 1 1))
  (show-sp32 "wait-q0-same: " (sp-rt-sync-wait-needed-p *sp-sync* 0 1 2))
  (show-sp32 "wait-q1-cross: " (sp-rt-sync-wait-needed-p *sp-sync* 1 1 2))
  (show-sp32 "wait-q1-dom: " (sp-rt-sync-wait-needed-p *sp-sync* 1 1 1))
  (show-sp32 "sync-signals: " (sp-rt-sync-table-signals *sp-sync*))
  (show-sp32 "sync-waits: " (sp-rt-sync-table-waits *sp-sync*))
  (show-sp32 "sync-elided: " (sp-rt-sync-table-elided *sp-sync*))
  (show-sp32 "sync-coalesced: " (sp-rt-sync-table-coalesced *sp-sync*))
  0)
