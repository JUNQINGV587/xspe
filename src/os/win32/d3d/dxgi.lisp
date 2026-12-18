;;;; dxgi.lisp - the DXGI factory, adapter and swap chain of the Windows layer: the back buffers and the Present.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The swap chain is the one the presenter shows. Its back buffers are linear buffers of the dx12 description
;;;; (isa.dx12::dx12-register-resource, a buffer of width x height x 4 bytes); the bridge keeps the 2-D shape in its own
;;;; record (*d3-sc-d1*, the DXGI_SWAP_CHAIN_DESC1 of 48 bytes). Present shows the current back buffer through
;;;; w3d-hook-show (src/sys/win32/w32gfx) and advances the index.
;;;;
;;;; Facts: the structures are Wine's IDL (include/dxgi.idl, include/dxgi1_2.idl, include/dxgitype.idl, [WINESRC]); the
;;;; sizes are computed from those field orders, natural alignment. The behaviour is Wine's dlls/dxgi (factory.c,
;;;; adapter.c, swapchain.c, [WINESRC]); a function named without its file is recalled from memory *(unverified)*.

(in-package :os.win32)

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_EnumAdapters: adapter 0 is the adapter (one reference); any other index is
;; DXGI_ERROR_NOT_FOUND *(unverified: the exact function name)*. A null out pointer is E_INVALIDARG.
(defun d3-f-enum (this idx pp)
  (declare (type u64 this pp) (type u32 idx))
  (cond ((/= (d3-kind-of this) +d3-k-factory+) (d3-put pp 0) +hr-e-invalidarg+)
        ((= pp 0) +hr-e-invalidarg+)
        ((/= idx 0) (d3-put pp 0) +hr-dxgi-not-found+)
        (t (when (= *d3-adapter* 0)
             (setq *d3-adapter* (d3-new +d3-k-adapter+ 0 0)))
           (if (= *d3-adapter* 0)
               (progn (d3-put pp 0) +hr-e-outofmemory+)
               (progn (d3-put pp *d3-adapter*)
                      (d3-addref *d3-adapter*)
                      0)))))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_EnumAdapterByGpuPreference (and EnumWarpAdapter, EnumAdapterByLuid): the
