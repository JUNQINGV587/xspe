;;;; d3dobj.lisp - the Direct3D 12 and DXGI COM objects of the Windows layer: guest objects, refusals, the state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A program's d3d12.dll and dxgi.dll calls land here (README.md, "Direct3D 12 and DXGI"). Each COM object is a block of
;;;; the title's memory, 32 bytes: word 0 its vtable (d3dvt.lisp), word 1 its payload (the tagged handle of the object in
;;;; the reference state, or a flag), word 2 its reference count. The reference state is the dx12 description's record
;;;; (src/isa/dx12: dx12-state and its value-taking cores), one per process; the abstract graphics state is core:gfx
;;;; (src/core/gfx/gfx.lisp); the frame hooks w3d-hook-clear and w3d-hook-show are src/sys/win32/gpu's.
;;;;
;;;; Facts: the vtable slots and the interface IDs are Wine's IDL (include/d3d12.idl, include/dxgi.idl,
;;;; include/dxgi1_2.idl, include/dxgi1_4.idl; [WINESRC]), and the behaviour is cited where each function is. Objects are
;;;; never freed: Release counts down and frees nothing, as the Xbox bridge does (src/os/xbox/hle/xcom.lisp).
;;;;
;;;; Copied from this project's Xbox bridge (GPL-3.0-or-later, the same behaviour): D3-REFUSE (xd3d12.lisp's xd3-refuse)
;;;; and D3-GUID-IS and its words (xcom.lisp's guid-words, xwinrt.lisp's guid-is).
;;;;
;;;; Refusals: a method the bridge does not serve is counted, named once with say, and returns the HRESULT its interface
;;;; gives for E_NOTIMPL (or nothing, for a void method). Indices 0..128 are the generated ones (dll/d3d12.lisp and
;;;; dll/dxgi.lisp); 480..517 are the bridge's own (the constants below).

(in-package :os.win32)

