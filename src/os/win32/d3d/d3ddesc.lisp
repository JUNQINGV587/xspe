;;;; d3ddesc.lisp - descriptor heaps and the views in them: each descriptor a 64-byte record in the heap's guest memory.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A descriptor heap is a block of the title's memory, zeroed (none), of NumDescriptors records of 64 bytes, and a
;;;; header of 32 bytes (d3-alloc). The CPU handle of a heap is the address of its first record, so the handle of record
;;;; i is that address plus 64 i. The increment is 64 for every heap type (d3-desc-inc). A shader-visible heap's GPU
;;;; handle is its CPU handle plus +d3-gpu-bias+ (a value no guest address has), and d3-desc-of-gpu maps it back.
;;;; The reference state (src/isa/dx12) keeps no view or heap of the bridge: each record is the bridge's own.
;;;;
;;;; The record (a contract: other agents read it through d3-desc-type, d3-desc-res, d3-desc-format, d3-desc-of-gpu):
;;;;    +0  u32 type: 0 none, 1 CBV, 2 SRV, 3 UAV, 4 sampler, 5 RTV, 6 DSV
;;;;    +4  u32 the view's format (DXGI)
;;;;    +8  u64 the resource object (0 when none)
;;;;   +16  u64 a second object: a UAV's counter resource object (0 when none)
;;;;   +24  the view's own fields, from the D3D12_*_VIEW_DESC copied at +24 (an SRV or a UAV 40 bytes, an RTV or a DSV
;;;;        24 bytes); a CBV's BufferLocation at +24 and SizeInBytes at +32; a sampler's guest address at +24, its
;;;;        D3D12_SAMPLER_DESC (52 bytes) is kept in its own block, because the desc does not fit in the record
;;;;        *(xspe's choice: 40 bytes are left after +24)*
;;;; The heap header: +0 u32 the heap type (D3D12_DESCRIPTOR_HEAP_TYPE), +4 u32 NumDescriptors, +8 u32 Flags,
;;;; +12 u32 a magic word (a live heap), +16 u64 the CPU start (the array), +24 u64 the GPU start (0 when not visible).
;;;;
;;;; Facts: the calls and the struct layouts are vkd3d's (libs/vkd3d/libs/vkd3d/) and Wine's include/d3d12.idl, cited
;;;; where each is. The bridge's choices (the record, the 64-byte increment, the GPU handle, the heap table) are marked.

(in-package :os.win32)

(defconstant +d3-desc-size+ 64)               ; a record, and the increment of every heap type (d3-desc-inc)
(defconstant +d3-dt-none+ 0)                  ; the record types (+0 of a record)
(defconstant +d3-dt-cbv+ 1)
(defconstant +d3-dt-srv+ 2)
(defconstant +d3-dt-uav+ 3)
(defconstant +d3-dt-sampler+ 4)
(defconstant +d3-dt-rtv+ 5)
(defconstant +d3-dt-dsv+ 6)
(defconstant +d3-heap-hdr+ 32)                ; a heap header (d3-alloc)
(defconstant +d3-heap-magic+ #x44455048)      ; the magic word of a live heap (+12 of its header)
(defconstant +d3-heap-max+ 16)                ; the heap table: 16 live heaps (the reference state's count, as before)
(defconstant +d3-gpu-bias+ #x10000000000)     ; a shader-visible heap's GPU handle is its CPU handle plus this
(defconstant +d3-sampler-bytes+ 52)           ; D3D12_SAMPLER_DESC ([WINE1123] include/d3d12.idl)
(defconstant +d3-srv-mapping+ #x1688)         ; D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING ([WINE1123] include/d3d12.idl)

;; the live heaps' headers (a slot is free when its header has no magic word: the title's memory was reset, or none)
(declaim (type (simple-array u64 (16)) *d3-heap-tab*))
(defparameter *d3-heap-tab* (make-array 16 :element-type 'u64 :initial-element 0))

;; xspe's own reset (called by d3-reset in d3dobj.lisp at a boot): the table is cleared, the records are the title's
(defun d3-desc-reset ()
  "the heap table cleared at a boot (its headers are the title's memory, reset with it)"
  (dotimes (i +d3-heap-max+) (setf (aref *d3-heap-tab* i) 0))
  nil)

;;; ---- the heaps -----------------------------------------------------------------------------------------------

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_descriptor_heap_create: a heap with its NumDescriptors records; the
;; records of a CBV_SRV_UAV or SAMPLER heap are made empty (vkd3d's index and next are its own); the heap object is never
;; freed here (objects are never freed, d3dobj.lisp)
(defun d3-heap-live (hdr)
  "T when HDR is the header of a live descriptor heap (its magic word)"
  (declare (type u64 hdr))
  (and (/= hdr 0) (= (mem-read 32 (+ hdr 12) :le) +d3-heap-magic+)))

;; xspe's own: the table has a free slot (1) or none (0)
(defun d3-heap-room ()
  "1 when the heap table has a slot with no live heap, else 0"
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i +d3-heap-max+)
      (when (and (= r 0) (not (d3-heap-live (aref *d3-heap-tab* i))))
        (setq r 1)))
    r))

;; xspe's own: the header HDR in the first free slot (d3-heap-room checked before the heap is made)
(defun d3-heap-register (hdr)
  "the header HDR in the first slot with no live heap -> 1, 0 when there is none"
  (declare (type u64 hdr))
  (let ((done 0))
    (declare (type u32 done))
    (dotimes (i +d3-heap-max+)
      (when (and (= done 0) (not (d3-heap-live (aref *d3-heap-tab* i))))
        (setf (aref *d3-heap-tab* i) hdr)
        (setq done 1)))
    done))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_descriptor_heap_create: the increment must not be 0 (E_INVALIDARG,
;; a heap type above DSV is 0), a RTV or DSV heap is not shader-visible (E_INVALIDARG), and a count too large is
;; E_OUTOFMEMORY; the checks are the caller's (d3ddev.lisp, D3-DEV-CREATE-HEAP)
(defun d3-heap-make (dtype num flags)
  "a descriptor heap of type DTYPE with NUM records and FLAGS (zeroed records) -> its header, 0 when there is no memory
   or no free slot in the table"
  (declare (type u32 dtype num flags))
  (let* ((bytes (* +d3-desc-size+ num))
         (arr (vm-alloc (max bytes +d3-desc-size+)))
         (hdr (d3-alloc +d3-heap-hdr+)))
    (declare (type u64 bytes arr hdr))
    (if (or (= arr 0) (= hdr 0) (= (d3-heap-room) 0))
        0
        (progn
          (mem-write 32 hdr dtype :le)
          (mem-write 32 (+ hdr 4) num :le)
          (mem-write 32 (+ hdr 8) flags :le)
          (mem-write 32 (+ hdr 12) +d3-heap-magic+ :le)
          (mem-write 64 (+ hdr 16) arr :le)
          (mem-write 64 (+ hdr 24) (if (= (logand flags 1) 0) 0 (+ arr +d3-gpu-bias+)) :le)
          (d3-heap-register hdr)
          hdr))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_GetDescriptorHandleIncrementSize: the increment of the heap types
;; CBV_SRV_UAV (0), SAMPLER (1), RTV (2) and DSV (3); another type is 0 (FIXME). vkd3d's increments are the sizes of its own
;; structs; the bridge's are the record, 64 bytes, for every type *(xspe's choice: the app reads the value, so it is the
;; bridge's only)*
(defun d3-desc-inc (kind)
  "the increment of heap type KIND: 64 for the types 0 to 3, else 0"
  (declare (type u32 kind))
  (if (> kind 3) 0 +d3-desc-size+))

;; xspe's own: the heap header of the heap whose records hold the CPU handle A (its record's start), 0 when none
(defun d3-heap-of (a)
  "the header of the live heap with a record at the CPU handle A -> the header, 0 when A is no record of a live heap"
  (declare (type u64 a))
  (let ((found 0))
    (declare (type u64 found))
    (dotimes (i +d3-heap-max+)
      (let ((hdr (aref *d3-heap-tab* i)))
        (declare (type u64 hdr))
        (when (and (= found 0) (d3-heap-live hdr))
          (let* ((start (mem-read 64 (+ hdr 16) :le))
                 (end (+ start (* +d3-desc-size+ (mem-read 32 (+ hdr 4) :le)))))
            (declare (type u64 start end))
            (when (and (>= a start) (< a end) (= (logand (- a start) 63) 0))
              (setq found hdr))))))
    found))

;; xspe's own: the record at the CPU handle H when it is a record of a live heap, else 0
(defun d3-desc-of-cpu (h)
  "the record at the CPU handle H (a record of a live heap) -> H, 0 when H is no record"
  (declare (type u64 h))
  (if (= (d3-heap-of h) 0) 0 h))

;; xspe's own: the record of the GPU handle G of a shader-visible live heap, 0 when G is none
(defun d3-desc-of-gpu (g)
  "the record of the GPU handle G (a shader-visible heap's record: its GPU start plus 64 i) -> the record, 0 when none"
  (declare (type u64 g))
  (let ((found 0))
    (declare (type u64 found))
    (dotimes (i +d3-heap-max+)
      (let ((hdr (aref *d3-heap-tab* i)))
        (declare (type u64 hdr))
        (when (and (= found 0) (d3-heap-live hdr) (/= (mem-read 64 (+ hdr 24) :le) 0))
          (let* ((gs (mem-read 64 (+ hdr 24) :le))
                 (ge (+ gs (* +d3-desc-size+ (mem-read 32 (+ hdr 4) :le)))))
            (declare (type u64 gs ge))
            (when (and (>= g gs) (< g ge) (= (logand (- g gs) 63) 0))
              (setq found (+ (mem-read 64 (+ hdr 16) :le) (- g gs))))))))
    found))

;; the record accessors of the contract (d3ddesc.lisp's header)
;; xspe's own: the type of the record at the CPU handle H (+0), 0 when H is no record
(defun d3-desc-type (h)
  "the type of the record H (+0), 0 when H is no record of a live heap"
  (declare (type u64 h))
  (if (= (d3-desc-of-cpu h) 0) 0 (mem-read 32 h :le)))

;; xspe's own: the resource object of the record H (+8), 0 when none
(defun d3-desc-res (h)
  "the resource object of the record H (+8), 0 when H is no record or has none"
  (declare (type u64 h))
  (if (= (d3-desc-of-cpu h) 0) 0 (mem-read 64 (+ h 8) :le)))

;; xspe's own: the view format of the record H (+4), 0 when H is no record
(defun d3-desc-format (h)
  "the view format of the record H (+4), 0 when H is no record of a live heap"
  (declare (type u64 h))
  (if (= (d3-desc-of-cpu h) 0) 0 (mem-read 32 (+ h 4) :le)))

;; xspe's own: the second object of the record H (+16), 0 when none
(defun d3-desc-aux (h)
  "the second object of the record H (+16: a UAV's counter resource object), 0 when none"
  (declare (type u64 h))
  (if (= (d3-desc-of-cpu h) 0) 0 (mem-read 64 (+ h 16) :le)))

;; the heap's start handles (the methods of ID3D12DescriptorHeap, d3ddev.lisp: D3D-H-CPU and D3D-H-GPU read these)
;; xspe's own: the record of a heap object's header
(defun d3-heap-cpu-start (hdr)
  "the CPU handle of the start of the heap with header HDR"
  (declare (type u64 hdr))
  (mem-read 64 (+ hdr 16) :le))

;;; ---- records: writes -----------------------------------------------------------------------------------------

;; xspe's own: writes the record REC (64 bytes) as TYPE with its format, resource and second object, the rest zero
(defun d3-desc-fill (rec dt fmt res aux)
  "the record REC: its type DT (0 clears it), view format FMT, resource object RES, second object AUX, all else zero"
  (declare (type u64 rec res aux) (type u32 dt fmt))
  (dotimes (i 16) (mem-write 32 (+ rec (* 4 i)) 0 :le))
  (mem-write 32 rec dt :le)
  (mem-write 32 (+ rec 4) fmt :le)
  (mem-write 64 (+ rec 8) res :le)
  (mem-write 64 (+ rec 16) aux :le)
  nil)

;; xspe's own: N bytes (a multiple of 4) copied from the guest address SRC to DST
(defun d3-desc-move (dst src n)
  "N bytes (a multiple of 4) copied from SRC to DST, guest memory"
  (declare (type u64 dst src) (type u32 n))
  (dotimes (i (ash n -2))
    (mem-write 32 (+ dst (* 4 i)) (mem-read 32 (+ src (* 4 i)) :le) :le))
  nil)

;; xspe's own: the view's desc of N bytes at the record's +24
(defun d3-desc-copy-in (rec desc n)
  "the D3D12 view desc DESC (N bytes) copied at the record REC's +24"
  (declare (type u64 rec desc) (type u32 n))
  (d3-desc-move (+ rec 24) desc n))

;; xspe's own: the view format: the desc's Format, or the resource's when the desc is null or its Format is 0
(defun d3-desc-fmt (desc rr)
  "the view format of the desc DESC (0 when NULL) on the resource record RR: the desc's Format, the resource's when that is 0
   *(unverified: vkd3d's init_default_texture_view_desc takes the resource's format for a view format of 0)*"
  (declare (type u64 desc rr))
  (let ((f (if (= desc 0) 0 (mem-read 32 desc :le))))
    (declare (type u32 f))
    (if (and (= f 0) (/= rr 0)) (mem-read 32 (+ rr #x20) :le) f)))

;; [WINE1123] include/dxgiformat.idl: the depth formats D32_FLOAT_S8X24_UINT (20), D32_FLOAT (40), D24_UNORM_S8_UINT (45)
;; and D16_UNORM (55) have a depth aspect; their typeless forms and the other depth-capable codes are not checked here
;; *(unverified: the typeless codes' aspects, libs/vkd3d/libs/vkd3d/utils.c)*
(defun d3-desc-depth-p (fmt)
  "T for a depth format (the four above)"
  (declare (type u32 fmt))
  (or (= fmt #x14) (= fmt #x28) (= fmt #x2D) (= fmt #x37)))

;;; ---- the default views of a texture (a NULL desc) ------------------------------------------------------------

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, init_default_texture_view_desc with d3d12_desc_create_srv: a texture's default
;; SRV is its format, its dimension (1D or 2D, the array form above one slice, 3D), the mips from 0 (all of them,
;; VK_REMAINING_MIP_LEVELS) and the slices from 0; the mapping is D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING
(defun d3-desc-srv-default (rec rr fmt)
  "the default SRV of the texture RR written in the record REC (its format FMT)"
  (declare (type u64 rec rr) (type u32 fmt))
  (let* ((dim (mem-read 32 rr :le))
         (dd (mem-read 16 (+ rr #x1C) :le))
         (vd (cond ((= dim 2) (if (> dd 1) 3 2)) ((= dim 3) (if (> dd 1) 5 4)) (t 8))))
    (declare (type u32 dim dd vd))
    (mem-write 32 (+ rec 24) fmt :le)
    (mem-write 32 (+ rec 28) vd :le)
    (mem-write 32 (+ rec 32) +d3-srv-mapping+ :le)
    (mem-write 32 (+ rec 44) #xFFFFFFFF :le)
    (when (or (= vd 3) (= vd 5)) (mem-write 32 (+ rec 52) dd :le))
    nil))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_desc_create_uav and d3d12_rtv_desc_create_rtv with a NULL desc (the same
;; defaults): the dimension (1D, 2D, the array form, 3D), MipSlice 0, and the array's (or the depth's) size as the resource's
;; DepthOrArraySize; the union begins at the record's +32 (D3D12_UNORDERED_ACCESS_VIEW_DESC, D3D12_RENDER_TARGET_VIEW_DESC)
(defun d3-desc-rt-default (rec rr fmt)
  "the default UAV or RTV of the texture RR written in the record REC (its format FMT)"
  (declare (type u64 rec rr) (type u32 fmt))
  (let* ((dim (mem-read 32 rr :le))
         (dd (mem-read 16 (+ rr #x1C) :le))
         (vd (cond ((= dim 2) (if (> dd 1) 3 2)) ((= dim 3) (if (> dd 1) 5 4)) (t 8))))
    (declare (type u32 dim dd vd))
    (mem-write 32 (+ rec 24) fmt :le)
    (mem-write 32 (+ rec 28) vd :le)
    (when (or (= vd 3) (= vd 5) (= vd 8)) (mem-write 32 (+ rec 40) dd :le))
    nil))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_dsv_desc_create_dsv with a NULL desc: the dimension (1D or 2D, the array
;; form above one slice), MipSlice 0 and the array's size; the union begins at the record's +36 (Flags at +32)
(defun d3-desc-dsv-default (rec rr fmt)
  "the default DSV of the texture RR written in the record REC (its format FMT)"
  (declare (type u64 rec rr) (type u32 fmt))
  (let* ((dim (mem-read 32 rr :le))
         (dd (mem-read 16 (+ rr #x1C) :le))
         (vd (if (= dim 2) (if (> dd 1) 2 1) (if (> dd 1) 4 3))))
    (declare (type u32 dim dd vd))
    (mem-write 32 (+ rec 24) fmt :le)
    (mem-write 32 (+ rec 28) vd :le)
    (when (or (= vd 2) (= vd 4)) (mem-write 32 (+ rec 44) dd :le))
    nil))

;;; ---- the views of the methods ----------------------------------------------------------------------------------

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateConstantBufferView, and resource.c, d3d12_desc_create_cbv: a
;; NULL desc is WARN and a SizeInBytes that is not a multiple of 256 (include/d3d12.idl, D3D12_CONSTANT_BUFFER_DATA_PLACEMENT_
;; ALIGNMENT) is the same: the descriptor is written null (device.c's tmp is zeroed). The desc is BufferLocation (u64 at +0)
;; and SizeInBytes (u32 at +8). vkd3d maps BufferLocation to its resource; the bridge has no such table, so the record's
;; resource is 0 *(unverified: the bridge's gap, named)*
(defun d3-desc-cbv (this desc dst)
  "CreateConstantBufferView: the CBV of DESC at the CPU handle DST (a null record when DESC is NULL or misaligned)"
  (declare (type u64 this desc dst))
  (let ((rec (d3-desc-of-cpu dst)))
    (declare (type u64 rec))
    (cond ((/= (d3-kind-of this) +d3-k-device+)
           (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateConstantBufferView on an object that is no device (ignored)" nil))
          ((= rec 0)
           (d3-refuse +d3-i-viewdst+ "d3d12: CreateConstantBufferView of a handle that is no descriptor of a live heap (ignored)" nil))
          ((or (= desc 0) (/= (logand (mem-read 32 (+ desc 8) :le) 255) 0))
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-cbv+ "d3d12: CreateConstantBufferView of a NULL desc or a size not a multiple of 256: the descriptor is cleared (as vkd3d)" nil))
          (t (d3-desc-fill rec +d3-dt-cbv+ 0 0 0)
             (mem-write 64 (+ rec 24) (mem-read 64 desc :le) :le)
             (mem-write 32 (+ rec 32) (mem-read 32 (+ desc 8) :le) :le)
             nil))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_desc_create_srv: a NULL resource is a null SRV (vkd3d_create_null_srv,
;; which needs a desc); a buffer takes a BUFFER view (vkd3d_create_buffer_srv: a NULL desc is FIXME, another ViewDimension is
;; WARN, and both leave the descriptor null); a texture takes its default view for a NULL desc, else the desc
(defun d3-desc-srv (this res desc dst)
  "CreateShaderResourceView: the SRV of the resource RES (or null) with DESC at the CPU handle DST"
  (declare (type u64 this res desc dst))
  (let ((rec (d3-desc-of-cpu dst))
        (rr (d3-res-of res)))
    (declare (type u64 rec rr))
    (cond ((/= (d3-kind-of this) +d3-k-device+)
           (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateShaderResourceView on an object that is no device (ignored)" nil))
          ((= rec 0)
           (d3-refuse +d3-i-viewdst+ "d3d12: CreateShaderResourceView of a handle that is no descriptor of a live heap (ignored)" nil))
          ((and (/= res 0) (= rr 0))
           (d3-refuse +d3-i-viewres+ "d3d12: CreateShaderResourceView of an object that is no resource (ignored)" nil))
          ((= res 0)
           (if (= desc 0)
               (progn (d3-desc-fill rec 0 0 0 0)
                      (d3-refuse +d3-i-viewbuf+ "d3d12: CreateShaderResourceView of a NULL resource and a NULL desc: cleared (as vkd3d)" nil))
               (progn (d3-desc-fill rec +d3-dt-srv+ (mem-read 32 desc :le) 0 0)
                      (d3-desc-copy-in rec desc 40)
                      nil)))
          ((= (d3-res-dim rr) 1)
           (cond ((= desc 0)
                  (d3-desc-fill rec 0 0 0 0)
                  (d3-refuse +d3-i-viewbuf+ "d3d12: CreateShaderResourceView of a buffer with a NULL desc: cleared (vkd3d has no default buffer view)" nil))
                 ((/= (mem-read 32 (+ desc 4) :le) 1)
                  (d3-desc-fill rec 0 0 0 0)
                  (d3-refuse +d3-i-viewdim+ "d3d12: CreateShaderResourceView of a buffer with a ViewDimension other than BUFFER: cleared (as vkd3d)" nil))
                 (t (d3-desc-fill rec +d3-dt-srv+ (mem-read 32 desc :le) res 0)
                    (d3-desc-copy-in rec desc 40)
                    nil)))
          (t (let ((fmt (d3-desc-fmt desc rr)))
               (declare (type u32 fmt))
               (d3-desc-fill rec +d3-dt-srv+ fmt res 0)
               (if (= desc 0)
                   (d3-desc-srv-default rec rr fmt)
                   (d3-desc-copy-in rec desc 40))
               nil)))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_desc_create_uav: a NULL resource needs a desc (vkd3d_create_null_uav); a
;; buffer takes a BUFFER view with its counter resource (vkd3d_create_buffer_uav: a NULL desc is FIXME, another dimension WARN);
;; a texture ignores the counter (FIXME) and takes its default view for a NULL desc
(defun d3-desc-uav (this res counter desc dst)
  "CreateUnorderedAccessView: the UAV of the resource RES with its counter resource COUNTER (or none) and DESC at DST"
  (declare (type u64 this res counter desc dst))
  (let ((rec (d3-desc-of-cpu dst))
        (rr (d3-res-of res))
        (cr (d3-res-of counter)))
    (declare (type u64 rec rr cr))
    (cond ((/= (d3-kind-of this) +d3-k-device+)
           (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateUnorderedAccessView on an object that is no device (ignored)" nil))
          ((= rec 0)
           (d3-refuse +d3-i-viewdst+ "d3d12: CreateUnorderedAccessView of a handle that is no descriptor of a live heap (ignored)" nil))
          ((or (and (/= res 0) (= rr 0)) (and (/= counter 0) (= cr 0)))
           (d3-refuse +d3-i-viewres+ "d3d12: CreateUnorderedAccessView of an object that is no resource (ignored)" nil))
          ((= res 0)
           (if (= desc 0)
               (progn (d3-desc-fill rec 0 0 0 0)
                      (d3-refuse +d3-i-viewbuf+ "d3d12: CreateUnorderedAccessView of a NULL resource and a NULL desc: cleared (as vkd3d)" nil))
               (progn (d3-desc-fill rec +d3-dt-uav+ (mem-read 32 desc :le) 0 0)
                      (d3-desc-copy-in rec desc 40)
                      (when (/= counter 0)
                        (d3-refuse +d3-i-uavcnt+ "d3d12: CreateUnorderedAccessView: a counter resource with a NULL resource is ignored (as vkd3d)" nil))
                      nil)))
          ((= (d3-res-dim rr) 1)
           (cond ((= desc 0)
                  (d3-desc-fill rec 0 0 0 0)
                  (d3-refuse +d3-i-viewbuf+ "d3d12: CreateUnorderedAccessView of a buffer with a NULL desc: cleared (vkd3d has no default buffer view)" nil))
                 ((/= (mem-read 32 (+ desc 4) :le) 1)
                  (d3-desc-fill rec 0 0 0 0)
                  (d3-refuse +d3-i-viewdim+ "d3d12: CreateUnorderedAccessView of a buffer with a ViewDimension other than BUFFER: cleared (as vkd3d)" nil))
                 (t (d3-desc-fill rec +d3-dt-uav+ (mem-read 32 desc :le) res counter)
                    (d3-desc-copy-in rec desc 40)
                    nil)))
          (t (let ((fmt (d3-desc-fmt desc rr)))
               (declare (type u32 fmt))
               (d3-desc-fill rec +d3-dt-uav+ fmt res 0)
               (when (/= counter 0)
                 (d3-refuse +d3-i-uavcnt+ "d3d12: CreateUnorderedAccessView: a counter resource of a texture is ignored (as vkd3d)" nil))
               (if (= desc 0)
                   (d3-desc-rt-default rec rr fmt)
                   (d3-desc-copy-in rec desc 40))
               nil)))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_rtv_desc_create_rtv: the descriptor is destroyed first; a NULL resource is
;; FIXME, a buffer is not a texture (the view asserts it), a depth format is WARN (the view is not created): each leaves the
;; descriptor null. The default is the texture's, a desc is copied at +24 (D3D12_RENDER_TARGET_VIEW_DESC, 24 bytes)
(defun d3-desc-rtv (this res desc dst)
  "CreateRenderTargetView: the RTV of the texture RES with DESC at the CPU handle DST (null when vkd3d would not make it)"
  (declare (type u64 this res desc dst))
  (let* ((rec (d3-desc-of-cpu dst))
         (rr (d3-res-of res))
         (fmt (d3-desc-fmt desc rr)))
    (declare (type u64 rec rr) (type u32 fmt))
    (cond ((/= (d3-kind-of this) +d3-k-device+)
           (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateRenderTargetView on an object that is no device (ignored)" nil))
          ((= rec 0)
           (d3-refuse +d3-i-viewdst+ "d3d12: CreateRenderTargetView of a handle that is no descriptor of a live heap (ignored)" nil))
          ((= res 0)
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-rtvnull+ "d3d12: CreateRenderTargetView of a NULL resource: the view is cleared (vkd3d's FIXME)" nil))
          ((= rr 0)
           (d3-refuse +d3-i-viewres+ "d3d12: CreateRenderTargetView of an object that is no resource (ignored)" nil))
          ((= (d3-res-dim rr) 1)
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-viewbuf+ "d3d12: CreateRenderTargetView of a buffer: not described, the view is cleared (vkd3d asserts a texture)" nil))
          ((d3-desc-depth-p fmt)
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-rtvdepth+ "d3d12: CreateRenderTargetView of a depth format: the view is cleared (as vkd3d)" nil))
          (t (d3-desc-fill rec +d3-dt-rtv+ fmt res 0)
             (if (= desc 0)
                 (d3-desc-rt-default rec rr fmt)
                 (d3-desc-copy-in rec desc 24))
             nil))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_dsv_desc_create_dsv: the descriptor is destroyed first; a NULL resource is
;; FIXME; a 3D texture is WARN; a format without a depth aspect is WARN; each leaves the descriptor null. A desc is copied at +24
;; (D3D12_DEPTH_STENCIL_VIEW_DESC, 24 bytes); the default is the texture's
(defun d3-desc-dsv (this res desc dst)
  "CreateDepthStencilView: the DSV of the texture RES with DESC at the CPU handle DST (null when vkd3d would not make it)"
  (declare (type u64 this res desc dst))
  (let* ((rec (d3-desc-of-cpu dst))
         (rr (d3-res-of res))
         (fmt (d3-desc-fmt desc rr)))
    (declare (type u64 rec rr) (type u32 fmt))
    (cond ((/= (d3-kind-of this) +d3-k-device+)
           (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateDepthStencilView on an object that is no device (ignored)" nil))
          ((= rec 0)
           (d3-refuse +d3-i-viewdst+ "d3d12: CreateDepthStencilView of a handle that is no descriptor of a live heap (ignored)" nil))
          ((= res 0)
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-rtvnull+ "d3d12: CreateDepthStencilView of a NULL resource: the view is cleared (vkd3d's FIXME)" nil))
          ((= rr 0)
           (d3-refuse +d3-i-viewres+ "d3d12: CreateDepthStencilView of an object that is no resource (ignored)" nil))
          ((= (d3-res-dim rr) 1)
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-viewbuf+ "d3d12: CreateDepthStencilView of a buffer: not described, the view is cleared" nil))
          ((or (= (d3-res-dim rr) 4) (not (d3-desc-depth-p fmt)))
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-dsvfmt+ "d3d12: CreateDepthStencilView of a 3D texture or of a format with no depth aspect: the view is cleared (as vkd3d)" nil))
          (t (d3-desc-fill rec +d3-dt-dsv+ fmt res 0)
             (if (= desc 0)
                 (d3-desc-dsv-default rec rr fmt)
                 (d3-desc-copy-in rec desc 24))
             nil))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_desc_create_sampler: a NULL desc is WARN and the descriptor is written null
;; (device.c's tmp). A desc is kept in a block of its own (52 bytes, include/d3d12.idl D3D12_SAMPLER_DESC), whose guest address is
;; the record's +24
(defun d3-desc-sampler (this desc dst)
  "CreateSampler: the sampler of DESC at the CPU handle DST (null when DESC is NULL)"
  (declare (type u64 this desc dst))
  (let ((rec (d3-desc-of-cpu dst)))
    (declare (type u64 rec))
    (cond ((/= (d3-kind-of this) +d3-k-device+)
           (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateSampler on an object that is no device (ignored)" nil))
          ((= rec 0)
           (d3-refuse +d3-i-viewdst+ "d3d12: CreateSampler of a handle that is no descriptor of a live heap (ignored)" nil))
          ((= desc 0)
           (d3-desc-fill rec 0 0 0 0)
           (d3-refuse +d3-i-smpnull+ "d3d12: CreateSampler of a NULL desc: the descriptor is cleared (as vkd3d)" nil))
          (t (let ((blk (d3-alloc +d3-sampler-bytes+)))
               (declare (type u64 blk))
               (if (= blk 0)
                   (progn (d3-desc-fill rec 0 0 0 0)
                          (d3-refuse +d3-i-smpmem+ "d3d12: CreateSampler: no memory for its desc: the descriptor is cleared" nil))
                   (progn (d3-desc-move blk desc +d3-sampler-bytes+)
                          (d3-desc-fill rec +d3-dt-sampler+ 0 0 0)
                          (mem-write 64 (+ rec 24) blk :le)
                          nil)))))))

;; xspe's own: the record at DST takes the record at SRC (its 64 bytes); a record that is no record of a live heap is named
;; once and not copied (vkd3d would copy through the pointer, and there is no pointer here)
;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CopyDescriptors: a same record is skipped (its object is the same);
;; each other is copied (d3d12_desc_copy)
(defun d3-desc-copy-one (dst src)
  "the record DST takes the record SRC (64 bytes): nothing when they are one record, a named refusal when one is no record"
  (declare (type u64 dst src))
  (cond ((= dst src) nil)
        ((or (= (d3-desc-of-cpu dst) 0) (= (d3-desc-of-cpu src) 0))
         (d3-refuse +d3-i-copyrec+ "d3d12: CopyDescriptors of a handle that is no descriptor of a live heap (not copied)" nil))
        (t (d3-desc-move dst src +d3-desc-size+))))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CopyDescriptorsSimple: one range of N, with the same heap type; the
;; heap types CBV_SRV_UAV (0) and SAMPLER (1) are copied, another type is FIXME (nothing is copied, as vkd3d's CopyDescriptors)
(defun d3-desc-simple (this num dst src kind)
  "CopyDescriptorsSimple: N records from SRC to DST (heap type KIND)"
  (declare (type u64 this dst src) (type u32 num kind))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CopyDescriptorsSimple on an object that is no device (ignored)" nil))
        ((> kind 1)
         (d3-refuse +d3-i-copyheap+ "d3d12: CopyDescriptors of a RTV or DSV heap type is not described (nothing copied, as vkd3d)" nil))
        (t (dotimes (i num)
             (d3-desc-copy-one (+ dst (* +d3-desc-size+ i)) (+ src (* +d3-desc-size+ i))))
           nil)))

;; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CopyDescriptors: the ranges of the destination and the source are walked
;; together (a NULL sizes array is one per range), each pair copied record by record; a heap type other than CBV_SRV_UAV and
;; SAMPLER is FIXME and copies nothing; a count of 0 copies nothing
(defun d3-desc-copies (this dcount doffs dsizes scount soffs ssizes kind)
  "CopyDescriptors: the destination ranges (DCOUNT, DOFFS, DSIZES) and the source ranges (SCOUNT, SOFFS, SSIZES) of heap type KIND"
  (declare (type u64 this doffs dsizes soffs ssizes) (type u32 dcount scount kind))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CopyDescriptors on an object that is no device (ignored)" nil))
        ((> kind 1)
         (d3-refuse +d3-i-copyheap+ "d3d12: CopyDescriptors of a RTV or DSV heap type is not described (nothing copied, as vkd3d)" nil))
        ((= dcount 0) nil)
        ((or (= doffs 0) (= soffs 0))
         (d3-refuse +d3-i-copyrec+ "d3d12: CopyDescriptors with a NULL range array (not copied)" nil))
        (t (let ((dri 0) (di 0) (sri 0) (si 0))
             (declare (type u32 dri sri) (type u64 di si))
             (loop while (and (< dri dcount) (< sri scount)) do
               (let ((dsz (if (= dsizes 0) 1 (mem-read 32 (+ dsizes (* 4 dri)) :le)))
                     (ssz (if (= ssizes 0) 1 (mem-read 32 (+ ssizes (* 4 sri)) :le)))
                     (dbase (mem-read 64 (+ doffs (* 8 dri)) :le))
                     (sbase (mem-read 64 (+ soffs (* 8 sri)) :le)))
                 (declare (type u64 dsz ssz dbase sbase))
                 (loop while (and (< di dsz) (< si ssz)) do
                   (d3-desc-copy-one (+ dbase (* +d3-desc-size+ di)) (+ sbase (* +d3-desc-size+ si)))
                   (setq di (+ di 1) si (+ si 1)))
                 (when (>= di dsz) (setq dri (+ dri 1) di 0))
                 (when (>= si ssz) (setq sri (+ sri 1) si 0))))
             nil))))