;; adapter IDX of EnumAdapters1, given as the interface RIID; a null out pointer is DXGI_ERROR_INVALID_CALL
(defun d3-f-enum-as (this idx riid pp)
  (declare (type u64 this riid pp) (type u32 idx))
  (if (= pp 0)
      +hr-dxgi-invalid-call+
      (let ((r (d3-f-enum this idx pp)))
        (declare (type u64 r))
        (if (/= r 0)
            r
            (progn (d3-release *d3-adapter*)
                   (d3-qi *d3-adapter* riid pp))))))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_EnumAdapterByLuid: the adapter whose LUID (LowPart in the low 32 bits of
;; the value, HighPart above) is LUID, else DXGI_ERROR_NOT_FOUND
(defun d3-f-by-luid (this luid riid pp)
  (declare (type u64 this luid riid pp))
  (cond ((= pp 0) +hr-dxgi-invalid-call+)
        ((and (= (logand luid #xFFFFFFFF) (isa.dx12::dx12-state-adapter-luid-lo *d3-dx12*))
              (= (ash luid -32) (isa.dx12::dx12-state-adapter-luid-hi *d3-dx12*)))
         (d3-f-enum-as this 0 riid pp))
        (t +hr-dxgi-not-found+)))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_EnumAdapterByGpuPreference: the preference is not read, as Wine's (one
;; adapter here: named once when it is not DXGI_GPU_PREFERENCE_UNSPECIFIED)
(defun d3-f-by-pref (this idx pref riid pp)
  (declare (type u64 this riid pp) (type u32 idx pref))
  (when (/= pref 0)
    (d3-note +d3-i-gpupref+ "dxgi: EnumAdapterByGpuPreference: the preference is not read (one adapter)"))
  (d3-f-enum-as this idx riid pp))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_CheckFeatureSupport: DXGI_FEATURE_PRESENT_ALLOW_TEARING (0) is TRUE when
;; the size is a BOOL's; any other size or feature is DXGI_ERROR_INVALID_CALL
(defun d3-f-feature (feature data size)
  (declare (type u32 feature size) (type u64 data))
  (cond ((/= feature 0) +hr-dxgi-invalid-call+)
        ((/= size 4) +hr-dxgi-invalid-call+)
        (t (mem-write 32 data 1 :le) 0)))

;; [WINESRC] dlls/dxgi/adapter.c, dxgi_adapter_EnumOutputs: no output is described; the call is refused (E_NOTIMPL, named)
(defun d3-ad-outputs (this idx pp)
  (declare (type u64 this pp) (type u32 idx) (ignore this idx))
  (d3-put pp 0)
  (d3-refuse +d3-i-outputs+ "dxgi: IDXGIAdapter::EnumOutputs refused (E_NOTIMPL): no output is described" +hr-e-notimpl+))

;; the adapter's description words (DXGI_ADAPTER_DESC of 304 bytes, DXGI_ADAPTER_DESC1 of 312; include/dxgi.idl, [WINESRC]):
;; Description (128 UTF-16 units) "xspe", no vendor, device, subsystem, revision or memory, the LUID (the state's words) at
;; offset 296, and Flags at 304 (DESC1) zero
(defun d3-ad-fill (desc n)
  (declare (type u64 desc) (type u32 n))
  (dotimes (i (floor n 4))
    (mem-write 32 (+ desc (* 4 i)) 0 :le))
  (mem-write 16 desc 120 :le)
  (mem-write 16 (+ desc 2) 115 :le)
  (mem-write 16 (+ desc 4) 112 :le)
  (mem-write 16 (+ desc 6) 101 :le)
  (mem-write 32 (+ desc 296) (isa.dx12::dx12-state-adapter-luid-lo *d3-dx12*) :le)
  (mem-write 32 (+ desc 300) (isa.dx12::dx12-state-adapter-luid-hi *d3-dx12*) :le)
  nil)

(defconstant +d3-video-memory+ 0 "the adapter's dedicated video memory in bytes: none, as its descriptor's DedicatedVideoMemory (d3-ad-fill, zero)")

;; [WINESRC] dlls/dxgi/adapter.c, dxgi_adapter_GetDesc2 and GetDesc3: DXGI_ADAPTER_DESC2 and DESC3 (320 bytes: DESC1's,
;; then the two preemption granularities, zero as Wine's)
(defun d3-ad-desc3 (this desc)
  (declare (type u64 this desc))
  (cond ((/= (d3-kind-of this) +d3-k-adapter+) +hr-e-invalidarg+)
        ((= desc 0) +hr-e-invalidarg+)
        (t (d3-ad-fill desc 320) 0)))

;; [WINESRC] dlls/dxgi/adapter.c, dxgi_adapter_QueryVideoMemoryInfo; dlls/wined3d/directx.c,
;; wined3d_adapter_get_video_memory_info, its answer when D3DKMTQueryVideoMemoryInfo fails (no kernel graphics driver
;; is described here): DXGI_QUERY_VIDEO_MEMORY_INFO {Budget, CurrentUsage, AvailableForReservation,
;; CurrentReservation}; the local group's budget the adapter's memory, half of it for reservation, no use counted; the
;; non-local group all zero; a group above 1 E_INVALIDARG. A null INFO is E_INVALIDARG here (Wine writes through it)
(defun d3-ad-meminfo (group info)
  (declare (type u32 group) (type u64 info))
  (cond ((> group 1) +hr-e-invalidarg+)
        ((= info 0) +hr-e-invalidarg+)
        (t (dotimes (i 4) (mem-write 64 (+ info (* 8 i)) 0 :le))
           (when (= group 0)
             (mem-write 64 info +d3-video-memory+ :le)
             (mem-write 64 (+ info 16) (floor +d3-video-memory+ 2) :le))
           0)))

;; [WINESRC] dlls/dxgi/adapter.c, dxgi_adapter_RegisterVideoMemoryBudgetChangeNotificationEvent: a null event or cookie
;; is DXGI_ERROR_INVALID_CALL; else the event is kept by wined3d to be set at a change. The budget here never changes, so
;; the event is never set: the cookie is a count of the registrations
(defparameter *d3-budget-cookie* 0)
(declaim (type u32 *d3-budget-cookie*))
(defun d3-ad-budget-event (event cookie)
  (declare (type u64 event cookie))
  (if (or (= event 0) (= cookie 0))
      +hr-dxgi-invalid-call+
      (progn (setq *d3-budget-cookie* (wrap 32 (+ *d3-budget-cookie* 1)))
             (mem-write 32 cookie *d3-budget-cookie* :le)
             0)))

;; [WINESRC] dlls/dxgi/adapter.c, dxgi_adapter_GetDesc: DXGI_ADAPTER_DESC (304 bytes)
(defun d3-ad-desc (this desc)
  (declare (type u64 this desc))
  (cond ((/= (d3-kind-of this) +d3-k-adapter+) +hr-e-invalidarg+)
        ((= desc 0) +hr-e-invalidarg+)
        (t (d3-note +d3-i-adapter+ "dxgi: the adapter is named xspe with no vendor, no device and no memory (the bridge's choice, said once)")
           (d3-ad-fill desc 304)
           0)))

;; [WINESRC] dlls/dxgi/adapter.c, dxgi_adapter_GetDesc1: DXGI_ADAPTER_DESC1 (312 bytes, Flags zero)
(defun d3-ad-desc1 (this desc)
  (declare (type u64 this desc))
  (cond ((/= (d3-kind-of this) +d3-k-adapter+) +hr-e-invalidarg+)
        ((= desc 0) +hr-e-invalidarg+)
        (t (d3-note +d3-i-adapter+ "dxgi: the adapter is named xspe with no vendor, no device and no memory (the bridge's choice, said once)")
           (d3-ad-fill desc 312)
           0)))

;; the room for COUNT back buffers: the reference state has 32 resource slots
(defun d3-room-for (count)
  (declare (type u32 count))
  (>= (- 32 (isa.dx12::dx12-state-resource-count *d3-dx12*)) count))

;; T when a back buffer of the swap chain is still referenced (ResizeBuffers refuses then)
(defun d3-bufs-held ()
  (let ((held nil)
        (n (if (= *d3-sc-d1* 0) 0 (mem-read 32 (+ *d3-sc-d1* 28) :le))))
    (declare (type u32 n))
    (dotimes (i n)
      (when (and (/= (aref *d3-bufobj* i) 0)
                 (/= (mem-read 64 (+ (aref *d3-bufobj* i) 16) :le) 0))
        (setq held t)))
    held))

;; the COUNT back buffers of the swap chain's size (the width and height of *d3-sc-d1*): each a linear buffer of
;; width x height x 4 bytes, format R8G8B8A8_UNORM; its object is the buffer's COM object (d3dobj.lisp)
(defun d3-sc-buffers (count)
  (declare (type u32 count))
  (let ((w (mem-read 32 *d3-sc-d1* :le))
        (h (mem-read 32 (+ *d3-sc-d1* 4) :le)))
    (declare (type u32 w h))
    (dotimes (i count)
      (let* ((hd (isa.dx12::dx12-register-resource *d3-dx12* 1 (* w h 4) 1 1 1 +d3-dxgi-rgba8+ 0 0 1 0 0))
             (o (d3-new +d3-k-resource+ hd 0)))
        (declare (type u64 hd o))
        (setf (aref *d3-bufh* i) hd
              (aref *d3-bufobj* i) o)))
    nil))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_CreateSwapChain / CreateSwapChainForHwnd: one swap chain for the presenter.
;; The command queue is the device argument (D3D12 takes the queue); the format is R8G8B8A8_UNORM; a fullscreen swap
;; chain is refused; a size of 0 takes the gap size (named once); a BufferCount of 0 is 1 *(unverified)*.
(defun d3-sc-make (device hwnd width height fmt count swap scaling flags windowed pp)
  (declare (type u64 device hwnd pp) (type u32 width height fmt count swap scaling flags windowed))
  (let ((w width) (h height) (n count))
    (declare (type u32 w h n))
    (cond ((/= *d3-sc* 0)
           (d3-put pp 0)
           (d3-refuse +d3-i-sc2+ "dxgi: a second swap chain is refused (E_NOTIMPL): the presenter shows one" +hr-e-notimpl+))
          ((/= (d3-kind-of device) +d3-k-queue+) (d3-put pp 0) +hr-e-invalidarg+)
          ((= pp 0) +hr-e-invalidarg+)
          ((= hwnd 0) (d3-put pp 0) +hr-e-invalidarg+)
          ((/= fmt +d3-dxgi-rgba8+) (d3-put pp 0)
           (d3-refuse +d3-i-fmt+ "dxgi: a swap chain format other than R8G8B8A8_UNORM is refused (E_NOTIMPL): its element size is not described" +hr-e-notimpl+))
          ((= windowed 0) (d3-put pp 0)
           (d3-refuse +d3-i-windowed+ "dxgi: a fullscreen swap chain is refused (E_NOTIMPL): no display mode is set here" +hr-e-notimpl+))
          ((> n 16) (d3-put pp 0) +hr-e-invalidarg+)
          ((not (d3-room-for (if (= n 0) 1 n))) (d3-put pp 0)
           (d3-refuse +d3-i-bufres+ "dxgi: CreateSwapChain refused (E_NOTIMPL): the reference state has no room for the back buffers" +hr-e-notimpl+))
          (t (when (or (= w 0) (= h 0))
               (setq w +d3-gap-w+ h +d3-gap-h+)
               (d3-note +d3-i-size+ "dxgi: a swap chain of size 0 takes the gap size 1280 by 720 (the window's size is not read here)"))
             (when (= n 0) (setq n 1))
             (let ((d1 (d3-alloc 48))
                   (sc (d3-new +d3-k-swapchain+ 0 0)))
               (declare (type u64 d1 sc))
               (if (or (= d1 0) (= sc 0))
                   (progn (d3-put pp 0) +hr-e-outofmemory+)
                   (progn
                     (mem-write 32 d1 w :le)
                     (mem-write 32 (+ d1 4) h :le)
                     (mem-write 32 (+ d1 8) fmt :le)
                     (mem-write 32 (+ d1 12) 0 :le)
                     (mem-write 32 (+ d1 16) 1 :le)
                     (mem-write 32 (+ d1 20) 0 :le)
                     (mem-write 32 (+ d1 24) #x20 :le)
                     (mem-write 32 (+ d1 28) n :le)
                     (mem-write 32 (+ d1 32) scaling :le)
                     (mem-write 32 (+ d1 36) swap :le)
                     (mem-write 32 (+ d1 40) 0 :le)
                     (mem-write 32 (+ d1 44) flags :le)
                     (setq *d3-sc* sc
                           *d3-sc-d1* d1
                           *d3-sc-hwnd* hwnd
                           *d3-sc-idx* 0
                           *d3-sc-windowed* windowed)
                     (d3-sc-buffers n)
                     (d3-put pp sc)
                     (d3-addref sc)
                     0)))))))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_CreateSwapChain: the DXGI_SWAP_CHAIN_DESC (72 bytes; OutputWindow at 48,
;; Windowed at 56, SwapEffect at 60, Flags at 64)
(defun d3-f-swap-legacy (this device desc pp)
  (declare (type u64 this device desc pp))
  (cond ((/= (d3-kind-of this) +d3-k-factory+) (d3-put pp 0) +hr-e-invalidarg+)
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (d3-sc-make device
                       (mem-read 64 (+ desc 48) :le)
                       (mem-read 32 desc :le)
                       (mem-read 32 (+ desc 4) :le)
                       (mem-read 32 (+ desc 16) :le)
                       (mem-read 32 (+ desc 40) :le)
                       (mem-read 32 (+ desc 60) :le)
                       (mem-read 32 (+ desc 24) :le)
                       (mem-read 32 (+ desc 64) :le)
                       (mem-read 32 (+ desc 56) :le)
                       pp))))

;; [WINESRC] dlls/dxgi/factory.c, dxgi_factory_CreateSwapChainForHwnd: the DXGI_SWAP_CHAIN_DESC1 (48 bytes); a fullscreen
;; descriptor (its Windowed at 16) must be windowed; a restrict-to-output is refused
(defun d3-f-swap-hwnd (this device hwnd desc fs output pp)
  (declare (type u64 this device hwnd desc fs output pp))
  (cond ((/= (d3-kind-of this) +d3-k-factory+) (d3-put pp 0) +hr-e-invalidarg+)
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        ((/= output 0) (d3-put pp 0)
         (d3-refuse +d3-i-restrict+ "dxgi: CreateSwapChainForHwnd with a restrict-to-output refused (E_NOTIMPL): outputs are not described" +hr-e-notimpl+))
        (t (d3-sc-make device hwnd
                       (mem-read 32 desc :le)
                       (mem-read 32 (+ desc 4) :le)
                       (mem-read 32 (+ desc 8) :le)
                       (mem-read 32 (+ desc 28) :le)
                       (mem-read 32 (+ desc 36) :le)
                       (mem-read 32 (+ desc 32) :le)
                       (mem-read 32 (+ desc 44) :le)
                       (if (= fs 0) 1 (mem-read 32 (+ fs 16) :le))
                       pp))))

;; [WINESRC] dlls/dxgi/factory.c, CreateDXGIFactory / CreateDXGIFactory1: a factory object; the payload is 1 for the
;; factory 1 interfaces, which are given only then
(defun d3-create-factory (riid pp extended)
  (declare (type u64 riid pp) (type u32 extended))
  (let ((o (d3-new +d3-k-factory+ extended 0)))
    (declare (type u64 o))
    (if (= o 0)
        (progn (d3-put pp 0) +hr-e-outofmemory+)
        (d3-qi o riid pp))))

;; [WINESRC] dlls/dxgi/factory.c, CreateDXGIFactory2: the flags are not read (DXGI_CREATE_FACTORY_DEBUG has no effect
;; here, named once); the factory is the factory 1 one
(defun d3-create-factory2 (flags riid factory)
  (declare (type u32 flags) (type u64 riid factory))
  (when (/= flags 0)
    (d3-note +d3-i-flags+ "dxgi: CreateDXGIFactory2 flags are not read (no debug layer is described)"))
  (d3-create-factory riid factory 1))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_GetBuffer: back buffer IDX with a reference for the IID (the buffer's
;; interface is ID3D12Resource, as D3D12 takes it); an index past the count is DXGI_ERROR_INVALID_CALL
(defun d3-sc-buffer (this idx riid pp)
  (declare (type u64 this riid pp) (type u32 idx))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) (d3-put pp 0) +hr-e-invalidarg+)
        ((>= idx (mem-read 32 (+ *d3-sc-d1* 28) :le)) (d3-put pp 0) +hr-dxgi-invalid-call+)
        (t (d3-qi (aref *d3-bufobj* idx) riid pp))))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_Present: the current back buffer is shown; SyncInterval above 4 is