;; HRESULTs ([WINESRC] include/winerror.h: E_NOTIMPL 80004001h, E_NOINTERFACE 80004002h, E_POINTER 80004003h,
;; E_FAIL 80004005h, E_OUTOFMEMORY 8007000Eh, E_INVALIDARG 80070057h, DXGI_ERROR_INVALID_CALL 887A0001h,
;; DXGI_ERROR_NOT_FOUND 887A0002h, DXGI_ERROR_UNSUPPORTED 887A0004h, DXGI_ERROR_SDK_COMPONENT_MISSING 887A002Dh)
(defconstant +hr-e-notimpl+ #x80004001)
(defconstant +hr-e-nointerface+ #x80004002)
(defconstant +hr-e-pointer+ #x80004003)
(defconstant +hr-e-fail+ #x80004005)
(defconstant +hr-e-outofmemory+ #x8007000E)
(defconstant +hr-e-invalidarg+ #x80070057)
(defconstant +hr-s-false+ 1)
(defconstant +hr-dxgi-invalid-call+ #x887A0001)
(defconstant +hr-dxgi-not-found+ #x887A0002)
(defconstant +hr-dxgi-unsupported+ #x887A0004)
(defconstant +hr-dxgi-sdk-missing+ #x887A002D)

(defconstant +d3-nref+ 864)
(defconstant +d3-chunk+ 65536)
(defconstant +d3-obj-size+ 32)
(defconstant +d3-kinds+ 20)
;; the object kinds: the index of each in d3dvt.lisp's D3-VT-MAKE, and in the vtable cache
(defconstant +d3-k-device+ 0)
(defconstant +d3-k-queue+ 1)
(defconstant +d3-k-fence+ 2)
(defconstant +d3-k-allocator+ 3)
(defconstant +d3-k-list+ 4)
(defconstant +d3-k-heap+ 5)
(defconstant +d3-k-resource+ 6)
(defconstant +d3-k-factory+ 7)
(defconstant +d3-k-adapter+ 8)
(defconstant +d3-k-swapchain+ 9)
(defconstant +d3-k-d11device+ 10)            ; D3D11On12's ID3D11Device5 (d3d11.lisp), its payload the D3D12 device
(defconstant +d3-k-d11context+ 11)           ; its immediate ID3D11DeviceContext4, its payload the D3D11 device
(defconstant +d3-k-on12+ 12)                 ; its ID3D11On12Device2, its payload the D3D11 device
(defconstant +d3-k-dxgidev+ 13)              ; its IDXGIDevice3, its payload the D3D11 device
(defconstant +d3-k-blob+ 14)                 ; ID3DBlob (d3droot.lisp), its payload the blob's record (the data, the size)
(defconstant +d3-k-rootsig+ 15)              ; ID3D12RootSignature (d3droot.lisp), its payload the parsed description's record
(defconstant +d3-k-pso+ 16)                  ; ID3D12PipelineState (d3dpso.lisp), its payload its record
(defconstant +d3-k-queryheap+ 17)            ; ID3D12QueryHeap (d3droot.lisp), its payload its record (type, count, node mask)
(defconstant +d3-k-cmdsig+ 18)               ; ID3D12CommandSignature (d3droot.lisp), its payload its record (the arguments)
(defconstant +d3-k-memheap+ 19)              ; ID3D12Heap (d3droot.lisp), its payload its record (the desc and the memory)
(defconstant +d3-k-none+ 99)
(defconstant +d3-rtv-kind+ 4)                ; the view kinds of dx12-view-put (defdx12.lisp)
(defconstant +d3-dxgi-rgba8+ 28)             ; DXGI_FORMAT_R8G8B8A8_UNORM ([WINESRC] include/dxgiformat.idl)
(defconstant +d3-surface-rgba8+ #x13000)     ; texfmt a8b8g8r8 (src/core/texfmt.lisp), the guest surface of format 28
(defconstant +d3-buffers-max+ 16)            ; DXGI_MAX_SWAP_CHAIN_BUFFERS ([WINESRC] include/dxgi.idl:318)
(defconstant +d3-gap-w+ 1280)                ; the gap: a swap chain of size 0 (the window's size is not read here)
(defconstant +d3-gap-h+ 720)

;; the bridge's own refusal indices (the generated ones are below 129)
(defconstant +d3-i-debug+ 480)               ; D3D12GetDebugInterface: no debug layer
(defconstant +d3-i-flags+ 481)               ; CreateDXGIFactory2: flags are not read
(defconstant +d3-i-restrict+ 482)            ; CreateSwapChainForHwnd: a restrict-to-output is not described
(defconstant +d3-i-stereo+ 483)              ; a stereo swap chain
(defconstant +d3-i-sc2+ 484)                 ; a second swap chain (the presenter shows one)
(defconstant +d3-i-pflags+ 485)              ; Present: a flag other than DXGI_PRESENT_TEST
(defconstant +d3-i-params+ 486)              ; Present1: the present parameters are ignored
(defconstant +d3-i-size+ 487)                ; a swap chain of size 0: the gap size 1280 by 720
(defconstant +d3-i-qtype+ 488)               ; CreateCommandQueue: a queue type other than DIRECT
(defconstant +d3-i-q2+ 489)                  ; a second command queue
(defconstant +d3-i-ltype+ 490)               ; CreateCommandList: a list type other than DIRECT
(defconstant +d3-i-l2+ 491)                  ; a second command list
(defconstant +d3-i-linit+ 492)               ; a list with an initial pipeline state (Create or Reset)
(defconstant +d3-i-heaps+ 493)               ; the 17th descriptor heap (the reference has 16)
(defconstant +d3-i-fence+ 494)               ; the 33rd fence (the reference has 32)
(defconstant +d3-i-tex+ 495)                 ; a committed texture of a format with no element size here
(defconstant +d3-i-event+ 498)               ; SetEventOnCompletion with no event for a value not reached (a blocking wait)
(defconstant +d3-i-cfmt+ 499)                ; a clear of a format other than DXGI_FORMAT_R8G8B8A8_UNORM
(defconstant +d3-i-cnobuf+ 500)              ; a clear of a resource that is no swap chain buffer
(defconstant +d3-i-cnotrt+ 501)              ; a clear of a handle that is no render target view
(defconstant +d3-i-pfmt+ 502)                ; a present of a buffer that is not R8G8B8A8_UNORM
(defconstant +d3-i-full+ 503)                ; SetFullscreenState(TRUE): no display mode is set here
(defconstant +d3-i-outputs+ 504)             ; EnumOutputs: no output is described
(defconstant +d3-i-feature+ 505)             ; CheckFeatureSupport: a feature other than FEATURE_LEVELS
(defconstant +d3-i-windowed+ 506)            ; a fullscreen description: only windowed swap chains
(defconstant +d3-i-bufres+ 507)              ; the swap chain's buffers: no room in the reference state
(defconstant +d3-i-view+ 508)                ; a view or a copy: the view table is full or the arguments are out of range
(defconstant +d3-i-adapter+ 509)             ; the adapter is named xspe with no vendor and no memory (a choice, said once)
(defconstant +d3-i-rsize+ 510)               ; ResizeBuffers with a size of 0: the current size is kept
(defconstant +d3-i-dev2+ 511)                ; a second device (the reference state is one record)
(defconstant +d3-i-badobj+ 512)              ; a method on an object of another kind, or a parameter that is no object
(defconstant +d3-i-fmt+ 513)                 ; a swap chain format whose element size is not described
(defconstant +d3-i-rflags+ 514)              ; ResizeBuffers: the flags are not read
(defconstant +d3-i-rslot+ 515)               ; ResizeBuffers: the old buffers' resource slots are not reused
(defconstant +d3-i-heaptype+ 516)            ; GetDescriptorHandleIncrementSize: a heap type out of range
(defconstant +d3-i-kind+ 517)                ; CreateCommandAllocator or CreateCommittedResource: a heap type out of range
(defconstant +d3-i-custom+ 524)              ; Map of a resource on a CUSTOM heap: its CPU page property is not described
(defconstant +d3-i-fevfull+ 526)             ; SetEventOnCompletion: the table of waiting events is full
(defconstant +d3-i-msaa+ 525)                ; MULTISAMPLE_QUALITY_LEVELS above one sample: no multisample resource is described
(defconstant +d3-i-gpupref+ 518)             ; EnumAdapterByGpuPreference: the preference is not read (one adapter)
(defconstant +d3-i-adchg+ 519)               ; RegisterAdaptersChangedEvent and Unregister: no adapter change is described
(defconstant +d3-i-d11own+ 522)              ; D3D11CreateDevice(AndSwapChain): a D3D11 device of its own
(defconstant +d3-i-dxdev+ 523)               ; IDXGIDevice: CreateSurface, residency, priority, offers
(defconstant +d3-i-d11two+ 521)              ; D3D11On12CreateDevice: a second D3D11 device
(defconstant +d3-i-protect+ 520)             ; RegisterHardwareContentProtectionTeardownStatusEvent: no content protection
;; the refusals of the root signatures, heaps, query heaps and command signatures (d3droot.lisp, d3dpso.lisp)
(defconstant +d3-i-placed+ 580)              ; CreatePlacedResource at an offset not aligned to the placement alignment (vkd3d: FIXME)
(defconstant +d3-i-alloc-fmt+ 581)           ; GetResourceAllocationInfo of a texture format with no element size here
(defconstant +d3-i-qso+ 582)                 ; CreateQueryHeap of SO_STATISTICS (transform feedback; vkd3d: E_NOTIMPL)
(defconstant +d3-i-sererr+ 583)              ; a serializer's failure with an error blob asked: the message text is not made
(defconstant +d3-i-cached+ 584)              ; ID3D12PipelineState::GetCachedBlob: no cached blob is kept
;; the recorded commands (d3dcmd.lisp)
(defconstant +d3-i-cmdfull+ 550)             ; a command list's stream is full (1000 records) or has no memory: not recorded
(defconstant +d3-i-cmdclosed+ 551)           ; a command recorded into a list that is not recording: not recorded
(defconstant +d3-i-cpyres+ 552)              ; a copy whose locations do not match their resources (a buffer, a texture, a null)
(defconstant +d3-i-cpyrange+ 553)            ; a copy past the end of its resource, or an empty box (not copied)
(defconstant +d3-i-cpyfmt+ 554)              ; a copy of a format or description not described (compressed, multisampled, pitch)
(defconstant +d3-i-cpyover+ 555)             ; a copy within one resource whose ranges cross (not copied)
(defconstant +d3-i-cleardsv+ 556)            ; ClearDepthStencilView: a handle that is no DSV, a format not described, no rectangles
(defconstant +d3-i-clearres+ 557)            ; ClearDepthStencilView of a view whose resource is no texture
(defconstant +d3-i-state+ 558)               ; a state call recorded as list state: no draw or dispatch reads it yet (named once)
(defconstant +d3-i-exec+ 559)                ; ExecuteCommandLists: an object that is no list, or a list still recording (skipped)
(defconstant +d3-i-dsvmip+ 560)              ; ClearDepthStencilView: the view's mip and slice are not read (subresource 0 cleared)
(defconstant +d3-i-resolve+ 561)             ; ResolveSubresource: a multisampled resource or another format or size (not resolved)
(defconstant +d3-i-viewdst+ 530)             ; a view or a copy: the handle is no descriptor of a live heap (ignored; d3ddesc.lisp)
(defconstant +d3-i-viewres+ 531)             ; a view: the resource object is no resource (ignored)
(defconstant +d3-i-viewbuf+ 532)             ; a buffer, or a NULL resource, with a NULL desc: no default view, cleared (as vkd3d)
(defconstant +d3-i-viewdim+ 533)             ; a buffer view whose ViewDimension is not BUFFER: cleared (as vkd3d)
(defconstant +d3-i-cbv+ 534)                 ; a CBV with a NULL desc or a size not a multiple of 256: cleared (as vkd3d)
(defconstant +d3-i-copyrec+ 535)             ; a copy of a handle that is no descriptor of a live heap (not copied)
(defconstant +d3-i-copyheap+ 536)            ; CopyDescriptors of a RTV or DSV heap type: not described (as vkd3d)
(defconstant +d3-i-rtvnull+ 537)             ; a RTV or DSV of a NULL resource: cleared (vkd3d's FIXME)
(defconstant +d3-i-rtvdepth+ 538)            ; a RTV of a depth format: cleared (as vkd3d)
(defconstant +d3-i-dsvfmt+ 539)              ; a DSV of a 3D texture or a format with no depth aspect: cleared (as vkd3d)
(defconstant +d3-i-smpnull+ 540)             ; a sampler with a NULL desc: cleared (as vkd3d)
(defconstant +d3-i-smpmem+ 541)              ; a sampler: no memory for its desc (cleared)
(defconstant +d3-i-uavcnt+ 542)              ; a UAV's counter resource with a NULL resource or a texture: ignored (as vkd3d)
;; the pipeline state refusals (d3dpso.lisp)
(defconstant +d3-i-pso-so+ 600)              ; a StreamOutput with entries: the declaration is not copied
(defconstant +d3-i-pso-root+ 601)            ; no root signature: the embedded RTS0 is not parsed
(defconstant +d3-i-pso-rtfmt+ 603)           ; a render target format with no element size in the table
(defconstant +d3-i-pso-msaa+ 604)            ; a sample count above one: no multisample pipeline
(defconstant +d3-i-pso-elems+ 605)           ; more than 32 input elements: the extra ones are ignored (noted)
(defconstant +d3-i-pso-rts+ 606)             ; more than 8 render targets: the extra formats are ignored (noted)
(defconstant +d3-i-pso-bytes+ 607)           ; a shader bytecode above one chunk (64 KiB): not copied
(defconstant +d3-i-pso-name+ 608)            ; an input element's semantic name of 256 bytes or more
(defconstant +d3-i-pso-view+ 609)            ; a view instancing subobject: not described
(defconstant +d3-i-pso-bounds+ 610)          ; a depth bounds test: the device feature is not described
(defconstant +d3-i-pso-cache+ 611)           ; a cached blob: copied by vkd3d, not read (noted)
(defconstant +d3-i-pso-ilfmt+ 612)           ; an input element's format with no element size in the table
(defconstant +d3-i-pso-dsvfmt+ 613)          ; a DSV format with no element size in the table

(declaim (type (simple-array u32 (864)) *d3-refused*)
         (type (simple-array u8 (864)) *d3-said*)
         (type (simple-array u64 (20)) *d3-vts*)
         (type u64 *d3-chunk-next* *d3-chunk-end* *d3-dev* *d3-adapter* *d3-sc* *d3-sc-d1* *d3-sc-hwnd*
               *d3-presents* *d3-shown*)
         (type u32 *d3-ndev* *d3-res-why* *d3-sc-idx* *d3-sc-windowed*))
;; the reference state the cores act on (src/isa/dx12): one record per process, made at load and at a boot; the abstract
;; graphics state the clears write (core:gfx): the frame hooks show the pictures (src/sys/win32/gpu)
(defparameter *d3-dx12* (isa.dx12::make-dx12-state))
(defparameter *d3-gfx* (make-gfx))
(defparameter *d3-refused* (make-array 864 :element-type 'u32 :initial-element 0))
(defparameter *d3-said* (make-array 864 :element-type 'u8 :initial-element 0))
(defparameter *d3-vts* (make-array 20 :element-type 'u64 :initial-element 0))
(defparameter *d3-res-why* 0)               ; why d3-res-make made no record (d3dres.lisp): 1 the format, 2 memory
(defparameter *d3-d11dev* 0)                ; D3D11On12's device, its immediate context and its ID3D11On12Device (d3d11.lisp)
(defparameter *d3-d11ctx* 0)
(defparameter *d3-on12* 0)
(defparameter *d3-dxgidev* 0)              ; its IDXGIDevice3, and that device's maximum frame latency
(defparameter *d3-latency* 3)
(defparameter *d3-d11-level* 0)             ; the feature level D3D11On12CreateDevice chose, and its flags
(defparameter *d3-d11-flags* 0)
(declaim (type u64 *d3-d11dev* *d3-d11ctx* *d3-on12* *d3-dxgidev*) (type u32 *d3-d11-level* *d3-d11-flags* *d3-latency*))
(defparameter *d3-chunk-next* 0)            ; the next free byte of the current chunk of the title's memory
(defparameter *d3-chunk-end* 0)
(defparameter *d3-dev* 0)                   ; the device object (0: none yet)
(defparameter *d3-ndev* 0)
(defparameter *d3-adapter* 0)               ; the adapter object, made at the first EnumAdapters
;; the one swap chain: its object, its DXGI_SWAP_CHAIN_DESC1 (a 48-byte block of the title's memory), the window,
;; the index of the current back buffer, whether it is windowed, the back buffers' tagged handles and objects
(defparameter *d3-sc* 0)
(defparameter *d3-sc-d1* 0)
(defparameter *d3-sc-hwnd* 0)
(defparameter *d3-sc-idx* 0)
(defparameter *d3-sc-windowed* 1)
(defparameter *d3-presents* 0)              ; the frames shown by the presenter hook
(defparameter *d3-shown* 0)
(defparameter *d3-bufh* (make-array 16 :element-type 'u64 :initial-element 0))
(defparameter *d3-bufobj* (make-array 16 :element-type 'u64 :initial-element 0))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun d3-guid-words (s)
    "the four little-endian u32 words of the GUID text S (8-4-4-4-12): Data1, Data2 | Data3 << 16, Data4 (xcom.lisp's guid-words)"
    (let* ((h (remove #\- s))
           (b (loop for i from 0 below 32 by 2 collect (parse-integer h :start i :end (+ i 2) :radix 16)))
           (d1 (+ (ash (nth 0 b) 24) (ash (nth 1 b) 16) (ash (nth 2 b) 8) (nth 3 b)))
           (d2 (+ (ash (nth 4 b) 8) (nth 5 b)))
           (d3 (+ (ash (nth 6 b) 8) (nth 7 b))))
      (list d1 (+ d2 (ash d3 16))
            (+ (nth 8 b) (ash (nth 9 b) 8) (ash (nth 10 b) 16) (ash (nth 11 b) 24))
            (+ (nth 12 b) (ash (nth 13 b) 8) (ash (nth 14 b) 16) (ash (nth 15 b) 24))))))

; [WINESRC] include/unknwn.idl: a GUID is compared word by word (IsEqualGUID); xspe's own macro over d3-guid-words
(defmacro d3-guid-is (p text)
  "the GUID at guest address P is the GUID TEXT (a literal)"
  (destructuring-bind (a b c d) (d3-guid-words text)
    `(let ((g ,p))
       (declare (type u64 g))
       (and (= (mem-read 32 g :le) ,a) (= (mem-read 32 (+ g 4) :le) ,b)
            (= (mem-read 32 (+ g 8) :le) ,c) (= (mem-read 32 (+ g 12) :le) ,d)))))

; xspe's own: the thunk address of a virtual DLL export (nt/dispatch.lisp); the Xbox bridge's xd3-thunk has the same form
(defmacro d3-thunk (dll name)
  "the thunk address of the virtual DLL DLL's function NAME (literals): +thunk-base+ + 16 * its index (dispatch.lisp)"
  `(+ +thunk-base+ (* 16 (hle-resolve ,(import-key-of dll name)))))

; xspe's own: the active dx12 model's feature level (src/isa/dx12/model/fl12_0.lisp), read at build time
(defmacro d3-model-level ()
  "the feature level of the active dx12 model (src/isa/dx12/model: :feature-level), read at build time"
  (model-prop (isa-model 'isa.dx12::dx12) :feature-level))

; xspe's own: a property and a feature of the active dx12 model, read at build time
(defmacro d3-model-prop (key)
  "the property KEY of the active dx12 model (src/isa/dx12/model), read at build time"
  (model-prop (isa-model 'isa.dx12::dx12) key))
(defmacro d3-model-has (feature)
  "1 when the active dx12 model has FEATURE (its :features), else 0, read at build time"
  (if (member feature (model-features (isa-model 'isa.dx12::dx12))) 1 0))

; xspe's own refusal: the Xbox bridge's xd3-refuse (xd3d12.lisp), the same behaviour; no Wine form
(defmacro d3-refuse (idx text value)
  "count a refusal of IDX, name it once with TEXT (a literal), -> VALUE (xd3d12.lisp's xd3-refuse)"
  `(progn (setf (aref *d3-refused* ,idx) (wrap 32 (+ (aref *d3-refused* ,idx) 1)))
          (when (= (aref *d3-said* ,idx) 0)
            (setf (aref *d3-said* ,idx) 1)
            (say 0 ,text))
          ,value))

; xspe's own note of a choice the bridge makes (not a refusal); the same counting as d3-refuse
(defmacro d3-note (idx text)
  "a choice the bridge makes (not a refusal): counted and named once with TEXT (a literal)"
  `(progn (setf (aref *d3-refused* ,idx) (wrap 32 (+ (aref *d3-refused* ,idx) 1)))
          (when (= (aref *d3-said* ,idx) 0)
            (setf (aref *d3-said* ,idx) 1)
            (say 0 ,text))
          nil))

;;; ---- the title's memory: a bump allocator for the objects and the vtables, kept for the process ----------

; xspe's own bump allocator over vm-alloc (nt/vm.lisp), 16-byte aligned; objects are never freed
(defun d3-alloc (n)
  "N bytes (at most a chunk; 16-byte aligned) of zeroed guest memory -> the address, 0 when there is none"
  (declare (type u64 n))
  (when (or (= *d3-chunk-next* 0) (> (+ (logand (+ *d3-chunk-next* 15) (lognot 15)) n) *d3-chunk-end*))
    (let ((c (vm-alloc +d3-chunk+)))
      (declare (type u64 c))
      (setq *d3-chunk-next* c
            *d3-chunk-end* (if (= c 0) 0 (+ c +d3-chunk+)))))
  (let ((p (logand (+ *d3-chunk-next* 15) (lognot 15))))
    (declare (type u64 p))
    (if (> (+ p n) *d3-chunk-end*)
        0
        (progn (setq *d3-chunk-next* (+ p n)) p))))

; xspe's own: writes slot K of a vtable (include/d3d12.idl and include/dxgi.idl give the order)
(defun d3-slot (v k addr)
  "the vtable V's slot K holds ADDR"
  (declare (type u64 v addr) (type u32 k))
  (mem-write 64 (+ v (* 8 k)) addr :le)
  nil)

; xspe's own: an out pointer receives a word when it is not null (COM out parameters, include/unknwn.idl)
(defun d3-put (out v)
  "the word V written to the out-pointer OUT when it is not null"
  (declare (type u64 out v))
  (when (/= out 0) (mem-write 64 out v :le))
  nil)

;;; ---- objects: [vtable, payload, references] ----------------------------------------------------------------

; xspe's own: the vtable of a kind, built once by d3-vt-make (d3dvt.lisp)
(defun d3-vt (kind)
  "the vtable of KIND, made at its first use (d3dvt.lisp) -> its address, 0 when the heap has none"
  (declare (type u32 kind))
  (when (= (aref *d3-vts* kind) 0)
    (setf (aref *d3-vts* kind) (d3-vt-make kind)))
  (aref *d3-vts* kind))

; xspe's own: a COM object of 32 bytes, [vtable, payload, references] (include/unknwn.idl layout)
;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_descriptor_heap_GetCPUDescriptorHandleForHeapStart; device.c,
;; d3d12_device_GetAdapterLuid: a COM method that returns a struct (an 8-byte handle or LUID too) takes the caller's place
;; after THIS (MSVC's x64 member function return, WIDL_EXPLICIT_AGGREGATE_RETURNS), writes it and returns the place
(defun d3-struct-out (out v)
  "the 8-byte struct V written to the caller's place OUT -> OUT"
  (declare (type u64 out v))
  (when (/= out 0) (mem-write 64 out v :le))
  out)

(defun d3-new (kind payload refs)
  "a guest object of KIND with PAYLOAD and REFS references -> its address, 0 when there is no room"
  (declare (type u32 kind) (type u64 payload refs))
  (let ((vt (d3-vt kind)))
    (declare (type u64 vt))
    (if (= vt 0)
        0
        (let ((o (d3-alloc +d3-obj-size+)))
          (declare (type u64 o))
          (when (/= o 0)
            (mem-write 64 o vt :le)
            (mem-write 64 (+ o 8) payload :le)
            (mem-write 64 (+ o 16) refs :le))
          o))))

; xspe's own: the kind of an object from its vtable (d3-vt-make, d3dvt.lisp)
(defun d3-kind-of (obj)
  "the kind of the object OBJ (its vtable is one of the kinds' vtables), +d3-k-none+ when it is none"
  (declare (type u64 obj))
  (let ((k +d3-k-none+))
    (declare (type u32 k))
    (when (/= obj 0)
      (let ((vt (mem-read 64 obj :le)))
        (declare (type u64 vt))
        (dotimes (i +d3-kinds+)
          (when (and (= k +d3-k-none+) (/= (aref *d3-vts* i) 0) (= (aref *d3-vts* i) vt))
            (setq k i)))))
    k))

; xspe's own: the payload word of an object (word 1)
(defun d3-payload (obj)
  "the payload word of the object OBJ"
  (declare (type u64 obj))
  (mem-read 64 (+ obj 8) :le))

; [WINE1123] include/d3d12.idl: ID3D12Object (c4fec28f-...) and ID3D12DeviceChild (905db94b-...), the bases of the D3D12 objects
(defun d3-object-iid-p (riid)
  "T when RIID is ID3D12Object or ID3D12DeviceChild"
  (declare (type u64 riid))
  (or (d3-guid-is riid "c4fec28f-7966-4e95-9f94-f431cb56c3b8")
      (d3-guid-is riid "905db94b-a00c-4140-9df5-2b64ca9ea357")))

; [WINE1123] include/d3d12.idl: ID3D12Pageable (63ee58fb-...) is ID3D12DeviceChild's, and the base of the pageable objects
(defun d3-pageable-iid-p (riid)
  "T when RIID is ID3D12Pageable, or one of d3-object-iid-p's"
  (declare (type u64 riid))
  (or (d3-guid-is riid "63ee58fb-1268-4835-86da-f008ce62f0d6") (d3-object-iid-p riid)))

; [WINESRC] include/d3d12.idl and include/dxgi.idl, the IIDs of each interface; the lists of Wine's QueryInterface (dlls/dxgi/factory.c, dlls/dxgi/swapchain.c)
(defun d3-accepts (kind riid payload)
  "T when an object of KIND and PAYLOAD gives the interface RIID: IUnknown, and its own IID (the lists of Wine's
   QueryInterface, [WINESRC] dlls/dxgi/factory.c, dlls/dxgi/swapchain.c; the D3D12 bases are not listed here *(unverified)*)"
  (declare (type u32 kind) (type u64 riid payload))
  (cond ((d3-guid-is riid "00000000-0000-0000-C000-000000000046") t)
        ((= kind +d3-k-device+) (d3-guid-is riid "189819f1-1db6-4b57-be54-1821339b85f7"))
        ((= kind +d3-k-queue+) (d3-guid-is riid "0ec870a6-5d7e-4c22-8cfc-5baae07616ed"))
        ((= kind +d3-k-fence+) (d3-guid-is riid "0a753dcf-c4d8-4b91-adf6-be5a60d95a76"))
        ((= kind +d3-k-allocator+) (d3-guid-is riid "6102dee4-af59-4b09-b999-b44d73f09b24"))
        ((= kind +d3-k-list+) (d3-guid-is riid "5b160d0f-ac1b-4185-8ba8-b3ae42a5a455"))
        ((= kind +d3-k-heap+) (d3-guid-is riid "8efb471d-616c-4f49-90f7-127bb763fa51"))
        ((= kind +d3-k-resource+) (d3-guid-is riid "696442be-a72e-4059-bc79-5b5c98040fad"))
        ((= kind +d3-k-factory+)
         (or (d3-guid-is riid "aec22fb8-76f3-4639-9be0-28eb43a67a2e")
             (d3-guid-is riid "7b7166ec-21c7-44ae-b21a-c9ae321ae369")
             (d3-guid-is riid "50c83a1c-e072-4c48-87b0-3630fa36a6d0")
             ;; IDXGIFactory3 to IDXGIFactory7 ([WINESRC] include/dxgi1_3.idl to dxgi1_6.idl)
             (d3-guid-is riid "25483823-cd46-4c7d-86ca-47aa95b837bd")
             (d3-guid-is riid "1bc6ea02-ef36-464f-bf0c-21ca39e5168a")
             (d3-guid-is riid "7632e1f5-ee65-4dca-87fd-84cd75f8838d")
             (d3-guid-is riid "c1b6694f-ff09-44a9-b03c-77900a0a1d17")
             (d3-guid-is riid "a4966eed-76db-44da-84c1-ee9a7afb20a8")
             (and (/= payload 0) (d3-guid-is riid "770aae78-f26f-4dba-a829-253c83d1b387"))))
        ((= kind +d3-k-adapter+)
         (or (d3-guid-is riid "aec22fb8-76f3-4639-9be0-28eb43a67a2e")
             (d3-guid-is riid "2411e7e1-12ac-4ccf-bd14-9798e8534dc0")
             (d3-guid-is riid "29038f61-3839-4626-91fd-086879011a05")
             ;; IDXGIAdapter2 to IDXGIAdapter4 ([WINESRC] include/dxgi1_2.idl, dxgi1_4.idl, dxgi1_6.idl)
             (d3-guid-is riid "0aa1ae0a-fa0e-4b84-8644-e05ff8e5acb5")
             (d3-guid-is riid "645967a4-1392-4310-a798-8053ce3e93fd")
             (d3-guid-is riid "3c8d99d1-4fbf-4181-a82c-af66bf7bd24e")))
        ((= kind +d3-k-d11device+) (d11-device-iid-p riid))
        ((= kind +d3-k-d11context+)
         ;; ID3D11DeviceChild, ID3D11DeviceContext to 4 ([WINE1123] include/d3d11.idl to d3d11_3.idl)
         (or (d3-guid-is riid "1841e5c8-16b0-489b-bcc8-44cfb0d5deae")
             (d3-guid-is riid "c0bfa96c-e089-44fb-8eaf-26f8796190da")
             (d3-guid-is riid "bb2c6faa-b5fb-4082-8e6b-388b8cfa90e1")
             (d3-guid-is riid "420d5b32-b90c-4da4-bef0-359f6a24a83a")
             (d3-guid-is riid "b4e3c01d-e79e-4637-91b2-510e9f4c9b8f")
             (d3-guid-is riid "917600da-f58c-4c33-98d8-3e15b390fa24")))
        ((= kind +d3-k-on12+) (d11-on12-iid-p riid))
        ((= kind +d3-k-dxgidev+)
         (or (d3-guid-is riid "aec22fb8-76f3-4639-9be0-28eb43a67a2e") (d11-dxgidev-iid-p riid)))
        ((= kind +d3-k-swapchain+)
         (or (d3-guid-is riid "aec22fb8-76f3-4639-9be0-28eb43a67a2e")
             (d3-guid-is riid "3d3e0379-f9de-4d58-bb6c-18d62992f1a6")
             (d3-guid-is riid "310d36a0-d2e7-4c0a-aa04-6a9d23b8886a")
             (d3-guid-is riid "790a45f7-0d42-4876-983a-0a55cfe6f4aa")
             (d3-guid-is riid "a8be2ac4-199f-4946-b331-79599fb98de7")
             (d3-guid-is riid "94d99bdb-f1f8-4ab0-b236-7da0170edab1")
             (d3-guid-is riid "3d585d5a-bd4a-489e-b1f4-3dbcb6452ffb")))
        ;; the D3D12 objects of d3droot.lisp and d3dpso.lisp: their own IID and their bases ([WINE1123] include/d3d12.idl:
        ;; ID3D12Object c4fec28f, ID3D12DeviceChild 905db94b, ID3D12Pageable 63ee58fb); ID3DBlob ([WINE1123] include/d3dcommon.idl)
        ((= kind +d3-k-blob+) (d3-guid-is riid "8ba5fb08-5195-40e2-ac58-0d989c3a0102"))
        ((= kind +d3-k-rootsig+)
         (or (d3-guid-is riid "c54a6b66-72df-4ee8-8be5-a946a1429214") (d3-object-iid-p riid)))
        ((= kind +d3-k-pso+)
         (or (d3-guid-is riid "765a30f3-f624-4c6f-a828-ace948622445") (d3-pageable-iid-p riid)))
        ((= kind +d3-k-queryheap+)
         (or (d3-guid-is riid "0d9658ae-ed45-469e-a61d-970ec583cab4") (d3-pageable-iid-p riid)))
        ((= kind +d3-k-cmdsig+)
         (or (d3-guid-is riid "c36a797c-ec80-4f0a-8985-a7b2475082d1") (d3-pageable-iid-p riid)))
        ((= kind +d3-k-memheap+)
         (or (d3-guid-is riid "6b3b2502-6e51-45b3-90ee-9884265e8df3") (d3-pageable-iid-p riid)))
        (t nil)))

; [WINESRC] include/unknwn.idl, IUnknown::QueryInterface; the out pointer is set to null on a refusal (E_NOINTERFACE)
(defun d3-qi (this riid out)
  "IUnknown::QueryInterface of the object THIS for RIID: the object written to OUT with a reference (S_OK), or
   null and E_NOINTERFACE (Wine's dxgi_factory_QueryInterface: [WINESRC] dlls/dxgi/factory.c)"
  (declare (type u64 this riid out))
  (cond ((= out 0) +hr-e-pointer+)
        ((= this 0) (mem-write 64 out 0 :le) +hr-e-invalidarg+)
        ((= riid 0) (mem-write 64 out 0 :le) +hr-e-invalidarg+)
        ((/= (d11-other this riid) 0)
         (mem-write 64 out (d11-other this riid) :le)
         (d3-addref (d11-other this riid))
         0)
        ((d3-accepts (d3-kind-of this) riid (d3-payload this))
         (mem-write 64 out this :le)
         (d3-addref this)
         0)
        (t (mem-write 64 out 0 :le)
           (say 2 "d3d: QueryInterface of kind " (udec (d3-kind-of this)) " for " (hex (mem-read 32 riid :le) 8) "-"
                (hex (mem-read 16 (+ riid 4) :le) 4) "-" (hex (mem-read 16 (+ riid 6) :le) 4) "-"
                (hex (mem-read 64 (+ riid 8) :be) 16) ": E_NOINTERFACE")
           +hr-e-nointerface+)))

; [WINESRC] include/unknwn.idl, IUnknown::AddRef
(defun d3-addref (this)
  "IUnknown::AddRef: the count of the object THIS + 1 -> the count"
  (declare (type u64 this))
  (if (= this 0)
      0
      (let ((n (wrap 64 (+ (mem-read 64 (+ this 16) :le) 1))))
        (declare (type u64 n))
        (mem-write 64 (+ this 16) n :le)
        n)))

; [WINESRC] include/unknwn.idl, IUnknown::Release; the count is kept at 0 and the memory is not freed
(defun d3-release (this)
  "IUnknown::Release: the count of the object THIS - 1 (not below 0) -> the count; the memory is kept (no free)"
  (declare (type u64 this))
  (if (= this 0)
      0
      (let* ((c (mem-read 64 (+ this 16) :le))
             (n (if (> c 0) (- c 1) 0)))
        (declare (type u64 c n))
        (mem-write 64 (+ this 16) n :le)
        n)))

; xspe's own: T for the adapter object the bridge made (d3-f-enum)
(defun d3-is-adapter (obj)
  "T when OBJ is the adapter object"
  (declare (type u64 obj))
  (and (/= obj 0) (= (d3-kind-of obj) +d3-k-adapter+)))

; xspe's own: the view table of the reference state (defdx12.lisp, dx12-view-put) for a render target view
(defun d3-view-slot (dest)
  "the render target view at the descriptor handle DEST in the reference state's view table -> its index, 256 when none"
  (declare (type u64 dest))
  (let ((r 256))
    (declare (type u32 r))
    (dotimes (i (isa.dx12::dx12-state-view-count *d3-dx12*))
      (when (and (= r 256)
                 (= (aref (isa.dx12::dx12-state-view-keys *d3-dx12*) i) dest)
                 (= (aref (isa.dx12::dx12-state-view-kinds *d3-dx12*) i) +d3-rtv-kind+))
        (setq r i)))
    r))

;;; ---- the reference state and the reset ------------------------------------------------------------------

; xspe's own reset of the bridge (nt/dispatch.lisp calls it at a boot)
;; the fences' waiting events (d3ddev.lisp, D3D-F-EVENT): the fence's slot, its value, the event; used 1
(defconstant +d3-fev-max+ 64)
(declaim (type (simple-array u32 (64)) *d3-fev-slot*) (type (simple-array u64 (64)) *d3-fev-value* *d3-fev-event*)
         (type (simple-array u8 (64)) *d3-fev-used*))
(defparameter *d3-fev-slot* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *d3-fev-value* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *d3-fev-event* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *d3-fev-used* (make-array 64 :element-type 'u8 :initial-element 0))

(defun d3-reset ()
  "the bridge's state cleared at a boot: the refusals, the objects (their memory is reset with the title's), the reference
   and the swap chain (the reference and abstract states are made once). Called by the dispatch's reset (nt/dispatch.lisp)."
  (dotimes (i +d3-nref+) (setf (aref *d3-refused* i) 0 (aref *d3-said* i) 0))
  (dotimes (k +d3-kinds+) (setf (aref *d3-vts* k) 0))
  (dotimes (i 16) (setf (aref *d3-bufh* i) 0 (aref *d3-bufobj* i) 0))
  (dotimes (i +d3-fev-max+) (setf (aref *d3-fev-used* i) 0))
  (setq *d3-chunk-next* 0 *d3-chunk-end* 0 *d3-dev* 0 *d3-ndev* 0 *d3-adapter* 0
        *d3-sc* 0 *d3-sc-d1* 0 *d3-sc-hwnd* 0 *d3-sc-idx* 0 *d3-sc-windowed* 1 *d3-presents* 0 *d3-shown* 0
        *d3-d11dev* 0 *d3-d11ctx* 0 *d3-on12* 0 *d3-dxgidev* 0 *d3-latency* 3 *d3-d11-level* 0 *d3-d11-flags* 0)
  ;; the queues and lists the reference state keeps (its other records are made once)
  (setf (isa.dx12::dx12-state-queue-count *d3-dx12*) 0 (isa.dx12::dx12-state-cmdlist-count *d3-dx12*) 0)
  ;; the descriptor heaps' table (d3ddesc.lisp): an entry kept over a boot names memory the reset gave back
  (d3-desc-reset)
  ;; the reference state (*d3-dx12*) and the abstract state (*d3-gfx*) are made once, at load, as the Xbox bridge's
  ;; (src/os/xbox/hle/xd3d12.lisp): a boot is once a process, and a structure is not made at run time
  nil)
