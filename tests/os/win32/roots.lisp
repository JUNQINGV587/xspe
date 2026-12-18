;;;; roots.lisp - win32_roots: root signatures and their blobs, heaps, placed resources, query heaps and command signatures.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A root signature is serialized (vkd3d's writer, [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, and
;;;; libs/vkd3d/libs/vkd3d/vkd3d_main.c) into a DXBC blob: a container of 44 bytes, then the RTS0 chunk. The test
;;;; description (version 1.0: a table of one SRV range and a PIXEL constant of two values) is 88 bytes of chunk, 132
;;;; bytes in all. The version 1.1 description (a CBV, 12 bytes) is 80 bytes. The blob is parsed back by
;;;; CreateRootSignature (libs/vkd3d/libs/vkd3d/state.c, d3d12_root_signature_create): a cost of 65 is over
;;;; D3D12_MAX_ROOT_COST (64) and is E_INVALIDARG. A heap's alignment other than 64 KiB or 4 MiB is E_INVALIDARG
;;;; (libs/vkd3d/libs/vkd3d/resource.c, validate_heap_desc). A buffer's size is its width; its allocation info is
;;;; the sum of the two 64 KiB-aligned places (device.c, d3d12_device_GetResourceAllocationInfo). The expected values
;;;; are the ones the formulas above give; they are not golden output of a real D3D12 run.

(in-package :os.win32)