;; DXGI_ERROR_INVALID_CALL; DXGI_PRESENT_TEST (1) shows nothing and is S_OK; other flags change no picture and are named
;; once; the buffer must be R8G8B8A8_UNORM. The index advances over the count.
(defun d3-sc-present (this sync flags)
  (declare (type u64 this) (type u32 sync flags))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        ((> sync 4) +hr-dxgi-invalid-call+)
        ((/= (logand flags 1) 0) 0)
        ((/= (mem-read 32 (+ *d3-sc-d1* 8) :le) +d3-dxgi-rgba8+)
         (d3-refuse +d3-i-pfmt+ "dxgi: Present of a buffer other than R8G8B8A8_UNORM is refused (E_NOTIMPL)" +hr-e-notimpl+))
        (t (when (/= (logand flags (lognot 1)) 0)
             (d3-note +d3-i-pflags+ "dxgi: Present flags other than DXGI_PRESENT_TEST change no picture here (named once)"))
           (let* ((w (mem-read 32 *d3-sc-d1* :le))
                  (h (mem-read 32 (+ *d3-sc-d1* 4) :le))
                  (n (mem-read 32 (+ *d3-sc-d1* 28) :le))
                  (gva (isa.dx12::dx12-resource-gpu-va *d3-dx12* (aref *d3-bufh* *d3-sc-idx*))))
             (declare (type u32 w h n) (type u64 gva))
             (setq *d3-presents* (wrap 64 (+ *d3-presents* 1)))
             (setq *d3-shown* (wrap 64 (+ *d3-shown* (w3d-hook-show gva w h +d3-surface-rgba8+))))
             (setq *d3-sc-idx* (mod (+ *d3-sc-idx* 1) n))
             0))))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain1_Present1: the present parameters (dirty and scroll rectangles) change
