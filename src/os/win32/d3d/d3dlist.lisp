;;;; d3dlist.lisp - the Direct3D 12 command list calls of the Windows layer: the clear that reaches the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A clear of a render target view is the one drawing call the bridge serves. Its colour, its rectangle and its target
;;;; go to core:gfx (*d3-gfx*, src/core/gfx/gfx.lisp: gfx-ref, gfx-clear) and the frame's presenter hook
;;;; w3d-hook-clear (src/sys/win32/w32gfx). The port follows the Xbox bridge's clear (src/os/xbox/hle/xd3gfx.lisp,
;;;; xd3g-clear-target), which is GPL-3.0-or-later and this same behaviour; the target is a swap-chain buffer here.
;;;;
;;;; Facts: the calls' order and effects are vkd3d's (libs/vkd3d/libs/vkd3d/command.c, [WINESRC]) and the vtable slots
;;;; are Wine's include/d3d12.idl (ID3D12GraphicsCommandList, [WINESRC]).

(in-package :os.win32)

;; [WINESRC] include/d3d12.idl, ID3D12CommandList::GetType (vtable slot 8): the list's type, its record's
(defun d3-l-type (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-list+)
      (aref (isa.dx12::dx12-state-cmdlist-types *d3-dx12*) (isa.dx12::dx12-cmdlist-slot (d3-payload this)))
      0))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_ResourceBarrier: a barrier orders the GPU's work, and the
;; clears here are complete when they are recorded, so a barrier has nothing to order (accepted, no effect)
(defun d3-l-barrier (this num pbarriers)
  (declare (type u64 this pbarriers) (type u32 num))
  (declare (ignore this num pbarriers))
  nil)

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_RSSetViewports and _RSSetScissorRects: the viewport and the
;; scissor rectangles do not change a clear's rectangle, which the clear takes from its own argument (no effect here)
(defun d3-l-kept (this num p)
  (declare (type u64 this p) (type u32 num))
  (declare (ignore this num p))
  nil)

;; the swap-chain buffer index of the resource handle RES (the buffers of the swap chain), 16 when it is none
(defun d3-buffer-index (res)
  (declare (type u64 res))
  (let ((n (if (= *d3-sc-d1* 0) 0 (mem-read 32 (+ *d3-sc-d1* 28) :le)))
        (bi 16))
    (declare (type u32 n bi))
    (dotimes (i n)
      (when (and (= bi 16) (= (aref *d3-bufh* i) res))
        (setq bi i)))
    bi))

;; the rectangle a clear covers: the first of NUM rectangles at PRECTS (left, top, right, bottom), else W x H at 0, 0
;; (the Xbox clear's rectangle, xd3gfx.lisp xd3g-rect)
(defun d3-rect (prects num w h)
  (declare (type u64 prects) (type u32 num w h))
  (let ((x 0) (y 0) (rw w) (rh h))
    (declare (type s32 x y) (type u32 rw rh))
    (when (and (> num 0) (/= prects 0))
      (let* ((l (sext 32 (mem-read 32 prects :le)))
             (tp (sext 32 (mem-read 32 (+ prects 4) :le)))
             (r (sext 32 (mem-read 32 (+ prects 8) :le)))
             (b (sext 32 (mem-read 32 (+ prects 12) :le))))
        (declare (type s32 l tp r b))
        (setq x l y tp rw (max 0 (- r l)) rh (max 0 (- b tp)))))
    (values x y rw rh)))

;; the clear of the swap-chain buffer BI to the colour at RGBA (four floats), over the rectangle of PRECTS (the Xbox
;; clear's model): the gfx state records one colour target and the clear, then the presenter hook takes the frame
(defun d3-clear-buffer (bi rgba prects num)
  (declare (type u32 bi num) (type u64 rgba prects))
  (let* ((w (mem-read 32 *d3-sc-d1* :le))
         (h (mem-read 32 (+ *d3-sc-d1* 4) :le))
         (gva (d3-res-mem (aref *d3-bufh* bi)))
         (g *d3-gfx*)
         (cr (bits-f32 (mem-read 32 rgba :le)))
         (cg (bits-f32 (mem-read 32 (+ rgba 4) :le)))
         (cb (bits-f32 (mem-read 32 (+ rgba 8) :le)))
         (ca (bits-f32 (mem-read 32 (+ rgba 12) :le))))
    (declare (type u32 w h) (type u64 gva) (type single-float cr cg cb ca))
    (multiple-value-bind (x y rw rh) (d3-rect prects num w h)
      (declare (type s32 x y) (type u32 rw rh))
      (setf (gfx-ref g pass active) 1
            (gfx-ref g pass x) x
            (gfx-ref g pass y) y
            (gfx-ref g pass width) rw
            (gfx-ref g pass height) rh
            (gfx-ref g pass layers) 1
            (gfx-ref g color-target count) 1
            (gfx-ref g color-target 0 format) +d3-surface-rgba8+
            (gfx-ref g attachment 0 view) 0
            (gfx-ref g attachment 0 address) gva
            (gfx-ref g attachment 0 pitch) (* w 4)
            (gfx-ref g attachment 0 layout) (gfx-code texture-layout linear))
      (gfx-clear g 1 0 cr cg cb ca 0.0 0 x y rw rh)
      (w3d-hook-clear g)))
  nil)

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_ClearRenderTargetView: the render target view RTV (a CPU
;; descriptor handle) cleared to RGBA over the first of NUM rectangles at PRECTS. The view's resource must be a buffer of
;; the swap chain, of format DXGI_FORMAT_R8G8B8A8_UNORM (28); any other clear is refused and named (once each).
(defun d3-l-clear (this rtv rgba num prects)
  (declare (type u64 this rtv rgba prects) (type u32 num))
  ;; the view is its record in the heap (d3ddesc.lisp): its type is RTV, and its resource object is the record's +8 (the
  ;; buffer index takes the resource record, d3-res-of)
  (progn
    (cond ((/= (d3-kind-of this) +d3-k-list+)
           (d3-refuse +d3-i-badobj+ "d3d12: ClearRenderTargetView on an object that is no command list (ignored)" nil))
          ((/= (d3-desc-type rtv) +d3-dt-rtv+)
           (d3-refuse +d3-i-cnotrt+ "d3d12: ClearRenderTargetView of a handle that is no render target view (ignored)" nil))
          ((= *d3-sc-d1* 0)
           (d3-refuse +d3-i-cnobuf+ "d3d12: ClearRenderTargetView before a swap chain exists: the target is not shown (ignored)" nil))
          ((/= (mem-read 32 (+ *d3-sc-d1* 8) :le) +d3-dxgi-rgba8+)
           (d3-refuse +d3-i-cfmt+ "d3d12: ClearRenderTargetView of a format other than R8G8B8A8_UNORM is not described (ignored)" nil))
          (t (let ((bi (d3-buffer-index (d3-res-of (d3-desc-res rtv)))))
               (declare (type u32 bi))
               (if (>= bi 16)
                   (d3-refuse +d3-i-cnobuf+ "d3d12: ClearRenderTargetView of a resource that is no swap-chain buffer is not described (ignored)" nil)
                   (d3-clear-buffer bi rgba prects num)))))
    nil))
