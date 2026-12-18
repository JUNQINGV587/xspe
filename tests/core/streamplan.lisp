;;;; streamplan.lisp - tests for src/core/streamplan.lisp (command-stream, syncpoint,
;;;; stall-prevention, CPU/GPU pair-split multiplexing, and dynamic dispatch conjuring).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defun sp-assert (cond msg &rest args)
  (unless cond
    (error "streamplan test failed: ~?" msg args)))

(defun sp-find-placement (plan id)
  (find id (getf plan :placements) :key (lambda (p) (getf p :id)) :test #'equal))

(defun sp-order-ids (plan)
  (mapcar (lambda (op) (getf op :id)) (getf plan :order)))

(defun sp-check-ok (label ops plan prof)
  (let ((r (streamplan-verify ops plan prof)))
    (sp-assert (eq (car r) :ok) "~A: verify failed: ~S" label r)))

;; Declarative discrete-GPU + CPU host (100% arch-neutral cost model)
(define-pass-host :sp-dgpu-host
  :architecture :heterogeneous
  :engines ((:cpu :memory :host :pass-capable nil
                  :ops (:dispatch :copy :fill :draw)
                  :base-cost 0 :launch-cost 100 :per-item-cost 40
                  :op-item-cost ((:dispatch . 40) (:copy . 16) (:fill . 10) (:draw . 50))
                  :switch-cost 0 :async-with (:dgpu))
            (:dgpu :memory :vram :pass-capable t
                   :ops (:dispatch :copy :fill :draw)
                   :base-cost 0 :launch-cost 8000 :per-item-cost 12
                   :op-item-cost ((:dispatch . 12) (:copy . 4) (:fill . 2) (:draw . 8))
                   :item-latency 2000
                   :switch-cost 0 :async-with (:cpu)))
  :transfers ((:host :vram :launch 2500 :per-kib 12 :domains (:host))
              (:vram :host :launch 3000 :per-kib 14 :domains (:host)))
  :pass-cost (:begin 20 :end 20 :load-ram 24 :store-ram 24 :load-clear 4
              :tile-read nil :pixel-interlock nil)
  :barriers ((:b-host :cost 20 :domains (:host))
             (:b-all  :cost 80 :domains (:all))))

;; High-upload-latency discrete link (e.g., narrow bus where cold CPU beats GPU upload)
(define-pass-host :sp-slowlink-host
  :architecture :heterogeneous
  :engines ((:cpu :memory :host :pass-capable nil
                  :ops (:dispatch :copy :fill :draw)
                  :base-cost 0 :launch-cost 100 :per-item-cost 40
                  :op-item-cost ((:dispatch . 40) (:copy . 16))
                  :switch-cost 0 :async-with (:dgpu))
            (:dgpu :memory :vram :pass-capable t
                   :ops (:dispatch :copy :fill :draw)
                   :base-cost 0 :launch-cost 12000 :per-item-cost 12
                   :op-item-cost ((:dispatch . 12) (:copy . 4))
                   :item-latency 2000
                   :switch-cost 0 :async-with (:cpu)))
  :transfers ((:host :vram :launch 40000 :per-kib 240 :domains (:host))
              (:vram :host :launch 45000 :per-kib 240 :domains (:host)))
  :pass-cost (:begin 20 :end 20 :load-ram 24 :store-ram 24 :load-clear 4
              :tile-read nil :pixel-interlock nil)
  :barriers ((:b-host :cost 40 :domains (:host))
             (:b-all  :cost 100 :domains (:all))))

;; ============================================================================
;; 1. Texture transcode multiplexing: dGPU shove vs cold CPU vs pair-split
;; ============================================================================
(format t "=== 1. Texture transcode multiplexing ===~%")
(let* ((tex-op (list (list :id :tex-bc7 :op :dispatch :items 4096
                           :bytes (* 4 1024 1024) :vram-bytes (* 4 1024 1024)
                           :src-mem :host :dst-mem :vram :splittable t
                           :reads '(:staging-tex) :writes '(:gpu-tex))))
       ;; (a) Hot CPU (900 permille) + ample VRAM (64 MiB) -> shove entire transcode to dGPU
       (prof-hot-cpu (list :cpu-domain :cpu :gpu-domain :dgpu
                           :cpu-busy-permille 900 :gpu-busy-permille 100
                           :vram-free-bytes (* 64 1024 1024)
                           :wide-stall-ns 80000 :split-overhead-ns 1500))
       (plan-dgpu (streamplan-resolve :sp-dgpu-host tex-op prof-hot-cpu))
       (p-dgpu (sp-find-placement plan-dgpu :tex-bc7))
       ;; (b) Cold CPU (50 permille) + host-resident texture over slow link -> keep on cold CPU
       (host-tex-op (list (list :id :tex-bc7 :op :dispatch :items 4096
                                :bytes (* 4 1024 1024) :vram-bytes (* 4 1024 1024)
                                :src-mem :host :dst-mem :host :splittable t
                                :reads '(:staging-tex) :writes '(:host-tex))))
       (prof-cold-slow (list :cpu-domain :cpu :gpu-domain :dgpu
                             :cpu-busy-permille 50 :gpu-busy-permille 200
                             :vram-free-bytes (* 64 1024 1024)
                             :wide-stall-ns 80000 :split-overhead-ns 1500))
       (plan-cpu (streamplan-resolve :sp-slowlink-host host-tex-op prof-cold-slow))
       (p-cpu (sp-find-placement plan-cpu :tex-bc7))
       ;; (c) Cold CPU (50 permille) + warm dGPU (450 permille) + ample VRAM -> concurrent Pair-Split!
       (prof-split (list :cpu-domain :cpu :gpu-domain :dgpu
                         :cpu-busy-permille 50 :gpu-busy-permille 450
                         :vram-free-bytes (* 64 1024 1024)
                         :wide-stall-ns 80000 :split-overhead-ns 1500))
       (plan-split (streamplan-resolve :sp-dgpu-host tex-op prof-split))
       (p-split (sp-find-placement plan-split :tex-bc7)))
  (sp-check-ok "hot-cpu" tex-op plan-dgpu prof-hot-cpu)
  (sp-check-ok "cold-slow" host-tex-op plan-cpu prof-cold-slow)
  (sp-check-ok "pair-split" tex-op plan-split prof-split)
  (sp-assert (eq (getf p-dgpu :mode) :gpu) "hot-cpu should shove to :gpu, got ~S" p-dgpu)
  (sp-assert (eq (getf p-cpu :mode) :cpu) "cold-cpu + slowlink should stay on :cpu, got ~S" p-cpu)
  (sp-assert (eq (getf p-split :mode) :split) "cold-cpu + warm-dgpu should pair-split, got ~S" p-split)
  (sp-assert (= (+ (getf p-split :cpu-items) (getf p-split :gpu-items)) 4096)
             "pair-split must conserve items: ~S" p-split)
  (sp-assert (and (< (getf p-split :cost) (getf p-split :cost-cpu))
                  (< (getf p-split :cost) (getf p-split :cost-gpu)))
             "pair-split makespan must beat both standalone CPU and GPU: ~S" p-split)
  (format t "hot-cpu->~A cpu-items=~D gpu-items=~D~%"
          (getf p-dgpu :mode) (getf p-dgpu :cpu-items) (getf p-dgpu :gpu-items))
  (format t "cold-slow->~A cpu-items=~D gpu-items=~D~%"
          (getf p-cpu :mode) (getf p-cpu :cpu-items) (getf p-cpu :gpu-items))
  (format t "pair-split->~A cpu-items=~D gpu-items=~D beats-both=T~%"
          (getf p-split :mode) (getf p-split :cpu-items) (getf p-split :gpu-items)))

;; ============================================================================
;; 2. VRAM budget pressure: partial-VRAM pair-split & sequential spill to CPU
;; ============================================================================
(format t "=== 2. VRAM budget pressure & spill ===~%")
(let* ((ops (list
              ;; 16 MiB transcode when only 8 MiB VRAM is free -> GPU slice <= 8 MiB, CPU takes remainder
              (list :id :tex-big :op :dispatch :items 8192
                    :bytes (* 16 1024 1024) :vram-bytes (* 16 1024 1024)
                    :src-mem :host :dst-mem :host :splittable t
                    :reads '(:atlas0) :writes '(:atlas0-out))
              ;; 4 MiB second transcode after VRAM is nearly exhausted -> spills cleanly to :cpu
              (list :id :tex-next :op :dispatch :items 2048
                    :bytes (* 4 1024 1024) :vram-bytes (* 4 1024 1024)
                    :src-mem :host :dst-mem :host :splittable nil
                    :reads '(:atlas1) :writes '(:atlas1-out))))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 200 :gpu-busy-permille 100
                   :vram-free-bytes (* 8 1024 1024)
                   :wide-stall-ns 80000 :split-overhead-ns 1500))
       (plan (streamplan-resolve :sp-dgpu-host ops prof))
       (p1 (sp-find-placement plan :tex-big))
       (p2 (sp-find-placement plan :tex-next)))
  (sp-check-ok "vram-cap" ops plan prof)
  (sp-assert (eq (getf p1 :mode) :split) "16MiB batch with 8MiB VRAM must pair-split, got ~S" p1)
  (sp-assert (<= (getf p1 :vram-used) (* 8 1024 1024)) "GPU slice must fit 8MiB VRAM: ~S" p1)
  (sp-assert (eq (getf p2 :mode) :cpu) "second non-splittable batch must spill to :cpu, got ~S" p2)
  (format t "tex-big->~A cpu=~D gpu=~D vram-used=~D~%"
          (getf p1 :mode) (getf p1 :cpu-items) (getf p1 :gpu-items) (getf p1 :vram-used))
  (format t "tex-next->~A vram-rem=~D~%" (getf p2 :mode) (getf plan :vram-remaining)))

