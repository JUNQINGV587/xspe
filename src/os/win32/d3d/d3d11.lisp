;;;; d3d11.lisp - D3D11On12: a Direct3D 11 device over the D3D12 device of the bridge.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A program that renders with D3D12 may make a D3D11 device over its D3D12 device
;;;; (D3D11On12CreateDevice, [MSD3D11ON12]; Unity's D3D12 player does it at its start). Three
;;;; objects are made, once a process: the device (ID3D11Device5), its immediate context
;;;; (ID3D11DeviceContext4) and the device's ID3D11On12Device2, a second interface of the same
;;;; device, and its IDXGIDevice3 (as Wine's D3D11 device has one): QueryInterface on any of
;;;; the device's three gives the others' interfaces (D11-OTHER). The vtables
;;;; follow Wine 11.23's IDL (d3dvt.lisp; the forms in dll/d3d11.lisp). Served: identity
;;;; (QueryInterface, AddRef, Release, GetDevice, GetImmediateContext), the level and flags
;;;; given at creation, the context's type and flags, and Flush. Every method that makes a
;;;; resource or records work is refused and named once, so no work is recorded, and Flush has
;;;; nothing to send.
;;;;
;;;; Wine has no D3D11On12 ([WINE1123] dlls/d3d11/d3d11_main.c: D3D11On12CreateDevice returns
;;;; E_NOTIMPL): the creation's rules are Microsoft's page ([MSD3D11ON12]).

(in-package :os.win32)

(defconstant +d11-create-debug+ 2 "D3D11_CREATE_DEVICE_DEBUG ([WINE1123] include/d3d11.idl)")

(defun d11-device-iid-p (riid)
  "RIID is ID3D11Device to ID3D11Device5 ([WINE1123] include/d3d11.idl to d3d11_4.idl)"
  (declare (type u64 riid))
  (or (d3-guid-is riid "db6f6ddb-ac77-4e88-8253-819df9bbf140")
      (d3-guid-is riid "a04bfb29-08ef-43d6-a49c-a9bdbdcbe686")
      (d3-guid-is riid "9d06dffa-d1e5-4d07-83a8-1bb123f2f841")
      (d3-guid-is riid "a05c8c37-d2c6-4732-b3a0-9ce0b0dc9ae6")
      (d3-guid-is riid "8992ab71-02e6-4b8d-ba48-b056dcda42c4")
      (d3-guid-is riid "8ffde202-a0e7-45df-9e01-e837801b5ea0")))

(defun d11-on12-iid-p (riid)
  "RIID is ID3D11On12Device to ID3D11On12Device2 ([WINE1123] include/d3d11on12.idl)"
  (declare (type u64 riid))
  (or (d3-guid-is riid "85611e73-70a9-490e-9614-a9e302777904")
      (d3-guid-is riid "bdb64df4-ea2f-4c70-b861-aaab1258bb5d")
      (d3-guid-is riid "dc90f331-4740-43fa-866e-67f12cb58223")))

(defun d11-dxgidev-iid-p (riid)
  "RIID is IDXGIDevice to IDXGIDevice3 ([WINE1123] include/dxgi.idl, dxgi1_2.idl, dxgi1_3.idl)"
  (declare (type u64 riid))
  (or (d3-guid-is riid "54ec77fa-1377-44e6-8c32-88fd5f44c84c")
      (d3-guid-is riid "77db970f-6276-48ba-ba28-070143b4392c")
      (d3-guid-is riid "05008617-fbfd-4051-a790-144884b4f6a9")
      (d3-guid-is riid "6007896c-3244-4afd-bf18-a6d3beda5023")))

(defun d11-other (this riid)
  "the device's other interface that RIID asks for, when THIS is one of the device's three (the ID3D11Device, its
   ID3D11On12Device, its IDXGIDevice: [WINE1123] dlls/d3d11/device.c, d3d11_device_QueryInterface gives the DXGI
   device's interfaces from the outer object) and RIID is another's; 0 otherwise"
  (declare (type u64 this riid))
  (let ((k (d3-kind-of this)))
    (declare (type u32 k))
    (cond ((not (or (= k +d3-k-d11device+) (= k +d3-k-on12+) (= k +d3-k-dxgidev+))) 0)
          ((and (/= k +d3-k-on12+) (d11-on12-iid-p riid)) *d3-on12*)
          ((and (/= k +d3-k-d11device+) (d11-device-iid-p riid)) *d3-d11dev*)
          ((and (/= k +d3-k-dxgidev+) (d11-dxgidev-iid-p riid)) *d3-dxgidev*)
          (t 0))))

;; [WINE1123] dlls/dxgi/device.c, dxgi_device_GetAdapter: the adapter, with a reference (EnumAdapters1's, made at the first
;; use)
(defun d11-dxgi-adapter (pp)
  (declare (type u64 pp))
  (cond ((= pp 0) +hr-e-invalidarg+)
        (t (when (= *d3-adapter* 0) (setq *d3-adapter* (d3-new +d3-k-adapter+ 0 0)))
           (if (= *d3-adapter* 0)
               (progn (d3-put pp 0) +hr-e-outofmemory+)
               (progn (d3-put pp *d3-adapter*) (d3-addref *d3-adapter*) 0)))))

;; [WINE1123] dlls/dxgi/device.c, dxgi_device_SetMaximumFrameLatency: above DXGI_FRAME_LATENCY_MAX (16,
;; dlls/dxgi/dxgi_private.h) DXGI_ERROR_INVALID_CALL; dlls/wined3d/device.c, wined3d_device_set_max_frame_latency: 0 is
;; the default, 3 (the device's first value). Kept, not acted on: no frame is queued on this device
(defun d11-set-latency (n)
  (declare (type u32 n))
  (cond ((> n 16) +hr-dxgi-invalid-call+)
        (t (setq *d3-latency* (if (= n 0) 3 n)) 0)))

;; [WINE1123] dlls/dxgi/device.c, dxgi_device_GetMaximumFrameLatency: a null out is DXGI_ERROR_INVALID_CALL
(defun d11-get-latency (out)
  (declare (type u64 out))
  (if (= out 0)
      +hr-dxgi-invalid-call+
      (progn (mem-write 32 out *d3-latency* :le) 0)))

;; [WINE1123] include/d3d11.idl, ID3D11DeviceChild::GetDevice: the device, with a reference
(defun d11-child-device (pp)
  (declare (type u64 pp))
  (d3-put pp *d3-d11dev*)
  (when (and (/= pp 0) (/= *d3-d11dev* 0)) (d3-addref *d3-d11dev*))
  nil)

;; [WINE1123] include/d3d11.idl, ID3D11Device::GetImmediateContext: the immediate context, with a reference
(defun d11-immediate (pp)
  (declare (type u64 pp))
  (d3-put pp *d3-d11ctx*)
  (when (and (/= pp 0) (/= *d3-d11ctx* 0)) (d3-addref *d3-d11ctx*))
  nil)

(defun d11-level-pick (levels n)
  "the first of the N feature levels at LEVELS that is at most the D3D12 device's, the device's own when LEVELS is null
   ([MSD3D11ON12]); 0 when none is"
  (declare (type u64 levels) (type u32 n))
  (if (= levels 0)
      (d3-model-level)
      (let ((r 0))
        (declare (type u32 r))
        (dotimes (i n)
          (let ((l (mem-read 32 (+ levels (* 4 i)) :le)))
            (declare (type u32 l))
            (when (and (= r 0) (<= l (d3-model-level))) (setq r l))))
        r)))

(defun d11-queues-ok (queues n)
  "each of the N queues at QUEUES is a queue of the bridge (the bridge makes only DIRECT queues, the 3D type
   [MSD3D11ON12] asks for)"
  (declare (type u64 queues) (type u32 n))
  (let ((ok t))
    (dotimes (i n)
      (unless (= (d3-kind-of (mem-read 64 (+ queues (* 8 i)) :le)) +d3-k-queue+) (setq ok nil)))
    (and ok (or (= n 0) (/= queues 0)))))

;; [MSD3D11ON12] D3D11On12CreateDevice: the D3D12 device may not be null; the flags are D3D11_CREATE_DEVICE_FLAG's (DEBUG:
;; DXGI_ERROR_SDK_COMPONENT_MISSING, no debug layer is described); one node bit at most; the queues of the 3D type; the
;; level the first at most the D3D12 device's, the device's own for no list, a failure when none is; each out pointer may
;; be null. The HRESULT of a bad argument is not given by the page: E_INVALIDARG here *(unverified)*. The outs are null
;; after a failure, as D3D11CreateDevice's ([WINE1123] dlls/d3d11/d3d11_main.c). One D3D11 device is made a process
;; (as one D3D12 device is): a second call is refused
(defun d11-on12-create (device flags levels nlevels queues nqueues mask ppdev ppctx pchosen)
  (declare (type u64 device levels queues ppdev ppctx pchosen) (type u32 flags nlevels nqueues mask))
  (let ((level (d11-level-pick levels nlevels)) (hr 0))
    (declare (type u32 level) (type u64 hr))
    (setq hr
          (cond ((/= (d3-kind-of device) +d3-k-device+) +hr-e-invalidarg+)
                ((/= (logand flags +d11-create-debug+) 0) +hr-dxgi-sdk-missing+)
                ((/= (logand mask (- mask 1)) 0) +hr-e-invalidarg+)
                ((not (d11-queues-ok queues nqueues)) +hr-e-invalidarg+)
                ((= level 0) +hr-e-invalidarg+)
                ((/= *d3-d11dev* 0)
                 (d3-refuse +d3-i-d11two+ "d3d11: D3D11On12CreateDevice refused (E_NOTIMPL): one D3D11 device is kept a process" +hr-e-notimpl+))
                (t (let ((dev (d3-new +d3-k-d11device+ device 0)))
                     (declare (type u64 dev))
                     (if (= dev 0)
                         +hr-e-outofmemory+
                         (let ((ctx (d3-new +d3-k-d11context+ dev 1)) (on12 (d3-new +d3-k-on12+ dev 1))
                               (dxd (d3-new +d3-k-dxgidev+ dev 1)))
                           (declare (type u64 ctx on12 dxd))
                           (if (or (= ctx 0) (= on12 0) (= dxd 0))
                               +hr-e-outofmemory+
                               (progn (setq *d3-d11dev* dev *d3-d11ctx* ctx *d3-on12* on12 *d3-dxgidev* dxd
                                            *d3-d11-level* level *d3-d11-flags* flags)
                                      0))))))))
    (cond ((= hr 0)
           (d11-immediate ppctx)
           (d3-put ppdev *d3-d11dev*)
           (when (/= ppdev 0) (d3-addref *d3-d11dev*))
           (when (/= pchosen 0) (mem-write 32 pchosen level :le)))
          (t (d3-put ppdev 0) (d3-put ppctx 0)))
    hr))