;; no picture here: named once, then Present
(defun d3-sc-present1 (this sync flags params)
  (declare (type u64 this params) (type u32 sync flags))
  (when (/= params 0)
    (d3-note +d3-i-params+ "dxgi: Present1 parameters are not read (no dirty or scroll rectangle is described; named once)"))
  (d3-sc-present this sync flags))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_GetFullscreenState: a windowed swap chain (FALSE, no target)
(defun d3-sc-get-full (this pfull ptarget)
  (declare (type u64 this pfull ptarget))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        (t (when (/= pfull 0) (mem-write 32 pfull 0 :le))
           (when (/= ptarget 0) (mem-write 64 ptarget 0 :le))
           0)))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_SetFullscreenState: FALSE (windowed) is S_OK; TRUE is refused (no
;; display mode is set here)
(defun d3-sc-set-full (this full target)
  (declare (type u64 this target) (type u32 full))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        ((= full 0) 0)
        (t (d3-refuse +d3-i-full+ "dxgi: SetFullscreenState(TRUE) refused (E_NOTIMPL): no display mode is set here" +hr-e-notimpl+))))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_GetDesc: DXGI_SWAP_CHAIN_DESC (72 bytes, from the record)
(defun d3-sc-desc (this desc)
  (declare (type u64 this desc))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        ((= desc 0) +hr-e-invalidarg+)
        (t (let ((d *d3-sc-d1*))
             (declare (type u64 d))
             (dotimes (i 18) (mem-write 32 (+ desc (* 4 i)) 0 :le))
             (mem-write 32 desc (mem-read 32 d :le) :le)
             (mem-write 32 (+ desc 4) (mem-read 32 (+ d 4) :le) :le)
             (mem-write 32 (+ desc 16) (mem-read 32 (+ d 8) :le) :le)
             (mem-write 32 (+ desc 24) (mem-read 32 (+ d 32) :le) :le)
             (mem-write 32 (+ desc 28) (mem-read 32 (+ d 16) :le) :le)
             (mem-write 32 (+ desc 32) (mem-read 32 (+ d 20) :le) :le)
             (mem-write 32 (+ desc 36) (mem-read 32 (+ d 24) :le) :le)
             (mem-write 32 (+ desc 40) (mem-read 32 (+ d 28) :le) :le)
             (mem-write 64 (+ desc 48) *d3-sc-hwnd* :le)
             (mem-write 32 (+ desc 56) *d3-sc-windowed* :le)
             (mem-write 32 (+ desc 60) (mem-read 32 (+ d 36) :le) :le)
             (mem-write 32 (+ desc 64) (mem-read 32 (+ d 44) :le) :le)
             0))))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain1_GetDesc1: DXGI_SWAP_CHAIN_DESC1 (48 bytes): a copy of the record
