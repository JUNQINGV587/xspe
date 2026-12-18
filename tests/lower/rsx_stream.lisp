;;;; rsx_stream.lisp - Lowered C99 test for live RSX FIFO -> core:stream-exec / streamplan.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.rsx)

(defvar *rsx-rt* (make-rsx))
(declaim (type rsx *rsx-rt*))

(defconstant +rt-io+      #x10000000)
(defconstant +rt-control+ #x0FFFF000)
(defconstant +rt-labels+  #x0FF00000)

(defun rt-show32 (label v)
  (declare (type string label) (type u32 v))
  (host-write-string label)
  (host-write-udec v)
  (host-newline))

(defun rt-show64 (label v)
  (declare (type string label) (type u64 v))
  (host-write-string label)
  (host-write-udec v)
  (host-newline))

(defun rt-emit-rsx-frame (rsx)
  "Emit a real RSX FIFO command buffer into IO memory via RSX-EMIT-METHOD1 and run it via RSX-RUN."
  (declare (type rsx rsx))
  (let ((io #x1000))
    (declare (type u32 io))
    ;; Render target 256x256 in local VRAM (#xC0000000)
    (setq io (rsx-emit-method1 rsx io #x0194 #xFEED0000))              ; SET_CONTEXT_DMA_COLOR_A
    (setq io (rsx-emit-method1 rsx io #x0200 (ash 256 16)))           ; SURFACE_CLIP_HORIZONTAL
    (setq io (rsx-emit-method1 rsx io #x0204 (ash 256 16)))           ; SURFACE_CLIP_VERTICAL
    (setq io (rsx-emit-method1 rsx io #x0208 #x148))                  ; SURFACE_FORMAT
    (setq io (rsx-emit-method1 rsx io #x020C 1024))                   ; SURFACE_PITCH_A
    (setq io (rsx-emit-method1 rsx io #x0210 0))                      ; SURFACE_OFFSET_A
    (setq io (rsx-emit-method1 rsx io #x0220 1))                      ; SURFACE_COLOR_TARGET
    (setq io (rsx-emit-method1 rsx io #x08C0 (ash 256 16)))           ; SCISSOR_HORIZONTAL
    (setq io (rsx-emit-method1 rsx io #x08C4 (ash 256 16)))           ; SCISSOR_VERTICAL
    (setq io (rsx-emit-method1 rsx io #x1D94 #xF0))                   ; CLEAR_SURFACE (cmd 0)
    ;; Draw 256 vertices (cmd 1)
    (setq io (rsx-emit-method1 rsx io #x1808 5))                      ; SET_BEGIN_END
    (setq io (rsx-emit-method1 rsx io #x1814 (ash 255 24)))           ; DRAW_ARRAYS
    (setq io (rsx-emit-method1 rsx io #x1808 0))                      ; SET_BEGIN_END 0
    ;; Superseded backend semaphore release (1 then 2 on label #x40; bytes 0 & 2 pre-swapped)
    (setq io (rsx-emit-method1 rsx io #x01A4 #x66606660))             ; NV4097_SET_CONTEXT_DMA_SEMAPHORE
    (setq io (rsx-emit-method1 rsx io #x1D6C #x40))                   ; NV4097_SET_SEMAPHORE_OFFSET
    (setq io (rsx-emit-method1 rsx io #x1D70 #x00010000))             ; BACK_END_WRITE_SEMAPHORE_RELEASE 1 (cmd 2)
    (setq io (rsx-emit-method1 rsx io #x1D70 #x00020000))             ; BACK_END_WRITE_SEMAPHORE_RELEASE 2 (cmd 3)
    ;; Channel queue 1 waits on label #x40 == 2 twice (second dominated -> elided!)
    (setq io (rsx-emit-method1 rsx io #x0060 #x66606660))             ; NV406E_SET_CONTEXT_DMA_SEMAPHORE
    (setq io (rsx-emit-method1 rsx io #x0064 #x40))                   ; NV406E_SEMAPHORE_OFFSET
    (setq io (rsx-emit-method1 rsx io #x0068 2))                      ; NV406E_SEMAPHORE_ACQUIRE 2 (cmd 4)
    (setq io (rsx-emit-method1 rsx io #x0068 2))                      ; NV406E_SEMAPHORE_ACQUIRE 2 (cmd 5)
    ;; Independent 512 KiB XDR->GDDR3 NV0039 DMA upload (cmd 6) -> hoisted + pair-split!
    (setq io (rsx-emit-method1 rsx io #x2184 #xFEED0001))             ; NV0039_SET_CONTEXT_DMA_BUFFER_IN
    (setq io (rsx-emit-method1 rsx io #x2188 #xFEED0000))             ; NV0039_SET_CONTEXT_DMA_BUFFER_OUT
    (setq io (rsx-emit-method1 rsx io #x230C #x20000))                ; NV0039_OFFSET_IN
    (setq io (rsx-emit-method1 rsx io #x2310 #x400000))               ; NV0039_OFFSET_OUT
    (setq io (rsx-emit-method1 rsx io #x2314 512))                    ; NV0039_PITCH_IN
    (setq io (rsx-emit-method1 rsx io #x2318 512))                    ; NV0039_PITCH_OUT
    (setq io (rsx-emit-method1 rsx io #x231C 512))                    ; NV0039_LINE_LENGTH_IN
    (setq io (rsx-emit-method1 rsx io #x2320 1024))                   ; NV0039_LINE_COUNT
    (setq io (rsx-emit-method1 rsx io #x2324 #x101))                  ; NV0039_FORMAT
    (setq io (rsx-emit-method1 rsx io #x2328 0))                      ; NV0039_BUFFER_NOTIFY
    (setq io (rsx-emit-method1 rsx io #xFEAC 0))                      ; GCM_FLIP_COMMAND 0
    (mem-write 32 (+ +rt-control+ 4) #x1000)
    (mem-write 32 +rt-control+ io)
    (rsx-run rsx 1000))
  nil)

(define-entry main "main" ()
  ;; 1. Cold CPU + warm GPU -> elide 1 wait, coalesce 1 signal, hoist 1 DMA, pair-split 512 KiB
  (rsx-reset *rsx-rt*)
  (setf (rsx-io-base *rsx-rt*) +rt-io+
        (rsx-io-size *rsx-rt*) #x00200000
        (rsx-control *rsx-rt*) +rt-control+
        (rsx-label-base *rsx-rt*) +rt-labels+)
  (rsx-stream-configure *rsx-rt* 50 450 67108864 80000 1500)
  (rt-emit-rsx-frame *rsx-rt*)
  (let* ((st (rsx-stream *rsx-rt*))
         (sx (rss-sx st)))
    (rt-show32 "f1-batches: " (rss-batches st))
    (rt-show32 "f1-live: " (sxe-live-count sx))
    (rt-show32 "f1-elided: " (rss-elided-syncs st))
    (rt-show32 "f1-coalesced: " (rss-coalesced-syncs st))
    (rt-show32 "f1-hoisted: " (rss-hoisted-bubbles st))
    (rt-show32 "f1-ord3-kind: " (aref (sxe-cmd-kind sx) (aref (sxe-order sx) 3)))
    (rt-show32 "f1-ord4-kind: " (aref (sxe-cmd-kind sx) (aref (sxe-order sx) 4)))
    (rt-show32 "f1-xfer-mode: " (aref (sxe-pick-mode sx) 6))
    (rt-show64 "f1-xfer-cpu: " (aref (sxe-pick-items-a sx) 6))
    (rt-show64 "f1-xfer-gpu: " (aref (sxe-pick-items-b sx) 6))
    (rt-show32 "f1-saved-pos: " (if (> (rss-saved-cost-ns st) 0) 1 0)))

  ;; 2. Hot CPU -> same RSX FIFO flips 512 KiB upload dynamically to full GPU shove
  (rsx-stream-configure *rsx-rt* 900 100 67108864 80000 1500)
  (rt-emit-rsx-frame *rsx-rt*)
  (let* ((st (rsx-stream *rsx-rt*))
         (sx (rss-sx st)))
    (rt-show32 "f2-batches: " (rss-batches st))
    (rt-show32 "f2-xfer-mode: " (aref (sxe-pick-mode sx) 6)))
  0)
