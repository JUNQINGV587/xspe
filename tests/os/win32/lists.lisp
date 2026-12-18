;;;; lists.lisp - win32_lists: command queues, allocators and lists of each type, and Map of an upload buffer.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Unity's player makes a DIRECT, a COMPUTE and a COPY queue and a list of each, then records copies; the
;;;; bridge kept one DIRECT queue and one DIRECT list, refused the rest, and the player called through the null
;;;; list. vkd3d's rules ([WINE1123] libs/vkd3d/libs/vkd3d/command.c): a queue, an allocator and a list take
;;;; DIRECT (0), COMPUTE (2) and COPY (3), else E_NOTIMPL; a list's allocator must be of its type
;;;; (E_INVALIDARG); Close of a closed list and Reset of a recording one are E_FAIL. Map (resource.c,
;;;; d3d12_resource_Map): a buffer on an UPLOAD or READBACK heap gives its memory, a DEFAULT heap's is
;;;; E_INVALIDARG. Each resource is a record in the guest with its own memory (d3dres.lisp): a buffer's GPU
;;;; address is that memory, a texture's layout the bridge's packed one.

(in-package :os.win32)

(defvar *lt-fail* 0)
(defun lt-check (what got want)
  (unless (eql got want)
    (incf *lt-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; a device: an object of its kind; the IID of IUnknown at #x5000 (every kind accepts it)
(defvar *lt-dev* (d3-new +d3-k-device+ 0 1))
(mem-write 64 #x5000 0 :le)
(mem-write 64 #x5008 #x46000000000000C0 :le)
(defun lt-word (a) (mem-read 64 a :le))

;; queues: a DIRECT, a COMPUTE and a COPY one; a BUNDLE (1) one refused
(defun lt-queue (type)
  (mem-write 32 #x6000 type :le) (mem-write 32 #x6004 0 :le) (mem-write 32 #x6008 0 :le)
  (d3-dev-create-queue *lt-dev* #x6000 #x5000 #x7000))
(lt-check "direct queue" (lt-queue 0) 0)
(lt-check "compute queue" (lt-queue 2) 0)
(lt-check "copy queue" (lt-queue 3) 0)
(lt-check "bundle queue" (lt-queue 1) +hr-e-notimpl+)
(lt-check "three queues kept" (isa.dx12::dx12-state-queue-count *d3-dx12*) 3)

;; allocators and lists of each type; the list's GetType its own
(defun lt-alloc (type) (d3-dev-create-alloc *lt-dev* type #x5000 #x7100) (lt-word #x7100))
(defvar *lt-acopy* (lt-alloc 3))
(defvar *lt-adirect* (lt-alloc 0))
(lt-check "bundle allocator" (d3-dev-create-alloc *lt-dev* 1 #x5000 #x7100) +hr-e-notimpl+)
(lt-check "copy list" (d3-dev-create-list *lt-dev* 0 3 *lt-acopy* 0 #x5000 #x7200) 0)
(defvar *lt-lcopy* (lt-word #x7200))
(lt-check "direct list" (d3-dev-create-list *lt-dev* 0 0 *lt-adirect* 0 #x5000 #x7200) 0)
(defvar *lt-ldirect* (lt-word #x7200))
(lt-check "copy list's type" (d3-l-type *lt-lcopy*) 3)
(lt-check "direct list's type" (d3-l-type *lt-ldirect*) 0)
(lt-check "a list of another type's allocator" (d3-dev-create-list *lt-dev* 0 2 *lt-adirect* 0 #x5000 #x7200)
          +hr-e-invalidarg+)

;; close and reset, each list on its own
(lt-check "reset a recording list" (d3-l-reset *lt-lcopy* *lt-acopy* 0) #x80004005)
(lt-check "close the copy list" (d3-l-close *lt-lcopy*) 0)
(lt-check "close it again" (d3-l-close *lt-lcopy*) #x80004005)
(lt-check "the direct list still records" (d3-l-close *lt-ldirect*) 0)
(lt-check "reset with the direct allocator" (d3-l-reset *lt-lcopy* *lt-adirect* 0) +hr-e-invalidarg+)
(lt-check "reset with its own" (d3-l-reset *lt-lcopy* *lt-acopy* 0) 0)
(lt-check "close after the reset" (d3-l-close *lt-lcopy*) 0)

;; Map: a 1000h-byte buffer (dimension 1) on an UPLOAD heap (2), and one on a DEFAULT heap (1)
(defun lt-buffer (heap)
  ;; D3D12_HEAP_PROPERTIES Type; D3D12_RESOURCE_DESC: Dimension 1 (buffer), Width 1000h, Height 1,
  ;; DepthOrArraySize 1, MipLevels 1, Format 0, SampleDesc.Count 1, Layout ROW_MAJOR (1)
  (mem-write 32 #x8000 heap :le)
  (dotimes (i 14) (mem-write 32 (+ #x8100 (* 4 i)) 0 :le))
  (mem-write 32 #x8100 1 :le) (mem-write 64 #x8110 #x1000 :le) (mem-write 32 #x8118 1 :le)
  (mem-write 16 #x811C 1 :le) (mem-write 16 #x811E 1 :le) (mem-write 32 #x8124 1 :le) (mem-write 32 #x812C 1 :le)
  (d3-dev-create-resource *lt-dev* #x8000 0 #x8100 0 0 #x5000 #x7300)
  (lt-word #x7300))
(defvar *lt-up* (lt-buffer 2))
(defvar *lt-def* (lt-buffer 1))
(lt-check "map the upload buffer" (d3-r-map *lt-up* 0 0 #x7400) 0)
(defvar *lt-mem* (lt-word #x7400))
(lt-check "its memory a region" (if (>= *lt-mem* #x400000) 1 0) 1)
(lt-check "map it again: the same memory" (progn (d3-r-map *lt-up* 0 0 #x7400) (lt-word #x7400)) *lt-mem*)
(lt-check "subresource 1" (d3-r-map *lt-up* 1 0 #x7400) +hr-e-invalidarg+)
(lt-check "map the default buffer" (d3-r-map *lt-def* 0 0 #x7400) +hr-e-invalidarg+)

;; the records (d3dres.lisp): a buffer's GPU address is its memory
(lt-check "the buffer's GPU address its memory" (d3-res-gva *lt-up*) *lt-mem*)
(lt-check "a buffer of MipLevels 0" (progn (mem-write 16 #x811E 0 :le)
                                           (d3-dev-create-resource *lt-dev* #x8000 0 #x8100 0 0 #x5000 #x7300))
          +hr-e-invalidarg+)

;; a 64 x 64 2D texture of R8G8B8A8_UNORM (28), MipLevels 0: the full chain of 7 mips, packed
(defun lt-texture (fmt mips)
  (mem-write 32 #x8000 1 :le)
  (dotimes (i 14) (mem-write 32 (+ #x8100 (* 4 i)) 0 :le))
  (mem-write 32 #x8100 3 :le) (mem-write 64 #x8110 64 :le) (mem-write 32 #x8118 64 :le)
  (mem-write 16 #x811C 1 :le) (mem-write 16 #x811E mips :le) (mem-write 32 #x8120 fmt :le)
  (mem-write 32 #x8124 1 :le)
  (mem-write 64 #x7300 #xFFFF :le)
  (list (d3-dev-create-resource *lt-dev* #x8000 0 #x8100 0 0 #x5000 #x7300) (lt-word #x7300)))
(defvar *lt-tex* (second (lt-texture 28 0)))
(lt-check "the texture made" (if (/= *lt-tex* 0) 1 0) 1)
(lt-check "its bytes: 64x64 to 1x1, 4 bytes a texel" (mem-read 64 (+ (d3-payload *lt-tex*) #x50) :le)
          (* 4 (+ 4096 1024 256 64 16 4 1)))
(lt-check "GetDesc returns its place" (d3-res-get-desc *lt-tex* #x9000) #x9000)
(lt-check "GetDesc: the dimension" (mem-read 32 #x9000 :le) 3)
(lt-check "GetDesc: the mips made explicit" (mem-read 16 #x901E :le) 7)
(lt-check "GetDesc: the format" (mem-read 32 #x9020 :le) 28)
(lt-check "a texture has no GPU address" (d3-res-gva *lt-tex*) 0)
(lt-check "map a texture" (d3-r-map *lt-tex* 0 0 #x7400) +hr-e-invalidarg+)
;; BC1 (71), 64 x 64, one mip: 16 x 16 blocks of 8 bytes
(defvar *lt-bc* (second (lt-texture 71 1)))
(lt-check "a BC1 texture's bytes" (mem-read 64 (+ (d3-payload *lt-bc*) #x50) :le) (* 16 16 8))
;; a format with no element size here (R1_UNORM, 66): refused, the out pointer null
(lt-check "an unknown format" (first (lt-texture 66 1)) +hr-e-notimpl+)
(lt-check "its out pointer" (lt-word #x7300) 0)

;; FORMAT_SUPPORT (feature 3): the bits of the format table (src/isa/dx12/format.lisp)
(defun lt-fmt (fmt size)
  (mem-write 32 #x9100 fmt :le) (mem-write 32 #x9104 #xEEEE :le) (mem-write 32 #x9108 #xEEEE :le)
  (d3-dev-check-feature *lt-dev* 3 #x9100 size))
(lt-check "FORMAT_SUPPORT of R8G8B8A8_UNORM" (lt-fmt 28 12) 0)
(lt-check "its Support1" (mem-read 32 #x9104 :le) #x2E4D3F3)
(lt-check "its Support2: typed UAV store and load" (mem-read 32 #x9108 :le) #xC0)
(lt-check "FORMAT_SUPPORT of D32_FLOAT" (lt-fmt 40 12) 0)
(lt-check "its Support1: depth, comparisons" (mem-read 32 #x9104 :le) #x4C105F0)
(lt-check "FORMAT_SUPPORT of BC1_UNORM" (lt-fmt 71 12) 0)
(lt-check "its Support1: sampled only" (mem-read 32 #x9104 :le) #xC013F0)
(lt-check "FORMAT_SUPPORT of R32_UINT" (lt-fmt 42 12) 0)
(lt-check "its Support1 has the index buffer" (logand (mem-read 32 #x9104 :le) 4) 4)
(lt-check "its Support2 has the atomics" (mem-read 32 #x9108 :le) #xFF)
(lt-check "a format with no description (R8G8B8A8_TYPELESS)" (lt-fmt 27 12) +hr-e-invalidarg+)
(lt-check "its bits cleared" (mem-read 32 #x9104 :le) 0)
(lt-check "a size of 16" (lt-fmt 28 16) +hr-e-invalidarg+)

;; MULTISAMPLE_QUALITY_LEVELS (feature 4): one level at one sample, none above (no multisample resource is described)
(defun lt-msaa (fmt count size)
  (mem-write 32 #x9200 fmt :le) (mem-write 32 #x9204 count :le) (mem-write 32 #x9208 0 :le) (mem-write 32 #x920C 7 :le)
  (d3-dev-check-feature *lt-dev* 4 #x9200 size))
(lt-check "quality levels at 1 sample" (lt-msaa 28 1 16) 0)
(lt-check "its one level" (mem-read 32 #x920C :le) 1)
(lt-check "quality levels at 4 samples" (lt-msaa 28 4 16) 0)
(lt-check "none" (mem-read 32 #x920C :le) 0)
(lt-check "a SampleCount of 0" (lt-msaa 28 0 16) +hr-e-fail+)
(lt-check "4 samples of DXGI_FORMAT_UNKNOWN" (lt-msaa 0 4 16) 0)
(lt-check "4 samples of a format with no description" (lt-msaa 27 4 16) +hr-e-invalidarg+)
(lt-check "a size of 12" (lt-msaa 28 1 12) +hr-e-invalidarg+)

;; GetCopyableFootprints (d3dres.lisp, D3D-DEV-FOOTPRINTS): an upload buffer's layout of a description's sub-resources
(defun lt-desc (dim w h dd mips fmt)
  (dotimes (i 14) (mem-write 32 (+ #x8100 (* 4 i)) 0 :le))
  (mem-write 32 #x8100 dim :le) (mem-write 64 #x8110 w :le) (mem-write 32 #x8118 h :le)
  (mem-write 16 #x811C dd :le) (mem-write 16 #x811E mips :le) (mem-write 32 #x8120 fmt :le)
  (mem-write 32 #x8124 1 :le) (mem-write 32 #x812C (if (= dim 1) 1 0) :le))
(defun lt-fp (first count)
  (d3-dev-footprints #x8100 first count #x40 #x9400 #x9600 #x9700 #x9800))
;; 64 x 64 R8G8B8A8_UNORM, 7 mips: mip 0 rows of 256 bytes, mip 1 of 128 in a pitch of 256, at 512-aligned offsets
(lt-desc 3 64 64 1 7 28)
(lt-fp 0 2)
(lt-check "mip 0's offset (the base)" (mem-read 64 #x9400 :le) #x40)
(lt-check "mip 0's format" (mem-read 32 #x9408 :le) 28)
(lt-check "mip 0's width" (mem-read 32 #x940C :le) 64)
(lt-check "mip 0's row pitch" (mem-read 32 #x9418 :le) 256)
(lt-check "mip 0's rows" (mem-read 32 #x9600 :le) 64)
(lt-check "mip 0's row size" (mem-read 64 #x9700 :le) 256)
(lt-check "mip 1's offset" (mem-read 64 #x9420 :le) (+ #x40 16384))
(lt-check "mip 1's height" (mem-read 32 #x9430 :le) 32)
(lt-check "mip 1's row pitch" (mem-read 32 #x9438 :le) 256)
(lt-check "mip 1's row size" (mem-read 64 #x9708 :le) 128)
(lt-check "the total" (mem-read 64 #x9800 :le) (+ 16384 (* 31 256) 128))
;; BC1, 64 x 64: 16 rows of 16 blocks (128 bytes) in a pitch of 256
(lt-desc 3 64 64 1 1 71)
(lt-fp 0 1)
(lt-check "BC1's rows" (mem-read 32 #x9600 :le) 16)
(lt-check "BC1's row size" (mem-read 64 #x9700 :le) 128)
(lt-check "BC1's total" (mem-read 64 #x9800 :le) (+ (* 15 256) 128))
;; a buffer of 1000h bytes: one row of 1000h
(lt-desc 1 #x1000 1 1 1 0)
(lt-fp 0 1)
(lt-check "the buffer's row size" (mem-read 64 #x9700 :le) #x1000)
(lt-check "the buffer's total" (mem-read 64 #x9800 :le) #x1000)
;; D24_UNORM_S8_UINT's plane 1 (sub-resource 1 of one mip): R8_TYPELESS rows in a pitch of 512
(lt-desc 3 64 64 1 1 45)
(lt-fp 1 1)
(lt-check "the stencil plane's format" (mem-read 32 #x9408 :le) 60)
(lt-check "its row pitch" (mem-read 32 #x9418 :le) 512)
(lt-check "its total" (mem-read 64 #x9800 :le) (+ (* 63 512) 64))
;; past the sub-resources: every out filled with FFh, the total ~0
(lt-desc 3 64 64 1 7 28)
(lt-fp 0 8)
(lt-check "a range past the mips: the total" (mem-read 64 #x9800 :le) #xFFFFFFFFFFFFFFFF)
(lt-check "its first offset" (mem-read 64 #x9400 :le) #xFFFFFFFFFFFFFFFF)
(lt-check "its first row count" (mem-read 32 #x9600 :le) #xFFFFFFFF)

(if (= *lt-fail* 0) (format t "PASS: queues, lists and maps~%") (format t "~D failed~%" *lt-fail*))