(defvar *rt-fail* 0)
(defun rt-check (what got want)
  (unless (eql got want)
    (incf *rt-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; a device of its own (the IID of IUnknown at #x5000 is every kind's)
(defvar *rt-dev* (d3-new +d3-k-device+ 0 1))
(mem-write 64 #x5000 0 :le)
(mem-write 64 #x5008 #x46000000000000C0 :le)
(defun rt-word (a) (mem-read 64 a :le))

;; the version 1.0 description at #x8000: two parameters, a table at #x8100 (range at #x8200) and a constant at #x8120
(mem-write 32 #x8000 2 :le) (mem-write 64 #x8008 #x8100 :le) (mem-write 32 #x8010 0 :le)
(mem-write 64 #x8018 0 :le) (mem-write 32 #x8020 0 :le)
;; ROOT_PARAMETER: type at 0, the payload at 8, visibility at 24 (ALL = 0; PIXEL = 5)
(mem-write 32 #x8100 0 :le) (mem-write 32 #x8108 1 :le) (mem-write 64 #x8110 #x8200 :le) (mem-write 32 #x8118 0 :le)
(mem-write 32 #x8120 1 :le) (mem-write 32 #x8128 3 :le) (mem-write 32 #x812C 0 :le) (mem-write 32 #x8130 2 :le)
(mem-write 32 #x8138 5 :le)
;; DESCRIPTOR_RANGE: SRV (0), 1 descriptor, base 0, space 0, offset 0 (20 bytes in version 1.0)
(mem-write 32 #x8200 0 :le) (mem-write 32 #x8204 1 :le) (mem-write 32 #x8208 0 :le)
(mem-write 32 #x820C 0 :le) (mem-write 32 #x8210 0 :le)

;; the blob pointer and the error blob at #x8300 and #x8308
(rt-check "serialize the 1.0 description" (d3-serialize-root-signature #x8000 1 #x8300 #x8308) 0)
(defvar *rt-blob* (rt-word #x8300))
(rt-check "its error blob is null" (rt-word #x8308) 0)
(rt-check "the blob's size" (d3-blob-size *rt-blob*) 132)
(rt-check "the container's tag" (mem-read 32 (d3-blob-data *rt-blob*) :le) #x43425844)
(rt-check "the RTS0 tag" (mem-read 32 (+ (d3-blob-data *rt-blob*) 36) :le) #x30535452)
(rt-check "the container's checksum" (if (d3-dxbc-sum-ok (d3-blob-data *rt-blob*) 132) 1 0) 1)
(rt-check "the version word" (mem-read 32 (+ (d3-blob-data *rt-blob*) 44) :le) 1)
(rt-check "the parameter count" (mem-read 32 (+ (d3-blob-data *rt-blob*) 48) :le) 2)

;; a null description and a version other than 1.0 are E_INVALIDARG
(rt-check "a null description" (d3-serialize-root-signature 0 1 #x8300 #x8308) +hr-e-invalidarg+)
(rt-check "version 1.1 through the 1.0 entry" (d3-serialize-root-signature #x8000 2 #x8300 #x8308) +hr-e-invalidarg+)

;; the version 1.1 description (versioned) at #x8400: version 2 at 0, the description at 8, a CBV at #x8500
(mem-write 32 #x8400 2 :le) (mem-write 32 #x8408 1 :le) (mem-write 64 #x8410 #x8500 :le)
(mem-write 32 #x8418 0 :le)
(mem-write 64 #x8420 0 :le) (mem-write 32 #x8428 0 :le)
(mem-write 32 #x8500 2 :le) (mem-write 32 #x8504 0 :le)
(mem-write 32 #x8508 1 :le) (mem-write 32 #x850C 0 :le) (mem-write 32 #x8510 0 :le)
(rt-check "serialize the versioned 1.1 description" (d3-serialize-versioned #x8400 #x8320 #x8328) 0)
(defvar *rt-blob11* (rt-word #x8320))
;; 32 (DXBC header) + 4 (the chunk's offset) + 8 (its tag and size) + 24 (RTS0 1.1's header) + 12 (the parameter) + 12 (its
;; root descriptor: register, space, flags; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, shader_write_root_descriptor1)
(rt-check "the 1.1 blob's size" (d3-blob-size *rt-blob11*) 92)
(rt-check "the 1.1 version word" (mem-read 32 (+ (d3-blob-data *rt-blob11*) 44) :le) 2)

;; a root signature from the 1.0 blob: E_INVALIDARG for a constant of 65 values (cost 65 > 64), else an object
(rt-check "create the root signature" (d3-dev-create-rootsig *rt-dev* (d3-blob-data *rt-blob*) 132 #x5000 #x8600) 0)
(defvar *rt-rs* (rt-word #x8600))
(rt-check "its kind" (d3-kind-of *rt-rs*) +d3-k-rootsig+)
;; D3D12_ROOT_CONSTANTS at #x8128: ShaderRegister, RegisterSpace, Num32BitValues (#x8130)
(mem-write 32 #x8130 65 :le)
(rt-check "a constant of 65 values is over the cost" (d3-serialize-root-signature #x8000 1 #x8330 #x8338) 0)
(rt-check "CreateRootSignature refuses the cost" (d3-dev-create-rootsig *rt-dev* (d3-blob-data (rt-word #x8330)) (d3-blob-size (rt-word #x8330)) #x5000 #x8610) +hr-e-invalidarg+)
(mem-write 32 #x8128 3 :le)

;; heaps: an UPLOAD heap of 128 KiB, alignment 0 (64 KiB), its desc back through GetDesc; alignment 4 KiB is E_INVALIDARG
(mem-write 64 #x8700 #x20000 :le) (mem-write 32 #x8708 2 :le) (mem-write 32 #x870C 0 :le) (mem-write 32 #x8710 0 :le)
(mem-write 32 #x8714 0 :le) (mem-write 32 #x8718 0 :le) (mem-write 64 #x8720 0 :le) (mem-write 32 #x8728 0 :le)
(rt-check "create the heap" (d3-dev-create-memheap *rt-dev* #x8700 #x5000 #x8620) 0)
(defvar *rt-heap* (rt-word #x8620))
(d3-heap-get-desc #x8740 *rt-heap*)
(rt-check "the heap's size from GetDesc" (rt-word #x8740) #x20000)
(rt-check "the heap's type" (mem-read 32 #x8748 :le) 2)
(rt-check "the heap's alignment is 64 KiB" (rt-word #x8760) 65536)
(mem-write 64 #x8720 4096 :le)
(rt-check "a 4 KiB alignment is E_INVALIDARG" (d3-dev-create-memheap *rt-dev* #x8700 #x5000 #x8630) +hr-e-invalidarg+)

;; a buffer of 4096 bytes: the allocation info is 64 KiB size and 64 KiB alignment
;; D3D12_RESOURCE_DESC: Dimension 0 (BUFFER = 1), Alignment 8, Width 16, Height 24, DepthOrArraySize 28,
;; MipLevels 30, Format 32, SampleDesc.Count 36, Quality 40, Layout 44 (ROW_MAJOR = 1), Flags 48
(mem-write 32 #x8800 1 :le) (mem-write 64 #x8808 0 :le) (mem-write 64 #x8810 4096 :le)
(mem-write 32 #x8818 1 :le) (mem-write 16 #x881C 1 :le) (mem-write 16 #x881E 1 :le) (mem-write 32 #x8820 0 :le)
(mem-write 32 #x8824 1 :le) (mem-write 32 #x8828 0 :le) (mem-write 32 #x882C 1 :le) (mem-write 32 #x8830 0 :le)
(d3-dev-alloc-info #x8840 *rt-dev* 0 1 #x8800)
(rt-check "the allocation size" (rt-word #x8840) 65536)
(rt-check "the allocation alignment" (rt-word #x8848) 65536)

;; a placed buffer at offset 0 of the heap is made; at an offset of 4 KiB it is E_NOTIMPL (vkd3d's FIXME, index 580)
(rt-check "place the buffer at offset 0" (d3-dev-create-placed *rt-dev* *rt-heap* 0 #x8800 0 0 #x5000 #x8650) 0)
(rt-check "place at an unaligned offset" (d3-dev-create-placed *rt-dev* *rt-heap* 4096 #x8800 0 0 #x5000 #x8660) +hr-e-notimpl+)

;; query heaps: an OCCLUSION one; SO statistics is E_NOTIMPL; a type past 2 is E_INVALIDARG
(mem-write 32 #x8900 0 :le) (mem-write 32 #x8904 4 :le) (mem-write 32 #x8908 0 :le)
(rt-check "an occlusion query heap" (d3-dev-create-queryheap *rt-dev* #x8900 #x5000 #x8670) 0)
(mem-write 32 #x8900 3 :le)
(rt-check "SO statistics is E_NOTIMPL" (d3-dev-create-queryheap *rt-dev* #x8900 #x5000 #x8680) +hr-e-notimpl+)
(mem-write 32 #x8900 9 :le)
(rt-check "a query type past 2 is E_INVALIDARG" (d3-dev-create-queryheap *rt-dev* #x8900 #x5000 #x8690) +hr-e-invalidarg+)

;; command signatures: one DRAW (type 0) is kept; a DRAW before another argument is E_INVALIDARG
;; COMMAND_SIGNATURE_DESC: ByteStride 0, NumArgumentDescs 4, pArgumentDescs 8, NodeMask 16; each argument 16 bytes
(mem-write 32 #x8A00 16 :le) (mem-write 32 #x8A04 1 :le) (mem-write 64 #x8A08 #x8A40 :le) (mem-write 32 #x8A10 0 :le)
(mem-write 32 #x8A40 0 :le)
(mem-write 32 #x8A50 0 :le)
(rt-check "a draw command signature" (d3-dev-create-cmdsig *rt-dev* #x8A00 0 #x5000 #x86A0) 0)
(mem-write 32 #x8A04 2 :le)
(rt-check "a draw before another argument" (d3-dev-create-cmdsig *rt-dev* #x8A00 0 #x5000 #x86B0) +hr-e-invalidarg+)

(if (= *rt-fail* 0) (format t "PASS: root signatures, heaps and placed resources~%") (format t "~D failed~%" *rt-fail*))
