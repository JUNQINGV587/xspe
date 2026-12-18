;;;; streamexec.lisp - tests for src/core/gfx/streamexec.lisp (live zero-allocation GFX
;;;; command-stream bridge over streamplan.lisp with independent STREAMPLAN-VERIFY checks).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defun sxt-assert (cond msg &rest args)
  (unless cond
    (error "streamexec test failed: ~?" msg args)))

(defun sxt-make-tbl (xfer-launch xfer-kib)
  (let ((tbl (make-pp-rt-table))
        (ops (logior (ash 1 +pp-op-draw+) (ash 1 +pp-op-clear+)
                     (ash 1 +pp-op-dispatch+) (ash 1 +pp-op-copy+))))
    (pp-rt-table-reset tbl 2 2)
    ;; Domain 0: CPU (mem 0 = host)
    (pp-rt-set-domain tbl 0 0 0 0 ops 100 1)
    (pp-rt-set-op-cost tbl 0 +pp-op-draw+     60 0)
    (pp-rt-set-op-cost tbl 0 +pp-op-clear+    20 0)
    (pp-rt-set-op-cost tbl 0 +pp-op-dispatch+ 40 0)
    (pp-rt-set-op-cost tbl 0 +pp-op-copy+     16 0)
    ;; Domain 1: dGPU (mem 1 = vram)
    (pp-rt-set-domain tbl 1 1 0 0 ops 8000 1)
    (pp-rt-set-op-cost tbl 1 +pp-op-draw+      8 2000)
    (pp-rt-set-op-cost tbl 1 +pp-op-clear+     2 1000)
    (pp-rt-set-op-cost tbl 1 +pp-op-dispatch+ 12 2000)
    (pp-rt-set-op-cost tbl 1 +pp-op-copy+      4 1000)
    (pp-rt-set-xfer tbl 0 1 xfer-launch xfer-kib 1)
    (pp-rt-set-xfer tbl 1 0 (+ xfer-launch 500) (+ xfer-kib 2) 1)
    tbl))

(defun sxt-order-tags (sx)
  (let ((out nil))
    (dotimes (i (sxe-live-count sx) (nreverse out))
      (push (aref (sxe-cmd-tag sx) (aref (sxe-order sx) i)) out))))

(defun sxt-record-frame (sx)
  "Record a representative multi-queue GFX frame with draws, redundant syncpoints,
   a cross-queue post-process consumer, and an independent splittable texture transcode."
  (sx-reset sx)
  ;; Resource bits: bit0=RT0, bit1=RT1, bit4=VB0, bit8=TEX_SRC, bit9=TEX_DST
  (sx-rec-clear sx 0 4096 65536 65536 1 10)                       ; tag 10: clear RT0
  (sx-rec-draw  sx 0 8192 131072 131072 16 1 11)                  ; tag 11: draw RT0
  (sx-rec-sync-signal sx 0 1 1 12)                                ; tag 12: superseded signal -> coalesced
  (sx-rec-sync-signal sx 0 1 2 13)                                ; tag 13: live signal (sid=1, val=2)
  (sx-rec-sync-wait   sx 0 1 2 0 14)                              ; tag 14: same-queue wait -> elided
  (sx-rec-sync-wait   sx 1 1 2 1 15)                              ; tag 15: cross-queue wait on Q1
  (sx-rec-sync-wait   sx 1 1 1 0 16)                              ; tag 16: dominated wait -> elided
  (sx-rec-tex-transcode sx 1 2048 262144 262144 1 1 1 2 0 17)     ; tag 17: post-process reading RT0 -> stays after wait
  (sx-rec-tex-transcode sx 2 4096 4194304 4194304 0 1 256 512 1 18) ; tag 18: indep 4MiB transcode -> HOISTED!
  sx)

