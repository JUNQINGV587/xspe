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

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateCommandQueue: the descriptor's type must be DIRECT (0) for
;; the one queue; a second queue is refused (the reference state keeps one queue's record)
(defun d3-dev-create-queue (this desc riid pp)
  (declare (type u64 this desc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandQueue on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        ((/= (mem-read 32 desc :le) 0) (d3-put pp 0)
         (d3-refuse +d3-i-qtype+ "d3d12: ID3D12Device::CreateCommandQueue refused (E_NOTIMPL): only the DIRECT queue is described" +hr-e-notimpl+))
        ((/= *d3-nq* 0) (d3-put pp 0)
         (d3-refuse +d3-i-q2+ "d3d12: ID3D12Device::CreateCommandQueue refused (E_NOTIMPL): one command queue is kept (the reference state has one record)" +hr-e-notimpl+))
        (t (isa.dx12::dx12-queue-set-desc *d3-dx12* 0 (mem-read 32 (+ desc 4) :le) (mem-read 32 (+ desc 8) :le))
           (let ((o (d3-new +d3-k-queue+ 0 0)))
             (declare (type u64 o))
             (if (= o 0)
                 (progn (d3-put pp 0) +hr-e-outofmemory+)
                 (let ((hr (d3-qi o riid pp)))
                   (when (= hr 0) (setq *d3-nq* 1))
                   hr))))))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateCommandAllocator: the allocator's type must be DIRECT
(defun d3-dev-create-alloc (this kind riid pp)
  (declare (type u64 this riid pp) (type u32 kind))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandAllocator on an object that is no device (refused)" +hr-e-invalidarg+))
        ((/= kind 0) (d3-put pp 0)
         (d3-refuse +d3-i-kind+ "d3d12: ID3D12Device::CreateCommandAllocator refused (E_NOTIMPL): only the DIRECT allocator is described" +hr-e-notimpl+))
        (t (let ((o (d3-new +d3-k-allocator+ 0 0)))
             (declare (type u64 o))
             (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateCommandList: a list is created recording (its type DIRECT);
;; a second list is refused, and an initial pipeline state is refused (the list keeps none)
(defun d3-dev-create-list (this node kind palloc pinit riid pp)
  (declare (type u64 this palloc pinit riid pp) (type u32 node kind))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandList on an object that is no device (refused)" +hr-e-invalidarg+))
        ((/= kind 0) (d3-put pp 0)
         (d3-refuse +d3-i-ltype+ "d3d12: ID3D12Device::CreateCommandList refused (E_NOTIMPL): only the DIRECT list is described" +hr-e-notimpl+))
        ((/= pinit 0) (d3-put pp 0)
         (d3-refuse +d3-i-linit+ "d3d12: ID3D12Device::CreateCommandList refused (E_NOTIMPL): an initial pipeline state is not described" +hr-e-notimpl+))
        ((/= *d3-nl* 0) (d3-put pp 0)
         (d3-refuse +d3-i-l2+ "d3d12: ID3D12Device::CreateCommandList refused (E_NOTIMPL): one command list is kept (the reference state has one record)" +hr-e-notimpl+))
        (t (isa.dx12::dx12-cmdlist-open-as *d3-dx12* 0)
           (let ((o (d3-new +d3-k-list+ 0 0)))
             (declare (type u64 o))
             (if (= o 0)
                 (progn (d3-put pp 0) +hr-e-outofmemory+)
                 (let ((hr (d3-qi o riid pp)))
                   (when (= hr 0) (setq *d3-nl* 1))
                   hr))))))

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

;; [WINESRC] libs/vkd3d/libs/vkd3d/resource.c, d3d12_device_CreateCommittedResource: a buffer or a texture the core
;; describes; an optimized clear value is refused. The heap's type is the D3D12_HEAP_PROPERTIES Type at offset 0.
(defun d3-dev-create-resource (this pheap flags pdesc state pclear riid pp)
  (declare (type u64 this pheap pdesc pclear riid pp) (type u32 flags state))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-put pp 0) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommittedResource on an object that is no device (refused)" +hr-e-invalidarg+))
        ((or (= pheap 0) (= pdesc 0)) (d3-put pp 0) +hr-e-invalidarg+)
        ((/= pclear 0) (d3-put pp 0)
         (d3-refuse +d3-i-clear+ "d3d12: ID3D12Device::CreateCommittedResource refused (E_NOTIMPL): an optimized clear value is not described" +hr-e-notimpl+))
        ((not (isa.dx12::dx12-resource-room *d3-dx12*)) (d3-put pp 0)
         (d3-refuse +d3-i-res+ "d3d12: ID3D12Device::CreateCommittedResource refused (E_NOTIMPL): the reference state has 32 resources" +hr-e-notimpl+))
        (t (let* ((dim (mem-read 32 pdesc :le))
                  (w (mem-read 64 (+ pdesc 16) :le))
                  (hgt (mem-read 32 (+ pdesc 24) :le))
                  (dd (mem-read 16 (+ pdesc 28) :le))
                  (mips (mem-read 16 (+ pdesc 30) :le))
                  (fmt (mem-read 32 (+ pdesc 32) :le))
                  (samples (mem-read 32 (+ pdesc 36) :le))
                  (htype (mem-read 32 pheap :le))
                  (h (isa.dx12::dx12-resource-create *d3-dx12* dim w hgt dd mips fmt flags state htype 0 samples)))
             (declare (type u32 dim hgt dd mips fmt samples htype) (type u64 w h))
             (if (= h 0)
                 (progn (d3-put pp 0)
                        (d3-refuse +d3-i-tex+ "d3d12: ID3D12Device::CreateCommittedResource refused (E_NOTIMPL): this resource is not servable (a texture is not described yet)" +hr-e-notimpl+))
                 (let ((o (d3-new +d3-k-resource+ h 0)))
                   (declare (type u64 o))
                   (if (= o 0) (progn (d3-put pp 0) +hr-e-outofmemory+) (d3-qi o riid pp))))))))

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

(defun d3-dev-check-feature (this feature data size)
  (declare (type u64 this data) (type u32 feature size))
  (cond ((/= (d3-kind-of this) +d3-k-device+) (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CheckFeatureSupport on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= feature 0) (d3-feature-options data size))
        ((= feature 27) (d3-feature-options5 data size))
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

;; [WINESRC] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_GetGPUVirtualAddress: the resource's GPU address
(defun d3-r-gva (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-resource+)
      (isa.dx12::dx12-resource-gpu-va *d3-dx12* (d3-payload this))
      0))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_allocator_Reset: nothing is recorded in an allocator here, so
;; it has nothing to reset (S_OK)
(defun d3-alloc-reset (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-allocator+) 0 +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_ExecuteCommandLists: the lists' recorded clears already
;; reached the presenter when they were recorded (d3d/d3dlist.lisp), so the execution has no further work
(defun d3-q-execute (this num lists)
  (declare (type u64 this lists) (type u32 num))
  (when (= (d3-kind-of this) +d3-k-queue+)
    (isa.dx12::dx12-queue-execute *d3-dx12* num))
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
      (isa.dx12::dx12-queue-signal *d3-dx12* (isa.dx12::dx12-fence-slot (d3-payload fence)) value)
      +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_Wait: the queue waits for fence FENCE to reach VALUE; the
;; reference's fences are complete at once, so the wait raises the value (isa.dx12::dx12-queue-wait)
(defun d3-q-wait (this fence value)
  (declare (type u64 this fence value))
  (if (and (= (d3-kind-of this) +d3-k-queue+) (= (d3-kind-of fence) +d3-k-fence+))
      (isa.dx12::dx12-queue-wait *d3-dx12* (isa.dx12::dx12-fence-slot (d3-payload fence)) value)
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
      (isa.dx12::dx12-fence-set-value *d3-dx12* (isa.dx12::dx12-fence-slot (d3-payload this)) value)
      +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_fence_SetEventOnCompletion: the event EVENT is set once the fence
;; reaches VALUE. The fence is complete at once, so a value already reached sets the event now (the file object's
;; sync-event-set, as NtSetEvent does); a value not reached is refused (the fence would never signal here).
(defun d3-f-event (this value event)
  (declare (type u64 this value event))
  (cond ((/= (d3-kind-of this) +d3-k-fence+) +hr-e-invalidarg+)
        ((> value (isa.dx12::dx12-fence-completed *d3-dx12* (isa.dx12::dx12-fence-slot (d3-payload this))))
         (d3-refuse +d3-i-event+ "d3d12: ID3D12Fence::SetEventOnCompletion refused (E_NOTIMPL): a value the fence has not reached" +hr-e-notimpl+))
        (t (isa.dx12::dx12-fence-set-event *d3-dx12* (isa.dx12::dx12-fence-slot (d3-payload this)) event)
           (when (/= (obj-kind event) 0)
             (sync-event-set (obj-payload event))
             (thread-wake +wait-objects+ 0))
           0)))

;; [WINESRC] include/d3d12.idl, ID3D12GraphicsCommandList::SetMarker / BeginEvent / EndEvent: the debug markers (a name
;; and its data) change no output, so they return nothing and change nothing (the one-argument form: EndEvent)
(defun d3-marker (this)
  (declare (type u64 this))
  nil)

;; [WINESRC] include/d3d12.idl, ID3D12GraphicsCommandList::SetMarker / BeginEvent: the sized form (metadata, data, size)
(defun d3-marker-sized (this meta data size)
  (declare (type u64 this data) (type u32 meta size))
  nil)

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_Close: the list's recording ends
(defun d3-l-close (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-list+)
      (progn (isa.dx12::dx12-cmdlist-close *d3-dx12*) 0)
      +hr-e-invalidarg+))

;; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_Reset: recording starts again; an initial pipeline state
;; is refused
(defun d3-l-reset (this palloc pinit)
  (declare (type u64 this palloc pinit))
  (cond ((/= (d3-kind-of this) +d3-k-list+) +hr-e-invalidarg+)
        ((/= pinit 0)
         (d3-refuse +d3-i-linit+ "d3d12: ID3D12GraphicsCommandList::Reset refused (E_NOTIMPL): an initial pipeline state is not described" +hr-e-notimpl+))
        (t (isa.dx12::dx12-cmdlist-reset *d3-dx12*) 0)))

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
