;;;; lists.lisp - win32_lists: command queues, allocators and lists of each type, and Map of an upload buffer.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Unity's player makes a DIRECT, a COMPUTE and a COPY queue and a list of each, then records copies; the
;;;; bridge kept one DIRECT queue and one DIRECT list, refused the rest, and the player called through the null
;;;; list. vkd3d's rules ([WINE1123] libs/vkd3d/libs/vkd3d/command.c): a queue, an allocator and a list take
;;;; DIRECT (0), COMPUTE (2) and COPY (3), else E_NOTIMPL; a list's allocator must be of its type
;;;; (E_INVALIDARG); Close of a closed list and Reset of a recording one are E_FAIL. Map (resource.c,
;;;; d3d12_resource_Map): a buffer on an UPLOAD or READBACK heap gives its memory, a DEFAULT heap's is
;;;; E_INVALIDARG.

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
  ;; DepthOrArraySize 1, MipLevels 1, Format 0, SampleDesc.Count 1
  (mem-write 32 #x8000 heap :le)
  (dotimes (i 14) (mem-write 32 (+ #x8100 (* 4 i)) 0 :le))
  (mem-write 32 #x8100 1 :le) (mem-write 64 #x8110 #x1000 :le) (mem-write 32 #x8118 1 :le)
  (mem-write 16 #x811C 1 :le) (mem-write 16 #x811E 1 :le) (mem-write 32 #x8124 1 :le)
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

(if (= *lt-fail* 0) (format t "PASS: queues, lists and maps~%") (format t "~D failed~%" *lt-fail*))