(defun d3-sc-desc1 (this desc)
  (declare (type u64 this desc))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        ((= desc 0) +hr-e-invalidarg+)
        (t (let ((d *d3-sc-d1*))
             (declare (type u64 d))
             (dotimes (i 12)
               (mem-write 32 (+ desc (* 4 i)) (mem-read 32 (+ d (* 4 i)) :le) :le))
             0))))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_ResizeBuffers: the buffers are replaced. A back buffer still referenced
;; is DXGI_ERROR_INVALID_CALL. A count of 0 or a format of 0 keeps the current one; a size of 0 keeps the current size
;; (named once); the flags are not read (named once); the new buffers take room, the old slots are not reused (named once).
(defun d3-sc-resize (this count w h fmt flags)
  (declare (type u64 this) (type u32 count w h fmt flags))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        ((d3-bufs-held) +hr-dxgi-invalid-call+)
        ((and (/= fmt 0) (/= fmt +d3-dxgi-rgba8+))
         (d3-refuse +d3-i-fmt+ "dxgi: ResizeBuffers to a format other than R8G8B8A8_UNORM is refused (E_NOTIMPL)" +hr-e-notimpl+))
        (t (let* ((n (if (= count 0) (mem-read 32 (+ *d3-sc-d1* 28) :le) count))
                  (nw (if (or (= w 0) (= h 0)) (mem-read 32 *d3-sc-d1* :le) w))
                  (nh (if (or (= w 0) (= h 0)) (mem-read 32 (+ *d3-sc-d1* 4) :le) h)))
             (declare (type u32 n nw nh))
             (cond ((> n 16) +hr-e-invalidarg+)
                   ((not (d3-room-for n))
                    (d3-refuse +d3-i-bufres+ "dxgi: ResizeBuffers refused (E_NOTIMPL): the reference state has no room for the back buffers" +hr-e-notimpl+))
                   (t (when (/= flags 0)
                        (d3-note +d3-i-rflags+ "dxgi: ResizeBuffers flags are not read (no mode switch is described; named once)"))
                      (when (or (= w 0) (= h 0))
                        (d3-note +d3-i-rsize+ "dxgi: ResizeBuffers of size 0 keeps the current size (named once)"))
                      (d3-note +d3-i-rslot+ "dxgi: ResizeBuffers: the old back buffers' resource slots are not reused (named once)")
                      (mem-write 32 *d3-sc-d1* nw :le)
                      (mem-write 32 (+ *d3-sc-d1* 4) nh :le)
                      (mem-write 32 (+ *d3-sc-d1* 28) n :le)
                      (setq *d3-sc-idx* 0)
                      (d3-sc-buffers n)
                      0))))))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain_GetHwnd: the window the swap chain was made for
(defun d3-sc-hwnd (this phwnd)
  (declare (type u64 this phwnd))
  (cond ((/= (d3-kind-of this) +d3-k-swapchain+) +hr-e-invalidarg+)
        ((= phwnd 0) +hr-e-invalidarg+)
        (t (mem-write 64 phwnd *d3-sc-hwnd* :le)
           0)))

;; [WINESRC] dlls/dxgi/swapchain.c, dxgi_swapchain3_GetCurrentBackBufferIndex: the index of the current back buffer
(defun d3-sc-index (this)
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-swapchain+)
      (wrap 32 *d3-sc-idx*)
      0))