;; ============================================================================
;; 1. Multi-channel GFX frame: elision + coalescing + bubble hoisting + pair-split
;; ============================================================================
(format t "=== 1. Multi-channel GFX frame (cold CPU + warm dGPU) ===~%")
(let* ((tbl (sxt-make-tbl 2500 12))
       (sx  (make-stream-exec))
       (vram (* 64 1024 1024))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 50 :gpu-busy-permille 450
                   :vram-free-bytes vram)))
  (sxt-record-frame sx)
  (let ((live (sx-plan-stream sx tbl 0 1 50 450 vram 80000 1500))
        (tags (sxt-order-tags sx))
        (vr   (sx-verify-live-plan sx prof)))
    (sxt-assert (eq (car vr) :ok) "workload 1 verify failed: ~S" vr)
    (sxt-assert (= live 6) "expected 6 live cmds (9 - 2 elided - 1 coalesced), got ~D" live)
    (sxt-assert (= (sxe-stat-elided sx) 2) "expected 2 elided waits, got ~D" (sxe-stat-elided sx))
    (sxt-assert (= (sxe-stat-coalesced sx) 1) "expected 1 coalesced signal, got ~D" (sxe-stat-coalesced sx))
    (sxt-assert (= (sxe-stat-hoisted sx) 1) "expected 1 hoisted bubble op, got ~D" (sxe-stat-hoisted sx))
    (sxt-assert (< (position 18 tags) (position 15 tags)) "indep transcode (18) must hoist before wait (15): ~S" tags)
    (sxt-assert (> (position 17 tags) (position 15 tags)) "dependent post-proc (17) must stay after wait (15): ~S" tags)
    (sxt-assert (= (aref (sxe-pick-mode sx) 8) +sp-pick-split+) "4MiB transcode must pair-split, got ~D" (aref (sxe-pick-mode sx) 8))
    (sxt-assert (> (sxe-stat-saved-cost sx) 0) "pair-split must save cost over un-multiplexed baseline")
    (format t "live=~D elided=~D coalesced=~D hoisted=~D~%"
            live (sxe-stat-elided sx) (sxe-stat-coalesced sx) (sxe-stat-hoisted sx))
    (format t "order=~S~%" tags)
    (format t "dispatch: cpu=~D gpu=~D split=~D tex-split=(~D+~D) saved>0=T~%"
            (sxe-stat-cpu sx) (sxe-stat-gpu sx) (sxe-stat-split sx)
            (aref (sxe-pick-items-a sx) 8) (aref (sxe-pick-items-b sx) 8))))

;; ============================================================================
;; 2. Mid-frame temperature shift: hot CPU flips transcode from Pair-Split -> All-GPU
;; ============================================================================
(format t "=== 2. Hot-CPU temperature shift -> full dGPU shove ===~%")
(let* ((tbl (sxt-make-tbl 2500 12))
       (sx  (make-stream-exec))
       (vram (* 64 1024 1024))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 900 :gpu-busy-permille 100
                   :vram-free-bytes vram)))
  (sxt-record-frame sx)
  (sx-plan-stream sx tbl 0 1 900 100 vram 80000 1500)
  (let ((vr (sx-verify-live-plan sx prof)))
    (sxt-assert (eq (car vr) :ok) "workload 2 verify failed: ~S" vr)
    (sxt-assert (= (aref (sxe-pick-mode sx) 8) +sp-pick-gpu+)
                "hot CPU must shove 4MiB transcode fully to GPU, got ~D" (aref (sxe-pick-mode sx) 8))
    (sxt-assert (= (sxe-stat-split sx) 0) "hot CPU should produce 0 splits, got ~D" (sxe-stat-split sx))
    (format t "hot-cpu: tex-mode=~D cpu=~D gpu=~D split=~D~%"
            (aref (sxe-pick-mode sx) 8) (sxe-stat-cpu sx) (sxe-stat-gpu sx) (sxe-stat-split sx))))

