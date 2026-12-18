;;;; d3dres.lisp - the Direct3D 12 resources of the Windows layer: each one's record and memory in the guest.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A resource object's payload (d3dobj.lisp) is the address of its record, a block of the title's memory, so the
;;;; bridge keeps as many resources as the title makes (the reference state of src/isa/dx12 has 32 slots; the
;;;; maintainer's choice of 2026-12-18 keeps a bridge object's record in the guest):
;;;;
;;;;    0  the D3D12_RESOURCE_DESC the title gave (56 bytes: Dimension 0, Alignment 8, Width 10h, Height 18h,
;;;;       DepthOrArraySize 1Ch, MipLevels 1Eh, Format 20h, SampleDesc 24h, Layout 2Ch, Flags 30h), MipLevels 0
;;;;       made the full chain ([WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_init)
;;;;   38h the heap type (D3D12_HEAP_PROPERTIES Type), 3Ch the heap flags, 40h the initial state
;;;;   48h the address of its memory, 50h the memory's size
;;;;
;;;; Its memory is the title's (vm-alloc, 64 KiB aligned, as D3D12_DEFAULT_RESOURCE_PLACEMENT_ALIGNMENT), and a buffer's
;;;; GPU virtual address is that address: the presenter and the copies read and write it there. A texture's layout is
;;;; opaque in Direct3D 12; here it is the bridge's own *(xspe's choice)*: its subresources one after the other, mip by
;;;; mip within an array slice, each mip's rows of elements packed (an element a texel, or a 4x4 block of a BC format;
;;;; lib.surface:dxgi-element-bytes), the samples of a texel together.

(in-package :os.win32)

