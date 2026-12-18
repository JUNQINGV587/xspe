;;;; descs.lisp - win32_descs: descriptor heaps of 64-byte records and every view in them (d3d/d3ddesc.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The heaps' starts and increments, the record each view writes, a NULL desc (the default view of a texture, or cleared
;;;; as vkd3d clears it), CopyDescriptorsSimple and CopyDescriptors record by record, and a GPU handle mapped back to its
;;;; record. vkd3d's rules: [WINE1123] libs/vkd3d/libs/vkd3d/resource.c (d3d12_descriptor_heap_create, d3d12_desc_create_*,
;;;; d3d12_rtv_desc_create_rtv, d3d12_dsv_desc_create_dsv) and device.c (CreateDescriptorHeap, GetDescriptorHandleIncrementSize,
;;;; CopyDescriptors, CopyDescriptorsSimple). The memory is listpre.lisp's (vm-alloc, the fixed vtables).

(in-package :os.win32)

(defvar *ds-fail* 0)
(defun ds-check (what got want)
  (unless (eql got want)
    (incf *ds-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; scratch memory (a 64 KiB block of the guest): the heap descs at +000, the out pointers at +100, the view descs from
;; +200, the arrays of CopyDescriptors from +3C0
(defvar *ds-mem* (vm-alloc #x10000))
(defun ds-at (off) (+ *ds-mem* off))

;; a device: an object of its kind; the IID of IUnknown (every kind accepts it) at +F00
(defvar *ds-dev* (d3-new +d3-k-device+ 0 1))
(mem-write 64 (ds-at #xF00) 0 :le)
(mem-write 64 (ds-at #xF08) #x46000000000000C0 :le)

;; a heap: its desc at +000 (type, NumDescriptors, Flags, NodeMask), the object through the out pointer at +100
(defun ds-heap (dtype num flags)
  (mem-write 32 (ds-at 0) dtype :le)
  (mem-write 32 (ds-at 4) num :le)
  (mem-write 32 (ds-at 8) flags :le)
  (mem-write 32 (ds-at 12) 0 :le)
  (mem-write 64 (ds-at #x100) 0 :le)
  (d3-dev-create-heap *ds-dev* (ds-at 0) (ds-at #xF00) (ds-at #x100))
  (mem-read 64 (ds-at #x100) :le))

(defvar *ds-cbv-heap* (ds-heap 0 8 1))           ; CBV_SRV_UAV, 8 records, shader-visible
(defvar *ds-rtv-heap* (ds-heap 2 2 0))           ; RTV, 2 records
(defvar *ds-dsv-heap* (ds-heap 3 2 0))           ; DSV, 2 records
(defvar *ds-smp-heap* (ds-heap 1 2 1))           ; SAMPLER, 2 records, shader-visible
(defvar *ds-c1* (d3-h-cpu *ds-cbv-heap*))        ; the CPU start of the CBV_SRV_UAV heap
(defvar *ds-g1* (d3-h-gpu *ds-cbv-heap*))        ; its GPU start
(defvar *ds-rtv* (d3-h-cpu *ds-rtv-heap*))
(defvar *ds-dsv* (d3-h-cpu *ds-dsv-heap*))
(defvar *ds-smp* (d3-h-cpu *ds-smp-heap*))

;; heaps: the starts, the increments, the GPU starts and the records by address
(ds-check "the CBV heap's CPU start is its first record" (d3-desc-of-cpu *ds-c1*) *ds-c1*)
(ds-check "record 1 is 64 on" (d3-desc-of-cpu (+ *ds-c1* 64)) (+ *ds-c1* 64))
(ds-check "record 7 is the last" (d3-desc-of-cpu (+ *ds-c1* (* 7 64))) (+ *ds-c1* (* 7 64)))
(ds-check "record 8 is past the heap" (d3-desc-of-cpu (+ *ds-c1* (* 8 64))) 0)
(ds-check "a handle inside a record is no record" (d3-desc-of-cpu (+ *ds-c1* 8)) 0)
(ds-check "the CBV heap's GPU start is a distinct value" (if (and (/= *ds-g1* 0) (/= *ds-g1* *ds-c1*)) 1 0) 1)
(ds-check "the RTV heap has no GPU start" (d3-h-gpu *ds-rtv-heap*) 0)
(ds-check "the SAMPLER heap's GPU start" (if (/= (d3-h-gpu *ds-smp-heap*) 0) 1 0) 1)
(ds-check "increment of CBV_SRV_UAV" (d3-dev-inc-size *ds-dev* 0) 64)
(ds-check "increment of SAMPLER" (d3-dev-inc-size *ds-dev* 1) 64)
(ds-check "increment of RTV" (d3-dev-inc-size *ds-dev* 2) 64)
(ds-check "increment of DSV" (d3-dev-inc-size *ds-dev* 3) 64)
(ds-check "increment of a type out of range" (d3-dev-inc-size *ds-dev* 4) 0)
(ds-check "a RTV heap shader-visible: E_INVALIDARG"
          (progn (mem-write 32 (ds-at 0) 2 :le) (mem-write 32 (ds-at 4) 2 :le) (mem-write 32 (ds-at 8) 1 :le)
                 (d3-dev-create-heap *ds-dev* (ds-at 0) (ds-at #xF00) (ds-at #x100)))
          +hr-e-invalidarg+)
(ds-check "a heap of type 4: E_INVALIDARG"
          (progn (mem-write 32 (ds-at 0) 4 :le) (mem-write 32 (ds-at 4) 2 :le) (mem-write 32 (ds-at 8) 0 :le)
                 (d3-dev-create-heap *ds-dev* (ds-at 0) (ds-at #xF00) (ds-at #x100)))
          +hr-e-invalidarg+)

;; resources: a 2D texture of R8G8B8A8_UNORM, a 2D depth texture of D32_FLOAT, and a 4096-byte buffer
(defvar *ds-tex* (d3-new +d3-k-resource+ (d3-res-make 3 64 64 1 1 28 1 0 1 0 0) 1))
(defvar *ds-dep* (d3-new +d3-k-resource+ (d3-res-make 3 64 64 1 1 40 1 0 1 0 0) 1))
(defvar *ds-buf* (d3-new +d3-k-resource+ (d3-res-make 1 4096 1 1 1 0 1 0 1 0 0) 1))

;; RTV: a NULL desc is the texture's default view (type RTV, format 28, the 2D dimension 4); a desc is copied at +24
(d3-dev-create-rtv *ds-dev* *ds-tex* 0 *ds-rtv*)
(ds-check "RTV null desc: type" (d3-desc-type *ds-rtv*) 5)
(ds-check "RTV null desc: resource" (d3-desc-res *ds-rtv*) *ds-tex*)
(ds-check "RTV null desc: format" (d3-desc-format *ds-rtv*) 28)
(ds-check "RTV null desc: dimension 2D" (mem-read 32 (+ *ds-rtv* 28) :le) 4)
(mem-write 32 (ds-at #x200) 28 :le)
(mem-write 32 (ds-at #x204) 4 :le)
(mem-write 32 (ds-at #x208) 0 :le)
(mem-write 32 (ds-at #x20C) 0 :le)
(d3-dev-create-rtv *ds-dev* *ds-tex* (ds-at #x200) (+ *ds-rtv* 64))
(ds-check "RTV desc: type" (d3-desc-type (+ *ds-rtv* 64)) 5)
(ds-check "RTV desc: its dimension copied" (mem-read 32 (+ *ds-rtv* 64 28) :le) 4)
;; a depth format is not a render target: cleared
(d3-dev-create-rtv *ds-dev* *ds-dep* 0 *ds-rtv*)
(ds-check "RTV of a depth format: cleared" (d3-desc-type *ds-rtv*) 0)

;; CBV: a desc (BufferLocation, SizeInBytes 512) at +300; an unaligned size and a NULL desc are cleared
(mem-write 64 (ds-at #x300) #x1000000 :le)
(mem-write 32 (ds-at #x308) 512 :le)
(d3-desc-cbv *ds-dev* (ds-at #x300) *ds-c1*)
(ds-check "CBV: type" (d3-desc-type *ds-c1*) 1)
(ds-check "CBV: BufferLocation" (mem-read 64 (+ *ds-c1* 24) :le) #x1000000)
(ds-check "CBV: SizeInBytes" (mem-read 32 (+ *ds-c1* 32) :le) 512)
(mem-write 32 (ds-at #x308) 100 :le)
(d3-desc-cbv *ds-dev* (ds-at #x300) (+ *ds-c1* 64))
(ds-check "CBV of an unaligned size: cleared" (d3-desc-type (+ *ds-c1* 64)) 0)
(d3-desc-cbv *ds-dev* 0 (+ *ds-c1* 64))
(ds-check "CBV of a NULL desc: cleared" (d3-desc-type (+ *ds-c1* 64)) 0)

;; SRV: a NULL desc on the texture is its default view (slot 2); a buffer's desc (BUFFER, 16 elements) at slot 3
(d3-desc-srv *ds-dev* *ds-tex* 0 (+ *ds-c1* 128))
(ds-check "SRV null desc: type" (d3-desc-type (+ *ds-c1* 128)) 2)
(ds-check "SRV null desc: format" (d3-desc-format (+ *ds-c1* 128)) 28)
(ds-check "SRV null desc: mapping 0x1688" (mem-read 32 (+ *ds-c1* 128 32) :le) #x1688)
(ds-check "SRV null desc: MipLevels all" (mem-read 32 (+ *ds-c1* 128 44) :le) #xFFFFFFFF)
(mem-write 32 (ds-at #x320) 0 :le)
(mem-write 32 (ds-at #x324) 1 :le)
(mem-write 64 (ds-at #x328) 0 :le)
(mem-write 32 (ds-at #x330) 16 :le)
(mem-write 32 (ds-at #x334) 16 :le)
(mem-write 32 (ds-at #x338) 0 :le)
(d3-desc-srv *ds-dev* *ds-buf* (ds-at #x320) (+ *ds-c1* 192))
(ds-check "SRV of a buffer: type" (d3-desc-type (+ *ds-c1* 192)) 2)
(ds-check "SRV of a buffer: resource" (d3-desc-res (+ *ds-c1* 192)) *ds-buf*)
(ds-check "SRV of a buffer: NumElements at +40" (mem-read 32 (+ *ds-c1* 192 40) :le) 16)

;; UAV: a buffer with a counter (the second object at +16), NumElements 8 at slot 4
(mem-write 32 (ds-at #x340) 0 :le)
(mem-write 32 (ds-at #x344) 1 :le)
(mem-write 64 (ds-at #x348) 0 :le)
(mem-write 32 (ds-at #x350) 8 :le)
(mem-write 32 (ds-at #x354) 4 :le)
(mem-write 64 (ds-at #x358) 0 :le)
(mem-write 32 (ds-at #x360) 0 :le)
(d3-desc-uav *ds-dev* *ds-buf* *ds-buf* (ds-at #x340) (+ *ds-c1* 256))
(ds-check "UAV: type" (d3-desc-type (+ *ds-c1* 256)) 3)
(ds-check "UAV: counter at +16" (d3-desc-aux (+ *ds-c1* 256)) *ds-buf*)
(ds-check "UAV: NumElements at +40" (mem-read 32 (+ *ds-c1* 256 40) :le) 8)

;; SAMPLER: the 52-byte desc is kept in a block (+24): MaxAnisotropy 16 at +20, MaxLOD 1000.0 (447A0000h) at +48
(mem-write 32 (ds-at #x380) 21 :le)
(mem-write 32 (ds-at #x384) 1 :le)
(mem-write 32 (ds-at #x388) 1 :le)
(mem-write 32 (ds-at #x38C) 1 :le)
(mem-write 32 (ds-at #x390) 0 :le)
(mem-write 32 (ds-at #x394) 16 :le)
(mem-write 32 (ds-at #x398) 0 :le)
(mem-write 32 (ds-at #x3AC) 0 :le)                ; MinLOD at +44
(mem-write 32 (ds-at #x3B0) #x447A0000 :le)       ; MaxLOD at +48
(d3-desc-sampler *ds-dev* (ds-at #x380) *ds-smp*)
(ds-check "sampler: type" (d3-desc-type *ds-smp*) 4)
(ds-check "sampler: MaxAnisotropy in its block" (mem-read 32 (+ (mem-read 64 (+ *ds-smp* 24) :le) 20) :le) 16)
(ds-check "sampler: MaxLOD in its block" (mem-read 32 (+ (mem-read 64 (+ *ds-smp* 24) :le) 48) :le) #x447A0000)
(d3-desc-sampler *ds-dev* 0 (+ *ds-smp* 64))
(ds-check "sampler of a NULL desc: cleared" (d3-desc-type (+ *ds-smp* 64)) 0)

;; DSV: a NULL desc on the depth texture is its default view (type DSV, format 40, the 2D dimension 3)
(d3-desc-dsv *ds-dev* *ds-dep* 0 *ds-dsv*)
(ds-check "DSV null desc: type" (d3-desc-type *ds-dsv*) 6)
(ds-check "DSV null desc: format" (d3-desc-format *ds-dsv*) 40)
(ds-check "DSV null desc: dimension 2D" (mem-read 32 (+ *ds-dsv* 28) :le) 3)
(d3-desc-dsv *ds-dev* *ds-tex* 0 (+ *ds-dsv* 64))
(ds-check "DSV of a format with no depth aspect: cleared" (d3-desc-type (+ *ds-dsv* 64)) 0)

;; CopyDescriptorsSimple: the CBV at slot 0 copied to slot 5; a copy of an RTV heap type copies nothing
(d3-dev-copy-simple *ds-dev* 1 (+ *ds-c1* (* 5 64)) *ds-c1* 0)
(ds-check "CopyDescriptorsSimple: the type copied" (d3-desc-type (+ *ds-c1* (* 5 64))) 1)
(ds-check "CopyDescriptorsSimple: the BufferLocation copied" (mem-read 64 (+ *ds-c1* (* 5 64) 24) :le) #x1000000)
(d3-dev-copy-simple *ds-dev* 1 (+ *ds-c1* (* 4 64)) *ds-c1* 2)
(ds-check "CopyDescriptorsSimple of an RTV heap type: nothing copied" (d3-desc-type (+ *ds-c1* (* 4 64))) 3)

;; CopyDescriptors: the source range of slots 2 and 3 (SRV, SRV) into slots 6 and 7, one range each
(mem-write 64 (ds-at #x3C0) (+ *ds-c1* (* 6 64)) :le)
(mem-write 64 (ds-at #x3C8) (+ *ds-c1* (* 7 64)) :le)
(mem-write 32 (ds-at #x3D0) 1 :le)
(mem-write 32 (ds-at #x3D4) 1 :le)
(mem-write 64 (ds-at #x3E0) (+ *ds-c1* 128) :le)
(mem-write 32 (ds-at #x3E8) 2 :le)
(d3-desc-copies *ds-dev* 2 (ds-at #x3C0) (ds-at #x3D0) 1 (ds-at #x3E0) (ds-at #x3E8) 0)
(ds-check "CopyDescriptors: slot 6 takes the texture SRV" (d3-desc-res (+ *ds-c1* (* 6 64))) *ds-tex*)
(ds-check "CopyDescriptors: slot 7 takes the buffer SRV" (d3-desc-res (+ *ds-c1* (* 7 64))) *ds-buf*)
(ds-check "CopyDescriptors: slot 7 is an SRV" (d3-desc-type (+ *ds-c1* (* 7 64))) 2)

;; a GPU handle mapped back to its record: slot 4 (the UAV) through the GPU start plus 4 x 64
(ds-check "GPU handle of slot 4: its record" (d3-desc-of-gpu (+ *ds-g1* (* 4 64))) (+ *ds-c1* (* 4 64)))
(ds-check "GPU handle of slot 4: its type" (d3-desc-type (d3-desc-of-gpu (+ *ds-g1* (* 4 64)))) 3)
(ds-check "GPU handle inside a record" (d3-desc-of-gpu (+ *ds-g1* 8)) 0)
(ds-check "GPU handle past the heap" (d3-desc-of-gpu (+ *ds-g1* (* 8 64))) 0)
(ds-check "a CPU handle is no GPU handle" (d3-desc-of-gpu *ds-c1*) 0)

;; a heap start is a struct return: THIS, then the caller's place, which gets the handle and is returned
;; ([WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_descriptor_heap_GetCPUDescriptorHandleForHeapStart)
(mem-write 64 #x9F000 0 :le)
(ds-check "a struct return: the place returned" (d3-struct-out #x9F000 (d3-h-cpu *ds-cbv-heap*)) #x9F000)
(ds-check "a struct return: the handle written" (mem-read 64 #x9F000 :le) *ds-c1*)

(if (= *ds-fail* 0) (format t "PASS: descriptor heaps and views~%") (format t "~D failed~%" *ds-fail*))