;; ============================================================================
;; 3. Tight VRAM budget: partial-VRAM pair-split + sequential CPU spill
;; ============================================================================
(format t "=== 3. Tight VRAM budget & sequential CPU spill ===~%")
(let* ((tbl (sxt-make-tbl 2500 12))
       (sx  (make-stream-exec))
       (vram (* 8 1024 1024))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 200 :gpu-busy-permille 100
                   :vram-free-bytes vram)))
  (sx-reset sx)
  ;; 16 MiB splittable transcode with only 8 MiB free -> partial-VRAM pair-split
  (sx-rec-tex-transcode sx 0 8192 (* 16 1024 1024) (* 16 1024 1024) 0 0 1 2 1 30)
  ;; 4 MiB non-splittable transcode after VRAM is consumed -> spills cleanly to CPU
  (sx-rec-tex-transcode sx 0 2048 (* 4 1024 1024) (* 4 1024 1024) 0 0 4 8 0 31)
  (sx-plan-stream sx tbl 0 1 200 100 vram 80000 1500)
  (let ((vr (sx-verify-live-plan sx prof)))
    (sxt-assert (eq (car vr) :ok) "workload 3 verify failed: ~S" vr)
    (sxt-assert (= (aref (sxe-pick-mode sx) 0) +sp-pick-split+)
                "16MiB batch with 8MiB VRAM must pair-split, got ~D" (aref (sxe-pick-mode sx) 0))
    (sxt-assert (= (aref (sxe-pick-mode sx) 1) +sp-pick-cpu+)
                "second non-splittable batch must spill to CPU, got ~D" (aref (sxe-pick-mode sx) 1))
    (sxt-assert (<= (sxe-stat-vram-used sx) vram)
                "VRAM used (~D) must not exceed cap (~D)" (sxe-stat-vram-used sx) vram)
    (format t "vram-spill: m0=~D(~D+~D) m1=~D vram-used=~D vram-rem=~D~%"
            (aref (sxe-pick-mode sx) 0)
            (aref (sxe-pick-items-a sx) 0) (aref (sxe-pick-items-b sx) 0)
            (aref (sxe-pick-mode sx) 1)
            (sxe-stat-vram-used sx) (sxe-stat-vram-rem sx))))

;; ============================================================================
;; 4. Wide-system barrier blocks hoisting while independent copy hoists safely
;; ============================================================================
(format t "=== 4. Wide-system barrier fence vs independent copy hoist ===~%")
(let* ((tbl (sxt-make-tbl 2500 12))
       (sx  (make-stream-exec))
       (vram (* 64 1024 1024))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 100 :gpu-busy-permille 100
                   :vram-free-bytes vram)))
  (sx-reset sx)
  (sx-rec-draw sx 0 4096 65536 65536 0 1 40)
  (sx-rec-sync-signal sx 0 2 1 41)
  (sx-rec-sync-wait   sx 1 2 1 1 42)
  ;; Wide-system barrier op -> MUST NOT hoist!
  (sx-rec-cmd sx +sx-cmd-copy+ +pp-op-copy+ 2 1024 65536 65536 0 1 64 128 0 0 +sx-flag-wide-stall+ 43)
  ;; Independent copy on queue 3 before barrier? No, after wide-stall barrier -> MUST NOT cross barrier!
  (sx-rec-copy sx 3 512 32768 32768 0 1 256 512 0 44)
  (sx-plan-stream sx tbl 0 1 100 100 vram 80000 1500)
  (let ((tags (sxt-order-tags sx))
        (vr   (sx-verify-live-plan sx prof)))
    (sxt-assert (eq (car vr) :ok) "workload 4 verify failed: ~S" vr)
    (sxt-assert (= (sxe-stat-hoisted sx) 0)
                "nothing may hoist across wide-system barrier, got hoisted=~D order=~S"
                (sxe-stat-hoisted sx) tags)
    (format t "wide-barrier: hoisted=~D order=~S~%" (sxe-stat-hoisted sx) tags)))

(format t "PASS core_streamexec~%")