;; ============================================================================
;; 3. Automatic dynamic dispatch conjuring for un-gaugeable cost inputs
;; ============================================================================
(format t "=== 3. Dynamic dispatch conjuring ===~%")
(let* ((ops (list
              (list :id :dyn-items :op :dispatch :items :unknown :bytes 65536
                    :vram-bytes 65536 :src-mem :host :dst-mem :vram :splittable t)
              (list :id :dyn-bytes :op :dispatch :items 1024 :bytes :dynamic
                    :vram-bytes 0 :src-mem :host :dst-mem :vram :splittable t)
              (list :id :static-ok :op :dispatch :items 256 :bytes 4096
                    :vram-bytes 4096 :src-mem :host :dst-mem :host :splittable nil)))
       (prof-static (list :cpu-domain :cpu :gpu-domain :dgpu
                          :cpu-busy-permille 100 :gpu-busy-permille 100
                          :vram-free-bytes (* 32 1024 1024)))
       (plan-a (streamplan-resolve :sp-dgpu-host ops prof-static))
       (prof-dyn-load (list :cpu-domain :cpu :gpu-domain :dgpu
                            :cpu-busy-permille :dynamic :gpu-busy-permille 100
                            :vram-free-bytes (* 32 1024 1024)))
       (plan-b (streamplan-resolve :sp-dgpu-host ops prof-dyn-load)))
  (sp-check-ok "dyn-a" ops plan-a prof-static)
  (sp-check-ok "dyn-b" ops plan-b prof-dyn-load)
  (sp-assert (equal (getf plan-a :dynamic-ops) '(:dyn-items :dyn-bytes))
             "expected only :dyn-items and :dyn-bytes dynamic, got ~S" (getf plan-a :dynamic-ops))
  (sp-assert (eq (getf (sp-find-placement plan-a :dyn-items) :rt-fn) 'sp-rt-choose)
             "dynamic dispatch must target sp-rt-choose")
  (sp-assert (eq (getf (sp-find-placement plan-a :static-ok) :dispatch) :static)
             "known op under static profile must stay :static")
  (sp-assert (equal (getf plan-b :dynamic-ops) '(:dyn-items :dyn-bytes :static-ok))
             "dynamic CPU load must conjure dynamic dispatch for all ops, got ~S" (getf plan-b :dynamic-ops))
  (format t "dyn-static-prof=~S~%" (getf plan-a :dynamic-ops))
  (format t "dyn-load-prof=~S~%" (getf plan-b :dynamic-ops)))

;; ============================================================================
;; 4. Syncpoint elision, signal coalescing & stall-prevention bubble hoisting
;; ============================================================================
(format t "=== 4. Syncpoint elision, coalescing & bubble hoisting ===~%")
(let* ((stream (list
                 (list :id :draw-a :op :draw :queue 0 :items 4096 :bytes 65536 :vram-bytes 65536
                       :src-mem :vram :dst-mem :vram :reads '(:vb0) :writes '(:rt0))
                 ;; Superseded signal on queue 0 (no intervening wait observes val 1) -> coalesced!
                 (list :id :sig-1 :op :sync-signal :queue 0 :sync-id 1 :sync-value 1)
                 (list :id :sig-2 :op :sync-signal :queue 0 :sync-id 1 :sync-value 2)
                 ;; Same-queue wait on queue 0 -> elided!
                 (list :id :wait-same-q :op :sync-wait :queue 0 :sync-id 1 :sync-value 2)
                 ;; Cross-queue wait on queue 1 -> kept!
                 (list :id :wait-q1 :op :sync-wait :queue 1 :sync-id 1 :sync-value 2
                       :reads '(:rt0))
                 ;; Dominated wait on queue 1 (val 1 <= already waited val 2) -> elided!
                 (list :id :wait-dom :op :sync-wait :queue 1 :sync-id 1 :sync-value 1)
                 ;; Dependent consumer reading :rt0 -> must stay AFTER :wait-q1!
                 (list :id :post-rt0 :op :dispatch :queue 1 :items 2048 :bytes 65536 :vram-bytes 65536
                       :src-mem :vram :dst-mem :vram :reads '(:rt0) :writes '(:rt1))
                 ;; Independent texture transcode on queue 2 -> HOISTED ahead of :wait-q1!
                 (list :id :indep-tex :op :dispatch :queue 2 :items 1024 :bytes 65536 :vram-bytes 65536
                       :src-mem :host :dst-mem :vram :splittable t
                       :reads '(:tex-src) :writes '(:tex-dst))))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 100 :gpu-busy-permille 100
                   :vram-free-bytes (* 64 1024 1024)))
       (plan (streamplan-resolve :sp-dgpu-host stream prof))
       (ids (sp-order-ids plan)))
  (sp-check-ok "sync-hoist" stream plan prof)
  (sp-assert (equal (getf plan :coalesced-syncs) '(:sig-1))
             "expected :sig-1 coalesced, got ~S" (getf plan :coalesced-syncs))
  (sp-assert (equal (getf plan :elided-syncs) '(:wait-same-q :wait-dom))
             "expected (:wait-same-q :wait-dom) elided, got ~S" (getf plan :elided-syncs))
  (sp-assert (equal (getf plan :hoisted-ops) '(:indep-tex))
             "expected (:indep-tex) hoisted ahead of cross-queue wait, got ~S" (getf plan :hoisted-ops))
  (sp-assert (< (position :indep-tex ids) (position :wait-q1 ids))
             ":indep-tex must execute before :wait-q1: ~S" ids)
  (sp-assert (> (position :post-rt0 ids) (position :wait-q1 ids))
             ":post-rt0 must stay after :wait-q1: ~S" ids)
  (format t "coalesced=~S elided=~S hoisted=~S~%"
          (getf plan :coalesced-syncs) (getf plan :elided-syncs) (getf plan :hoisted-ops))
  (format t "order=~S~%" ids))

;; ============================================================================
;; 5. Verifier catches illegal plans (negative soundness checks)
;; ============================================================================
(format t "=== 5. Negative verifier soundness ===~%")
(let* ((ops (list (list :id :w1 :op :dispatch :items 512 :bytes 4096 :vram-bytes 4096
                        :reads nil :writes '(:buf))
                  (list :id :r1 :op :dispatch :items 512 :bytes 4096 :vram-bytes 4096
                        :reads '(:buf) :writes '(:out))))
       (prof (list :cpu-domain :cpu :gpu-domain :dgpu
                   :cpu-busy-permille 0 :gpu-busy-permille 0
                   :vram-free-bytes 4096))
       (good (streamplan-resolve :sp-dgpu-host ops prof))
       (bad-hazard (list :order (reverse (getf good :order))
                         :placements (getf good :placements)))
       (bad-vram (list :order (getf good :order)
                       :placements (list (list :id :w1 :op :dispatch :dispatch :static :mode :gpu
                                               :cpu-items 0 :gpu-items 512 :vram-used 4096)
                                         (list :id :r1 :op :dispatch :dispatch :static :mode :gpu
                                               :cpu-items 0 :gpu-items 512 :vram-used 4096))))
       (bad-split (list :order (getf good :order)
                        :placements (list (list :id :w1 :op :dispatch :dispatch :static :mode :split
                                                :cpu-items 200 :gpu-items 200 :vram-used 1024)
                                          (second (getf good :placements)))))
       (bad-sync (list :order (list (list :id :wait-unsat :op :sync-wait :queue 1 :sync-id 9 :sync-value 3)
                                    (first (getf good :order))
                                    (second (getf good :order)))
                       :placements (getf good :placements)))
       (caught 0))
  (dolist (bad (list bad-hazard bad-vram bad-split bad-sync))
    (let ((r (streamplan-verify ops bad prof)))
      (when (eq (car r) :error)
        (incf caught))))
  (sp-assert (= caught 4) "expected all 4 illegal plans rejected, caught ~D" caught)
  (format t "verifier-caught=~D/4~%" caught))

;; ============================================================================
;; 6. AOT vs Data-Oriented Runtime (SP-RT-CHOOSE) exact parity
;; ============================================================================
(format t "=== 6. AOT vs SP-RT-CHOOSE parity ===~%")
(let ((tbl (make-pp-rt-table))
      (dec (make-sp-rt-decision))
      (all-ops (logior (ash 1 +pp-op-dispatch+) (ash 1 +pp-op-copy+) (ash 1 +pp-op-draw+))))
  (pp-rt-table-reset tbl 2 2)
  (pp-rt-set-domain tbl 0 0 0 0 all-ops 100 1)
  (pp-rt-set-op-cost tbl 0 +pp-op-dispatch+ 40 0)
  (pp-rt-set-domain tbl 1 1 0 0 all-ops 8000 1)
  (pp-rt-set-op-cost tbl 1 +pp-op-dispatch+ 12 2000)
  (pp-rt-set-xfer tbl 0 1 2500 12 1)
  (pp-rt-set-xfer tbl 1 0 3000 14 1)
  (let* ((m-gpu (sp-rt-choose tbl +pp-op-dispatch+ 4096 (* 4 1024 1024) (* 4 1024 1024)
                              0 1 0 1 900 100 (* 64 1024 1024) 80000 1 1500 dec))
         (m-spl (sp-rt-choose tbl +pp-op-dispatch+ 4096 (* 4 1024 1024) (* 4 1024 1024)
                              0 1 0 1 50 450 (* 64 1024 1024) 80000 1 1500 dec))
         (spl-a (sp-rt-decision-items-a dec))
         (spl-b (sp-rt-decision-items-b dec))
         (m-cpu (sp-rt-choose tbl +pp-op-dispatch+ 64 65536 65536
                              0 0 0 1 50 200 (* 64 1024 1024) 80000 1 1500 dec)))
    (sp-assert (= m-gpu +sp-pick-gpu+) "runtime hot-cpu must pick GPU, got ~D" m-gpu)
    (sp-assert (= m-spl +sp-pick-split+) "runtime cold-cpu+warm-gpu must pair-split, got ~D" m-spl)
    (sp-assert (= (+ spl-a spl-b) 4096) "runtime split must conserve items")
    (sp-assert (= m-cpu +sp-pick-cpu+) "runtime tiny batch must stay on CPU, got ~D" m-cpu)
    (format t "rt-parity: gpu=~D split=~D(~D+~D) cpu=~D~%" m-gpu m-spl spl-a spl-b m-cpu)))

(format t "PASS core_streamplan~%")