(defconstant +d3-res-size+ 96)               ; a record's bytes
(defconstant +d3-res-heap+ #x38)
(defconstant +d3-res-hflags+ #x3C)
(defconstant +d3-res-state+ #x40)
(defconstant +d3-res-mem+ #x48)
(defconstant +d3-res-bytes+ #x50)

(defun d3-res-of (obj)
  "the record of the resource object OBJ, 0 when OBJ is no resource"
  (declare (type u64 obj))
  (if (= (d3-kind-of obj) +d3-k-resource+) (d3-payload obj) 0))

(defun d3-res-dim (rec) (declare (type u64 rec)) (mem-read 32 rec :le))
(defun d3-res-mem (rec) (declare (type u64 rec)) (mem-read 64 (+ rec +d3-res-mem+) :le))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, max_miplevel_count: log2 of the largest of the width, the height and (for a
;; 3D texture) the depth, plus 1
(defun d3-res-full-mips (w h d)
  (declare (type u64 w) (type u32 h d))
  (let ((size (max w h d)) (n 1))
    (declare (type u64 size) (type u32 n))
    (loop while (> size 1) do (setq size (ash size -1) n (+ n 1)))
    n))

(defun d3-res-layout-bytes (dim w h dd mips fmt samples)
  "the bytes of a resource of DIM (1 buffer, 2..4 a 1D, 2D or 3D texture) in the bridge's layout; 0 when the format's
   element is not in the table"
  (declare (type u32 dim h dd mips fmt samples) (type u64 w))
  (if (= dim 1)
      w
      (let ((el (lib.surface:dxgi-element-bytes fmt))
            (bc (lib.surface:dxgi-compressed-p fmt))
            (slices (if (= dim 4) 1 (max 1 dd)))
            (total 0))
        (declare (type u32 el slices) (type u64 total))
        (when (> el 0)
          (dotimes (m mips)
            (let* ((mw (max 1 (ash w (- m))))
                   (mh (max 1 (ash h (- m))))
                   (md (if (= dim 4) (max 1 (ash dd (- m))) 1))
                   (cols (if bc (floor (+ mw 3) 4) mw))
                   (rows (if bc (floor (+ mh 3) 4) mh)))
              (declare (type u64 mw cols) (type u32 mh md rows))
              (setq total (+ total (* cols rows md el (max 1 samples)))))))
        (* total slices))))

(defun d3-res-make (dim w h dd mips fmt samples flags htype hflags state)
  "a resource record of DIM, its D3D12_RESOURCE_DESC written from the values (Alignment 0, Quality 0; Layout ROW_MAJOR
   (1) for a buffer, UNKNOWN (0) for a texture), and its memory -> the record, 0 when the format is not laid out here
   (*D3-RES-WHY* 1) or no memory is left (*D3-RES-WHY* 2)"
  (declare (type u32 dim h dd mips fmt samples flags htype hflags state) (type u64 w))
  (let* ((m (if (and (/= dim 1) (= mips 0)) (d3-res-full-mips w h (if (= dim 4) dd 1)) mips))
         (bytes (d3-res-layout-bytes dim w h dd m fmt samples)))
    (declare (type u32 m) (type u64 bytes))
    (if (= bytes 0)
        (progn (setq *d3-res-why* 1) 0)
        (let ((rec (d3-alloc +d3-res-size+))
              (mem (vm-alloc bytes)))
          (declare (type u64 rec mem))
          (if (or (= rec 0) (= mem 0))
              (progn (setq *d3-res-why* 2) 0)
              (progn
                (mem-write 32 rec dim :le)
                (mem-write 64 (+ rec #x10) w :le)
                (mem-write 32 (+ rec #x18) h :le)
                (mem-write 16 (+ rec #x1C) dd :le)
                (mem-write 16 (+ rec #x1E) m :le)
                (mem-write 32 (+ rec #x20) fmt :le)
                (mem-write 32 (+ rec #x24) samples :le)
                (mem-write 32 (+ rec #x2C) (if (= dim 1) 1 0) :le)
                (mem-write 32 (+ rec #x30) flags :le)
                (mem-write 32 (+ rec +d3-res-heap+) htype :le)
                (mem-write 32 (+ rec +d3-res-hflags+) hflags :le)
                (mem-write 32 (+ rec +d3-res-state+) state :le)
                (mem-write 64 (+ rec +d3-res-mem+) mem :le)
                (mem-write 64 (+ rec +d3-res-bytes+) bytes :le)
                rec))))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_validate_desc and d3d12_resource_init: the checks of a
;; committed resource's description -> 0 when it is valid, else E_INVALIDARG. A buffer: MipLevels 1, Format UNKNOWN,
;; Layout ROW_MAJOR (1), Height and DepthOrArraySize 1, one sample of quality 0, Alignment 0 or 64 KiB. A texture (1D,
;; 2D, 3D): a 1D one's Height 1, a sample count not 0, and more than one only with ALLOW_RENDER_TARGET (1) or
;; ALLOW_DEPTH_STENCIL (2). Any other dimension is invalid. The initial state RENDER_TARGET (4) needs
;; ALLOW_RENDER_TARGET; a buffer has no optimized clear value (PCLEAR 0); a texture's is ignored.
(defun d3-res-check (pdesc state pclear)
  (declare (type u64 pdesc pclear) (type u32 state))
  (let ((dim (mem-read 32 pdesc :le))
        (align (mem-read 64 (+ pdesc 8) :le))
        (h (mem-read 32 (+ pdesc #x18) :le))
        (dd (mem-read 16 (+ pdesc #x1C) :le))
        (mips (mem-read 16 (+ pdesc #x1E) :le))
        (fmt (mem-read 32 (+ pdesc #x20) :le))
        (count (mem-read 32 (+ pdesc #x24) :le))
        (quality (mem-read 32 (+ pdesc #x28) :le))
        (layout (mem-read 32 (+ pdesc #x2C) :le))
        (flags (mem-read 32 (+ pdesc #x30) :le)))
    (declare (type u32 dim h dd mips fmt count quality layout flags) (type u64 align))
    (cond ((and (= state 4) (= (logand flags 1) 0)) +hr-e-invalidarg+)
          ((= dim 1)
           (if (or (/= mips 1) (/= fmt 0) (/= layout 1) (/= h 1) (/= dd 1) (/= count 1) (/= quality 0)
                   (and (/= align 0) (/= align #x10000)) (/= pclear 0))
               +hr-e-invalidarg+
               0))
          ((or (< dim 2) (> dim 4)) +hr-e-invalidarg+)
          ((and (= dim 2) (/= h 1)) +hr-e-invalidarg+)
          ((= count 0) +hr-e-invalidarg+)
          ((and (> count 1) (= (logand flags 3) 0)) +hr-e-invalidarg+)
          (t 0))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_GetDesc: a copy of the description (the C return of a
;; struct: the caller's place OUT, returned)
(defun d3-res-get-desc (this out)
  (declare (type u64 this out))
  (let ((rec (d3-res-of this)))
    (declare (type u64 rec))
    (when (and (/= rec 0) (/= out 0))
      (dotimes (i 7) (mem-write 64 (+ out (* 8 i)) (mem-read 64 (+ rec (* 8 i)) :le) :le)))
    out))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_GetGPUVirtualAddress: a buffer's GPU address (its memory
;; here); a texture has none (0)
(defun d3-res-gva (this)
  (declare (type u64 this))
  (let ((rec (d3-res-of this)))
    (declare (type u64 rec))
    (if (and (/= rec 0) (= (d3-res-dim rec) 1)) (d3-res-mem rec) 0)))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_resource_GetHeapProperties: a committed resource's heap: its type,
;; CPUPageProperty and MemoryPoolPreference 0 (as the title gave them for a standard type), the node masks 1, and its heap
;; flags (D3D12_HEAP_PROPERTIES: Type 0, CPUPageProperty 4, MemoryPoolPreference 8, CreationNodeMask 0Ch,
;; VisibleNodeMask 10h)
(defun d3-res-heap-props (this pprops pflags)
  (declare (type u64 this pprops pflags))
  (let ((rec (d3-res-of this)))
    (declare (type u64 rec))
    (cond ((= rec 0) +hr-e-invalidarg+)
          (t (when (/= pprops 0)
               (mem-write 32 pprops (mem-read 32 (+ rec +d3-res-heap+) :le) :le)
               (mem-write 32 (+ pprops 4) 0 :le)
               (mem-write 32 (+ pprops 8) 0 :le)
               (mem-write 32 (+ pprops #xC) 1 :le)
               (mem-write 32 (+ pprops #x10) 1 :le))
             (when (/= pflags 0) (mem-write 32 pflags (mem-read 32 (+ rec +d3-res-hflags+) :le) :le))
             0))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_get_copyable_footprints: the layout of a buffer that holds
;; sub-resources FIRST .. FIRST+COUNT-1 of the description PDESC, from BASE. Each out array (when not null) is first filled
;; with FFh bytes, and TOTAL with ~0: they stay so for a format with no element size here, a description that
;; D3D-RES-CHECK refuses, or a range past the sub-resources (mips x layers, x2 for the two-plane depth-stencil formats).
;; Each sub-resource: the mip's width and height rounded up to the block (4 for BC formats), its row count height/block,
;; its row size the blocks across x the element's bytes, its row pitch that rounded up to 256 bytes
;; (D3D12_TEXTURE_DATA_PITCH_ALIGNMENT, 512 for two planes); its size (rows-1) x pitch + row size, and for depth > 1
;; (depth-1) x that rounded to the pitch alignment, plus it; the next offset rounded up to 512
;; (D3D12_TEXTURE_DATA_PLACEMENT_ALIGNMENT). A buffer (DXGI_FORMAT_UNKNOWN) has 1-byte elements. The planes of
;; D32_FLOAT_S8X24 (20-22) and D24_UNORM_S8 (45-47) are R32_TYPELESS (39, 4 bytes) and R8_TYPELESS (60, 1 byte).
;; MipLevels 0 is the full chain *(xspe's choice: vkd3d takes the caller's description as it is)*.
;; D3D12_PLACED_SUBRESOURCE_FOOTPRINT is 32 bytes: Offset, then Format, Width, Height, Depth, RowPitch.
(defun d3-res-two-plane-p (fmt) (declare (type u32 fmt)) (or (<= 20 fmt 22) (<= 45 fmt 47)))

(defun d3-dev-footprints (pdesc first count base layouts rows sizes total)
  (declare (type u64 pdesc base layouts rows sizes total) (type u32 first count))
  (when (/= layouts 0) (dotimes (i (* 4 count)) (mem-write 64 (+ layouts (* 8 i)) #xFFFFFFFFFFFFFFFF :le)))
  (when (/= rows 0) (dotimes (i count) (mem-write 32 (+ rows (* 4 i)) #xFFFFFFFF :le)))
  (when (/= sizes 0) (dotimes (i count) (mem-write 64 (+ sizes (* 8 i)) #xFFFFFFFFFFFFFFFF :le)))
  (when (/= total 0) (mem-write 64 total #xFFFFFFFFFFFFFFFF :le))
  (let* ((dim (mem-read 32 pdesc :le)) (w0 (mem-read 64 (+ pdesc #x10) :le)) (h0 (mem-read 32 (+ pdesc #x18) :le))
         (dd (mem-read 16 (+ pdesc #x1C) :le)) (mips0 (mem-read 16 (+ pdesc #x1E) :le)) (fmt (mem-read 32 (+ pdesc #x20) :le))
         (mips (if (= mips0 0) (d3-res-full-mips w0 h0 (if (= dim 4) dd 1)) mips0))
         (planes (if (d3-res-two-plane-p fmt) 2 1))
         (per (* mips (if (= dim 4) 1 dd)))
         (known (if (or (and (= dim 1) (= fmt 0)) (/= (lib.surface:dxgi-element-bytes fmt) 0)) 1 0)))
    (declare (type u32 dim h0 dd mips0 fmt mips planes per) (type u64 w0) (type u8 known))
    (when (and (= known 1) (= (d3-res-check pdesc 0 0) 0) (> per 0) (<= (+ first count) (* per planes)))
      (let ((offset 0) (sum 0))
        (declare (type u64 offset sum))
        (dotimes (i count)
          (let* ((sub (mod (+ first i) per)) (plane (floor (+ first i) per)) (mip (mod sub mips))
                 (pf (cond ((= planes 1) fmt) ((= plane 0) 39) (t 60)))
                 (bw (if (lib.surface:dxgi-compressed-p pf) 4 1))
                 (eb (if (= pf 0) 1 (lib.surface:dxgi-element-bytes pf)))
                 (wm (max 1 (ash w0 (- mip)))) (hm (if (= dim 1) 1 (max 1 (ash h0 (- mip)))))
                 (dm (if (= dim 4) (max 1 (ash dd (- mip))) 1))
                 (width (align-up wm bw)) (height (align-up hm bw))
                 (row-count (floor height bw)) (row-size (* (floor width bw) eb))
                 (pal (* 256 planes)) (pitch (align-up row-size pal))
                 (size (+ (* (- row-count 1) pitch) row-size)))
            (declare (type u32 sub plane mip pf bw eb hm dm row-count pal) (type u64 wm width height row-size pitch size))
            (setq size (+ (* (- dm 1) (align-up size pal)) size))
            (when (/= layouts 0)
              (let ((l (+ layouts (* 32 i))))
                (mem-write 64 l (+ base offset) :le)
                (mem-write 32 (+ l 8) pf :le)
                (mem-write 32 (+ l 12) width :le)
                (mem-write 32 (+ l 16) height :le)
                (mem-write 32 (+ l 20) dm :le)
                (mem-write 32 (+ l 24) pitch :le)
                (mem-write 32 (+ l 28) 0 :le)))
            (when (/= rows 0) (mem-write 32 (+ rows (* 4 i)) row-count :le))
            (when (/= sizes 0) (mem-write 64 (+ sizes (* 8 i)) row-size :le))
            (setq sum (+ offset size) offset (align-up sum 512))))
        (when (/= total 0) (mem-write 64 total sum :le)))))
  nil)

