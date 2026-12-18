;;;; d3ddev.lisp - the Direct3D 12 device, queue, fence, allocator, descriptor heap and resource methods of the Windows layer.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The methods the bridge serves. Each reads the guest's arguments and calls the dx12 description's value-taking core
;;;; (src/isa/dx12/defdx12.lisp: dx12-register-fence, dx12-queue-signal, dx12-view-put, ...) on *d3-dx12*. A method it
;;;; does not serve is a refusal (d3dobj.lisp, D3-REFUSE), named once. The struct offsets are the natural-alignment
;;;; layout of the Wine IDL field order (include/d3d12.idl) *(unverified: computed, not read from a compiled header)*.
;;;;
;;;; Facts: the method behaviour is vkd3d's, which Wine builds (libs/vkd3d/libs/vkd3d/device.c and the files beside it,
;;;; [WINESRC]); a function name given without its file is recalled from memory *(unverified)*.

(in-package :os.win32)

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_device_get_vkd3d_queue: the list types a queue, an allocator and a
;; list take, DIRECT (0), COMPUTE (2) and COPY (3); BUNDLE (1) and the video types have no queue there (E_NOTIMPL)
(defun d3-list-type-p (kind)
  (declare (type u32 kind))
  (or (= kind 0) (= kind 2) (= kind 3)))

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_init: the descriptor's type must have a queue (else
;; E_NOTIMPL); each queue is a record of the reference state (isa.dx12:dx12-register-queue), and the 9th is refused (the
;; reference state has 8)
(defun d3-dev-create-queue (this desc riid pp)
  (declare (type u64 this desc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandQueue on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        ((not (d3-list-type-p (mem-read 32 desc :le))) (d3-put pp 0)
         (d3-refuse +d3-i-qtype+ "d3d12: ID3D12Device::CreateCommandQueue refused (E_NOTIMPL): a queue type with no queue (bundle or video)" +hr-e-notimpl+))
        ((>= (isa.dx12::dx12-state-queue-count *d3-dx12*) 8) (d3-put pp 0)
         (d3-refuse +d3-i-q2+ "d3d12: ID3D12Device::CreateCommandQueue refused (E_NOTIMPL): the reference state has 8 queues" +hr-e-notimpl+))
        (t (let* ((h (isa.dx12::dx12-register-queue *d3-dx12* (mem-read 32 desc :le) (mem-read 32 (+ desc 4) :le)
                                                    (mem-read 32 (+ desc 8) :le)))
                  (o (d3-new +d3-k-queue+ h 0)))
             (declare (type u64 h o))
             (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_allocator_init: the allocator's type must have a queue (else
;; E_NOTIMPL); the object's payload is its type
(defun d3-dev-create-alloc (this kind riid pp)
  (declare (type u64 this riid pp) (type u32 kind))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandAllocator on an object that is no device (refused)" +hr-e-invalidarg+))
        ((not (d3-list-type-p kind)) (d3-put pp 0)
         (d3-refuse +d3-i-kind+ "d3d12: ID3D12Device::CreateCommandAllocator refused (E_NOTIMPL): an allocator type with no queue (bundle or video)" +hr-e-notimpl+))
        (t (let ((o (d3-new +d3-k-allocator+ kind 0)))
             (declare (type u64 o))
             (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_reset: the allocator must be one, of the list's type
;; (else E_INVALIDARG)
(defun d3-alloc-fits (palloc kind)
  (declare (type u64 palloc) (type u32 kind))
  (and (= (d3-kind-of palloc) +d3-k-allocator+) (= (d3-payload palloc) kind)))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateCommandList: a list is made, then reset with the
;; allocator (d3d12_command_list_reset: E_INVALIDARG for none or one of another type), recording; each list is a record
;; of the reference state (isa.dx12:dx12-register-cmdlist); the 33rd is refused (the reference state has 32), and an
;; initial pipeline state is refused (the list keeps none)
(defun d3-dev-create-list (this node kind palloc pinit riid pp)
  (declare (type u64 this palloc pinit riid pp) (type u32 node kind))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandList on an object that is no device (refused)" +hr-e-invalidarg+))
        ((not (d3-list-type-p kind)) (d3-put pp 0)
         (d3-refuse +d3-i-ltype+ "d3d12: ID3D12Device::CreateCommandList refused (E_NOTIMPL): a list type with no queue (bundle or video)" +hr-e-notimpl+))
        ((not (d3-alloc-fits palloc kind)) (d3-put pp 0) +hr-e-invalidarg+)
        ((/= pinit 0) (d3-put pp 0)
         (d3-refuse +d3-i-linit+ "d3d12: ID3D12Device::CreateCommandList refused (E_NOTIMPL): an initial pipeline state is not described" +hr-e-notimpl+))
        ((>= (isa.dx12::dx12-state-cmdlist-count *d3-dx12*) 32) (d3-put pp 0)
         (d3-refuse +d3-i-l2+ "d3d12: ID3D12Device::CreateCommandList refused (E_NOTIMPL): the reference state has 32 command lists" +hr-e-notimpl+))
        (t (let* ((h (isa.dx12::dx12-register-cmdlist *d3-dx12* kind))
                  (o (d3-new +d3-k-list+ h 0)))
             (declare (type u64 h o))
             (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateFence: the fence's initial value and flags; the 33rd fence
;; is refused (the reference state has 32)
(defun d3-dev-create-fence (this initial flags riid pp)
  (declare (type u64 this riid pp) (type u64 initial) (type u32 flags))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateFence on an object that is no device (refused)" +hr-e-invalidarg+))
        ((>= (isa.dx12::dx12-state-fence-count *d3-dx12*) 32) (d3-put pp 0)
         (d3-refuse +d3-i-fence+ "d3d12: ID3D12Device::CreateFence refused (E_NOTIMPL): the reference state has 32 fences" +hr-e-notimpl+))
        (t (let* ((h (isa.dx12::dx12-register-fence *d3-dx12* initial flags))
                  (o (d3-new +d3-k-fence+ h 0)))
             (declare (type u64 h o))
             (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateDescriptorHeap: the type, the count and the flags; the 17th
;; heap is refused (the reference state has 16)
(defun d3-dev-create-heap (this desc riid pp)
  (declare (type u64 this desc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateDescriptorHeap on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        ((>= (isa.dx12::dx12-state-dheap-count *d3-dx12*) 16) (d3-put pp 0)
         (d3-refuse +d3-i-heaps+ "d3d12: ID3D12Device::CreateDescriptorHeap refused (E_NOTIMPL): the reference state has 16 heaps" +hr-e-notimpl+))
        (t (let* ((dtype (mem-read 32 desc :le))
                  (num (mem-read 32 (+ desc 4) :le))
                  (flags (mem-read 32 (+ desc 8) :le))
                  (h (isa.dx12::dx12-register-dheap *d3-dx12* dtype num flags))
                  (o (d3-new +d3-k-heap+ h 0)))
             (declare (type u32 dtype num flags) (type u64 h o))
             (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_device_CreateCommittedResource: a resource the description at
;; PDESC gives (d3dres.lisp: D3-RES-CHECK, then its record and memory), on the heap whose D3D12_HEAP_PROPERTIES Type is at
;; PHEAP; the record keeps the title's description. A format with no element size here is refused, named with its number.
(defun d3-dev-create-resource (this pheap flags pdesc state pclear riid pp)
  (declare (type u64 this pheap pdesc pclear riid pp) (type u32 flags state))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommittedResource on an object that is no device (refused)" +hr-e-invalidarg+))
        ((or (= pheap 0) (= pdesc 0)) (d3-put pp 0) +hr-e-invalidarg+)
        ((/= (d3-res-check pdesc state pclear) 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let* ((dim (mem-read 32 pdesc :le))
                  (fmt (mem-read 32 (+ pdesc #x20) :le))
                  (rec (d3-res-make dim (mem-read 64 (+ pdesc #x10) :le) (mem-read 32 (+ pdesc #x18) :le)
                                    (mem-read 16 (+ pdesc #x1C) :le) (mem-read 16 (+ pdesc #x1E) :le) fmt
                                    (mem-read 32 (+ pdesc #x24) :le) (mem-read 32 (+ pdesc #x30) :le)
                                    (mem-read 32 pheap :le) flags state)))
             (declare (type u32 dim fmt) (type u64 rec))
             (cond ((and (= rec 0) (= *d3-res-why* 1))
                    (d3-put pp 0)
                    (say 2 "d3d12: CreateCommittedResource of format " (udec fmt) ": refused")
                    (d3-refuse +d3-i-tex+ "d3d12: ID3D12Device::CreateCommittedResource refused (E_NOTIMPL): a texture format with no element size here (lib.surface:dxgi-element-bytes)" +hr-e-notimpl+))
                   ((= rec 0) (d3-put pp 0) +hr-e-outofmemory+)
                   (t
                    ;; the title's description, but the full mip chain made explicit
                    (let ((m (mem-read 16 (+ rec #x1E) :le)))
                      (declare (type u32 m))
                      (dotimes (i 7) (mem-write 64 (+ rec (* 8 i)) (mem-read 64 (+ pdesc (* 8 i)) :le) :le))
                      (mem-write 16 (+ rec #x1E) m :le))
                    (let ((o (d3-new +d3-k-resource+ rec 0)))
                      (declare (type u64 o))
                      (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp)))))))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_Map: the resource must be CPU-accessible (an UPLOAD, 2, or
;; READBACK, 3, heap; d3d12_resource_is_cpu_accessible), a buffer (a texture is E_INVALIDARG there) and SUB its one
;; subresource, else E_INVALIDARG; *PDATA (when given) is the buffer's memory (d3dres.lisp). A CUSTOM heap (4) is refused:
;; its CPU page property is not described yet.
(defun d3-r-map (this sub prange pdata)
  (declare (type u64 this prange pdata) (type u32 sub) (ignore prange))
  (let ((rec (d3-res-of this)))
    (declare (type u64 rec))
    (if (= rec 0)
        +hr-e-invalidarg+
        (let ((htype (mem-read 32 (+ rec +d3-res-heap+) :le)))
          (declare (type u32 htype))
          (cond ((= htype 4)
                 (d3-refuse +d3-i-custom+ "d3d12: ID3D12Resource::Map refused (E_NOTIMPL): a CUSTOM heap's CPU page property is not described" +hr-e-notimpl+))
                ((and (/= htype 2) (/= htype 3)) +hr-e-invalidarg+)
                ((or (/= (d3-res-dim rec) 1) (/= sub 0)) +hr-e-invalidarg+)
                (t (when (/= pdata 0) (mem-write 64 pdata (d3-res-mem rec) :le))
                   0))))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_Unmap: a flush of the written range to the GPU's memory;
;; the mapped memory is the one the bridge reads, so there is nothing to flush (no effect)
(defun d3-r-unmap (this sub prange)
  (declare (type u64 this prange) (type u32 sub) (ignore this sub prange))
  nil)

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateRenderTargetView: the view of the resource RES at DEST
;; (a descriptor handle) in the reference's view table; a null desc takes the resource's default view
(defun d3-dev-create-rtv (this res desc dest)
  (declare (type u64 this res desc dest))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateRenderTargetView on an object that is no device (refused)" 0))
        ((/= (d3-kind-of res) +d3-k-resource+) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateRenderTargetView on a parameter that is no resource (ignored)" 0))
        ((= (isa.dx12::dx12-view-put *d3-dx12* dest +d3-rtv-kind+ (d3-payload res) 0 desc) 256)
         (d3-refuse +d3-i-view+ "d3d12: ID3D12Device::CreateRenderTargetView refused: the view table is full" 0))
        (t 0)))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CopyDescriptorsSimple: N descriptors copied from SRC to DST,
;; the stride of the heap type KIND (the core's dx12-copy-range)
(defun d3-dev-copy-simple (this num dst src kind)
  (declare (type u64 this dst src) (type u32 num kind))
  (when (= (d3-kind-of this) +d3-k-device+)
    (isa.dx12::dx12-copy-range *d3-dx12* dst src num kind))
  nil)

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_GetDescriptorHandleIncrementSize: the stride of the heap type
(defun d3-dev-inc-size (this kind)
  (declare (type u64 this) (type u32 kind))
  (if (> kind 3)
      (d3-refuse +d3-i-heaptype+ "d3d12: ID3D12Device::GetDescriptorHandleIncrementSize: the heap type is out of range (32 returned)" 32)
      (wrap 32 (isa.dx12::dx12-desc-handle-increment kind))))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_GetNodeCount: one node (one adapter, one device) *(unverified)*
(defun d3-dev-node-count (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-device+) 1 0))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_GetDeviceRemovedReason: the device is never removed (S_OK)
(defun d3-dev-removed (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-device+) 0 +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_GetAdapterLuid: the LUID the adapter reports (the state's
;; adapter-luid words, defdx12.lisp), high word above the low
(defun d3-dev-luid (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-device+)
      (logior (ash (isa.dx12::dx12-state-adapter-luid-hi *d3-dx12*) 32) (isa.dx12::dx12-state-adapter-luid-lo *d3-dx12*))
      0))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CheckFeatureSupport: the feature levels (D3D12_FEATURE_FEATURE_LEVELS
;; = 2, include/d3d12.idl) give the model's maximum; the requested list is not read *(unverified)*. Any other feature is
;; refused (named once); a size below the structure is E_INVALIDARG.
;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CheckFeatureSupport, D3D12_FEATURE_D3D12_OPTIONS: a size other
;; than the structure's (60 bytes, include/d3d12.idl) is E_INVALIDARG; the answers are the active model's
;; (src/isa/dx12/model): logic ops TRUE from feature level 11_1 ([MSD3D12OPT]), the binding and tiled tiers, typed UAV
;; loads, ROVs and the conservative rasterization tier from its features ([MSD3D12FL]); the GPU address bits its
;; :gpu-va-bits; the heap tier 2 with :resource-heap-tier2, else 1 (the lowest, [MSD3D12OPT]); every other optional
;; capability none (no feature of the model declares it): double precision, minimum precision, the shader's stencil
;; reference, the standard swizzle, cross-node sharing, cross-adapter row-major textures, the viewport and render-target
;; index from any shader
(defun d3-feature-options (data size)
  (declare (type u64 data) (type u32 size))
  (cond ((or (= data 0) (/= size 60)) +hr-e-invalidarg+)
        (t (dotimes (i 15) (mem-write 32 (+ data (* 4 i)) 0 :le))
           (mem-write 32 (+ data 4) (if (>= (d3-model-level) #xB100) 1 0) :le)
           (mem-write 32 (+ data 12) (d3-model-prop :tiled-resources-tier) :le)
           (mem-write 32 (+ data 16) (d3-model-prop :resource-binding-tier) :le)
           (mem-write 32 (+ data 24) (d3-model-has :typed-uav-load-additional-formats) :le)
           (mem-write 32 (+ data 28) (d3-model-has :rasterizer-ordered-views) :le)
           (mem-write 32 (+ data 32) (cond ((= (d3-model-has :conservative-rasterization-tier3) 1) 3)
                                           ((= (d3-model-has :conservative-rasterization-tier1) 1) 1)
                                           (t 0)) :le)
           (mem-write 32 (+ data 36) (d3-model-prop :gpu-va-bits) :le)
           (mem-write 32 (+ data 56) (if (= (d3-model-has :resource-heap-tier2) 1) 2 1) :le)
           0)))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, D3D12_FEATURE_D3D12_OPTIONS5 (12 bytes): no tier-3 tiled SRVs, the render
;; pass tier 0 (no model declares one), the raytracing tier 1.1 (11) for a model with :raytracing-tier1-1, else
;; NOT_SUPPORTED (0)
(defun d3-feature-options5 (data size)
  (declare (type u64 data) (type u32 size))
  (cond ((or (= data 0) (/= size 12)) +hr-e-invalidarg+)
        (t (mem-write 32 data 0 :le)
           (mem-write 32 (+ data 4) 0 :le)
           (mem-write 32 (+ data 8) (if (= (d3-model-has :raytracing-tier1-1) 1) 11 0) :le)
           0)))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, D3D12_FEATURE_FORMAT_SUPPORT (12 bytes: Format, Support1, Support2): a size
;; other than 12 is E_INVALIDARG, and so is a format with no description (both bits cleared first); the bits are the
;; format table's (src/isa/dx12/format.lisp, DX12-FORMAT-SUPPORT), with SUPPORT2 UAV_TYPED_LOAD (40h) for a typed-UAV
;; format when the model has :typed-uav-load-additional-formats (vkd3d: uav_read_without_format). The cut of the bits to the
;; feature level (vkd3d_restrict_format_support_for_feature_level) is not made: a gap.
(defun d3-feature-format-support (data size)
  (declare (type u64 data) (type u32 size))
  (if (or (= data 0) (/= size 12))
      +hr-e-invalidarg+
      (let* ((fmt (mem-read 32 data :le)) (s1 (isa.dx12::dx12-format-support fmt 1)) (s2 (isa.dx12::dx12-format-support fmt 2 0)))
        (declare (type u32 fmt s1 s2))
        (mem-write 32 (+ data 4) 0 :le)
        (mem-write 32 (+ data 8) 0 :le)
        (cond ((= s1 #xFFFFFFFF)
               (say 2 "d3d12: CheckFeatureSupport FORMAT_SUPPORT of format " (udec fmt) ": not described (E_INVALIDARG)")
               +hr-e-invalidarg+)
              (t (when (and (/= (logand s1 #x2000000) 0) (= (d3-model-has :typed-uav-load-additional-formats) 1))
                   (setq s2 (logior s2 #x40)))
                 (mem-write 32 (+ data 4) s1 :le)
                 (mem-write 32 (+ data 8) s2 :le)
                 0)))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, D3D12_FEATURE_MULTISAMPLE_QUALITY_LEVELS (16 bytes: Format, SampleCount,
;; Flags, NumQualityLevels) and d3d12_device_check_multisample_quality_levels: a size other than 16 is E_INVALIDARG;
;; NumQualityLevels 0 first; a SampleCount of 0 is E_FAIL; 1 is one level; DXGI_FORMAT_UNKNOWN none; a format with no
;; description E_INVALIDARG. The bridge describes no multisample resource (d3dres.lisp keeps one sample), so any count
;; above 1 has no level: the title makes one sample *(a gap, named once)*.
(defun d3-feature-msaa-levels (data size)
  (declare (type u64 data) (type u32 size))
  (if (or (= data 0) (/= size 16))
      +hr-e-invalidarg+
      (let ((fmt (mem-read 32 data :le)) (count (mem-read 32 (+ data 4) :le)))
        (declare (type u32 fmt count))
        (mem-write 32 (+ data 12) 0 :le)
        (cond ((= count 0) +hr-e-fail+)
              ((= count 1) (mem-write 32 (+ data 12) 1 :le) 0)
              ((= fmt 0) 0)
              ((= (isa.dx12::dx12-format-support fmt 1) #xFFFFFFFF) +hr-e-invalidarg+)
              (t (d3-refuse +d3-i-msaa+ "d3d12: no multisample resource is described: no quality level above one sample" 0))))))

(defun d3-dev-check-feature (this feature data size)
  (declare (type u64 this data) (type u32 feature size))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CheckFeatureSupport on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= feature 0) (d3-feature-options data size))
        ((= feature 27) (d3-feature-options5 data size))
        ((= feature 3) (d3-feature-format-support data size))
        ((= feature 4) (d3-feature-msaa-levels data size))
        ((/= feature 2)
         (say 2 "d3d12: CheckFeatureSupport of feature " (udec feature) ", " (udec size) " bytes: refused")
         (d3-refuse +d3-i-feature+ "d3d12: ID3D12Device::CheckFeatureSupport refused (E_NOTIMPL): this feature is not described (only the feature levels)" +hr-e-notimpl+))
        ((or (= data 0) (< size 24)) +hr-e-invalidarg+)
        (t (mem-write 32 (+ data 16) (d3-model-level) :le)
           0)))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_descriptor_heap_GetCPUDescriptorHandleForHeapStart: the start of the
;; heap's CPU handles (the reference's address for its slot, dx12-dheap-cpu-start) *(unverified: the file)*
(defun d3-h-cpu (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-heap+)
      (isa.dx12::dx12-dheap-cpu-start (isa.dx12::dx12-dheap-slot (d3-payload this)))
      0))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_descriptor_heap_GetGPUDescriptorHandleForHeapStart: a heap that is not
;; shader-visible has no GPU handle (zero) *(unverified)*
(defun d3-h-gpu (this)
  (declare (type u64 this))
  (let ((slot (isa.dx12::dx12-dheap-slot (d3-payload this))))
    (declare (type u32 slot))
    (if (and (= (d3-kind-of this) +d3-k-heap+)
             (/= (logand (aref (isa.dx12::dx12-state-dheap-flags *d3-dx12*) slot) 1) 0))
        (isa.dx12::dx12-dheap-gpu-start slot)
        0)))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_allocator_Reset: nothing is recorded in an allocator here, so
;; it has nothing to reset (S_OK)
(defun d3-alloc-reset (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-allocator+) 0 +hr-e-invalidarg+))

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_ExecuteCommandLists: the lists' recorded commands run in
;; order here (d3dcmd.lisp: copies and depth clears on the records' memory); a colour clear reached the presenter when it
;; was recorded (d3d/d3dlist.lisp)
(defun d3-q-execute (this num lists)
  (declare (type u64 this lists) (type u32 num))
  (when (= (d3-kind-of this) +d3-k-queue+)
    (isa.dx12::dx12-queue-execute *d3-dx12* num)
    (d3-cmd-execute lists num))
  nil)

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_GetTimestampFrequency: the reference's frequency
;; (defdx12.lisp, timestamp-frequency)
(defun d3-q-freq (this pfreq)
  (declare (type u64 this pfreq))
  (if (= (d3-kind-of this) +d3-k-queue+)
      (progn (d3-put pfreq (isa.dx12::dx12-state-timestamp-frequency *d3-dx12*)) 0)
      +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_Signal: fence FENCE set to VALUE from the queue
(defun d3-q-signal (this fence value)
  (declare (type u64 this fence value))
  (if (and (= (d3-kind-of this) +d3-k-queue+) (= (d3-kind-of fence) +d3-k-fence+))
      (let ((slot (isa.dx12::dx12-fence-slot (d3-payload fence))))
        (declare (type u32 slot))
        (let ((r (isa.dx12::dx12-queue-signal *d3-dx12* slot value))) (d3-fence-fire slot) r))
      +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_Wait: the queue waits for fence FENCE to reach VALUE; the
;; reference's fences are complete at once, so the wait raises the value (isa.dx12::dx12-queue-wait)
(defun d3-q-wait (this fence value)
  (declare (type u64 this fence value))
  (if (and (= (d3-kind-of this) +d3-k-queue+) (= (d3-kind-of fence) +d3-k-fence+))
      (let ((slot (isa.dx12::dx12-fence-slot (d3-payload fence))))
        (declare (type u32 slot))
        (let ((r (isa.dx12::dx12-queue-wait *d3-dx12* slot value))) (d3-fence-fire slot) r))
      +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_fence_GetCompletedValue: the completed value of the fence
(defun d3-f-completed (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-fence+)
      (isa.dx12::dx12-fence-completed *d3-dx12* (isa.dx12::dx12-fence-slot (d3-payload this)))
      0))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_fence_Signal: the fence set from the CPU
(defun d3-f-signal (this value)
  (declare (type u64 this value))
  (if (= (d3-kind-of this) +d3-k-fence+)
      (let ((slot (isa.dx12::dx12-fence-slot (d3-payload this))))
        (declare (type u32 slot))
        (let ((r (isa.dx12::dx12-fence-set-value *d3-dx12* slot value))) (d3-fence-fire slot) r))
      +hr-e-invalidarg+))

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_fence_SetEventOnCompletion and
;; d3d12_fence_signal_external_events_locked: the event EVENT is set once the fence reaches VALUE. A value already reached
;; sets it now (the event object's sync-event-set, as NtSetEvent does). A value not reached waits in the fence's list
;; (here the bridge's table *D3-FEV-...*, +D3-FEV-MAX+ entries) until a Signal of the queue or of the CPU, or a queue's
;; Wait, brings the fence to it; the same (value, event) twice is one entry. A null event with a value not reached
;; would block the caller until another thread signals the fence: refused (named), and so is a full table.
(defun d3-fev-set (event)
  "the event object EVENT set, its waiters run again"
  (declare (type u64 event))
  (when (/= (obj-kind event) 0)
    (sync-event-set (obj-payload event))
    (thread-wake +wait-objects+ 0))
  nil)

(defun d3-fence-fire (slot)
  "every waiting event of fence SLOT whose value the fence has reached is set and leaves the table"
  (declare (type u32 slot))
  (let ((done (isa.dx12::dx12-fence-completed *d3-dx12* slot)))
    (declare (type u64 done))
    (dotimes (i +d3-fev-max+)
      (when (and (= (aref *d3-fev-used* i) 1) (= (aref *d3-fev-slot* i) slot) (<= (aref *d3-fev-value* i) done))
        (setf (aref *d3-fev-used* i) 0)
        (d3-fev-set (aref *d3-fev-event* i)))))
  nil)

(defun d3-f-event (this value event)
  (declare (type u64 this value event))
  (if (/= (d3-kind-of this) +d3-k-fence+)
      +hr-e-invalidarg+
      (let ((slot (isa.dx12::dx12-fence-slot (d3-payload this))) (free +d3-fev-max+) (dup 0))
        (declare (type u32 slot free) (type u8 dup))
        (cond ((<= value (isa.dx12::dx12-fence-completed *d3-dx12* slot))
               (isa.dx12::dx12-fence-set-event *d3-dx12* slot event)
               (d3-fev-set event)
               0)
              ((= event 0)
               (d3-refuse +d3-i-event+ "d3d12: ID3D12Fence::SetEventOnCompletion with no event for a value not reached (a blocking wait): refused (E_NOTIMPL)" +hr-e-notimpl+))
              (t (dotimes (i +d3-fev-max+)
                   (cond ((= (aref *d3-fev-used* i) 0) (when (= free +d3-fev-max+) (setq free (wrap 32 i))))
                         ((and (= (aref *d3-fev-slot* i) slot) (= (aref *d3-fev-value* i) value) (= (aref *d3-fev-event* i) event))
                          (setq dup 1))))
                 (cond ((= dup 1) 0)
                       ((= free +d3-fev-max+)
                        (d3-refuse +d3-i-fevfull+ "d3d12: ID3D12Fence::SetEventOnCompletion: the bridge's table of waiting events is full (E_OUTOFMEMORY)" +hr-e-outofmemory+))
                       (t (setf (aref *d3-fev-used* free) 1 (aref *d3-fev-slot* free) slot (aref *d3-fev-value* free) value
                                (aref *d3-fev-event* free) event)
                          0)))))))

;; [WINESRC] include/d3d12.idl, ID3D12GraphicsCommandList::SetMarker / BeginEvent / EndEvent: the debug markers (a name
;; and its data) change no output, so they return nothing and change nothing (the one-argument form: EndEvent)
(defun d3-marker (this)
  (declare (type u64 this))
  nil)

;; [WINESRC] include/d3d12.idl, ID3D12GraphicsCommandList::SetMarker / BeginEvent: the sized form (metadata, data, size)
(defun d3-marker-sized (this meta data size)
  (declare (type u64 this data) (type u32 meta size))
  nil)

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_Close: the list's recording ends (E_FAIL when it is not
;; recording)
(defun d3-l-close (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-list+)
      (isa.dx12::dx12-cmdlist-close-at *d3-dx12* (isa.dx12::dx12-cmdlist-slot (d3-payload this)))
      +hr-e-invalidarg+))

;; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_reset: the allocator must be one, of the list's type
;; (E_INVALIDARG), and the list closed (E_FAIL); recording starts again; an initial pipeline state is refused
(defun d3-l-reset (this palloc pinit)
  (declare (type u64 this palloc pinit))
  (cond ((/= (d3-kind-of this) +d3-k-list+) +hr-e-invalidarg+)
        ((not (d3-alloc-fits palloc (d3-l-type this))) +hr-e-invalidarg+)
        ((/= pinit 0)
         (d3-refuse +d3-i-linit+ "d3d12: ID3D12GraphicsCommandList::Reset refused (E_NOTIMPL): an initial pipeline state is not described" +hr-e-notimpl+))
        (t (isa.dx12::dx12-cmdlist-reset-at *d3-dx12* (isa.dx12::dx12-cmdlist-slot (d3-payload this))))))

;; [WINESRC] dlls/d3d12/d3d12_main.c, D3D12CreateDevice: an adapter must be the one the bridge made (or null); a minimum
;; feature level above the model's is E_INVALIDARG; a null out pointer is S_FALSE (no device made); one device is kept
(defun d3-create-device (adapter minimum-level riid device)
  (declare (type u64 adapter riid device) (type u32 minimum-level))
  (cond ((and (/= adapter 0) (not (d3-is-adapter adapter))) +hr-e-invalidarg+)
        ((> minimum-level (d3-model-level)) (d3-put device 0) +hr-e-invalidarg+)
        ((= device 0) +hr-s-false+)
        ((/= *d3-dev* 0)
         (d3-put device 0)
         (d3-refuse +d3-i-dev2+ "d3d12: D3D12CreateDevice refused (E_NOTIMPL): one device is kept (the reference state is one record)" +hr-e-notimpl+))
        (t (let ((o (d3-new +d3-k-device+ 0 0)))
             (declare (type u64 o))
             (if (= o 0)
                 (progn (d3-put device 0) +hr-e-outofmemory+)
                 (let ((hr (d3-qi o riid device)))
                   (declare (type u64 hr))
                   (when (= hr 0) (setq *d3-dev* o *d3-ndev* 1))
                   hr))))))

;; [WINESRC] dlls/d3d12/d3d12_main.c, D3D12GetDebugInterface: no debug layer is described, so the SDK component is missing
;; (DXGI_ERROR_SDK_COMPONENT_MISSING, as Wine returns it); the out pointer is null
(defun d3-debug-interface (riid debug)
  (declare (type u64 debug) (ignore riid))
  (when (/= debug 0) (mem-write 64 debug 0 :le))
  (d3-refuse +d3-i-debug+ "d3d12: D3D12GetDebugInterface refused (DXGI_ERROR_SDK_COMPONENT_MISSING): no debug layer is described" +hr-dxgi-sdk-missing+))

;; [WINESRC] include/d3d12.idl, ID3D12DeviceChild::GetDevice (vtable slot 7): the device with a reference, for an IID the
;; device gives (E_FAIL when no device exists)
(defun d3-get-device (this riid pp)
  (declare (type u64 this riid pp) (ignore this))
  (if (= *d3-dev* 0)
      (progn (d3-put pp 0) +hr-e-fail+)
      (d3-qi *d3-dev* riid pp)))
