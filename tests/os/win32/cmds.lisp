;;;; cmds.lisp - win32_cmds: recorded copies and a depth clear, run at ExecuteCommandLists (d3/d3dcmd.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A list records a buffer copy, a texture copy of a footprint into a texture and back, and two depth clears of
;;;; D32_FLOAT. Nothing runs at recording: the source written after the buffer copy is recorded is what arrives, as
;;;; vkd3d's ExecuteCommandLists runs the recorded buffer ([WINE1123] libs/vkd3d/libs/vkd3d/command.c,
;;;; d3d12_command_queue_ExecuteCommandLists). A Reset empties the stream. The descriptor records of d3ddesc.lisp are
;;;; not loaded here: the DSV handle D000h is stubbed as a view of the depth texture, format 40.

(in-package :os.win32)

(defvar *cm-fail* 0)
(defun cm-check (what got want)
  (unless (eql got want)
    (incf *cm-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; the descriptor stubs (d3ddesc.lisp is not loaded here): DSV handle D000h, a view of *CM-DSV-RES* in format 40
(defvar *cm-dsv-res* 0)
(defun d3-desc-type (h) (if (= h #xD000) 6 0))
(defun d3-desc-res (h) (if (= h #xD000) *cm-dsv-res* 0))
(defun d3-desc-format (h) (if (= h #xD000) 40 0))

;; the device, a DIRECT queue, an allocator and a DIRECT list: the IUnknown IID at 5000h (every kind accepts it)
(mem-write 64 #x5000 0 :le)
(mem-write 64 #x5008 #x46000000000000C0 :le)
(defvar *cm-dev* (d3-new +d3-k-device+ 0 1))
(mem-write 32 #x6000 0 :le) (mem-write 32 #x6004 0 :le) (mem-write 32 #x6008 0 :le)
(d3-dev-create-queue *cm-dev* #x6000 #x5000 #x7000)
(defvar *cm-queue* (mem-read 64 #x7000 :le))
(d3-dev-create-alloc *cm-dev* 0 #x5000 #x7100)
(defvar *cm-alloc* (mem-read 64 #x7100 :le))
(d3-dev-create-list *cm-dev* 0 0 *cm-alloc* 0 #x5000 #x7200)
(defvar *cm-list* (mem-read 64 #x7200 :le))

;; a resource of HEAP (2 UPLOAD, 1 DEFAULT) and the description DIM (1 buffer, 3 a 2D texture), W x H x DD, MIPS, FMT:
;; its object
(defun cm-desc (dim w h dd mips fmt)
  (dotimes (i 14) (mem-write 32 (+ #x8100 (* 4 i)) 0 :le))
  (mem-write 32 #x8100 dim :le) (mem-write 64 #x8110 w :le) (mem-write 32 #x8118 h :le)
  (mem-write 16 #x811C dd :le) (mem-write 16 #x811E mips :le) (mem-write 32 #x8120 fmt :le)
  (mem-write 32 #x8124 1 :le) (mem-write 32 #x812C (if (= dim 1) 1 0) :le))
(defun cm-res (heap dim w h dd mips fmt)
  (mem-write 32 #x8000 heap :le)
  (cm-desc dim w h dd mips fmt)
  (d3-dev-create-resource *cm-dev* #x8000 0 #x8100 0 0 #x5000 #x7300)
  (mem-read 64 #x7300 :le))

;; a pattern of the bytes of the texture (32 bytes a row, 4 bytes a texel): the byte K of the packed texture
(defun cm-pat (k) (logand (+ (* k 3) 5) #xFF))

;; 1. a buffer copy of 100h bytes: the source is written after the copy is recorded
(defvar *cm-src* (cm-res 2 1 #x1000 1 1 1 0))
(defvar *cm-dst* (cm-res 1 1 #x1000 1 1 1 0))
(defvar *cm-smem* (d3-res-mem (d3-res-of *cm-src*)))
(defvar *cm-dmem* (d3-res-mem (d3-res-of *cm-dst*)))
(dotimes (i #x200) (mem-write 8 (+ *cm-dmem* i) 0))
(cm-check "the stream is made at the first record" (mem-read 64 (+ *cm-list* 24) :le) 0)
(d3-c-copy-buf *cm-list* *cm-dst* #x100 *cm-src* #x200 #x100)
(cm-check "its stream holds a head and a continuation" (mem-read 32 (mem-read 64 (+ *cm-list* 24) :le) :le) 2)
(dotimes (i #x100) (mem-write 8 (+ *cm-smem* #x200 i) (logand (+ i #x30) #xFF)))
(cm-check "nothing is copied at recording" (mem-read 8 (+ *cm-dmem* #x100)) 0)

;; 2. a texture of 8 x 8 R8G8B8A8_UNORM (28): a footprint of a buffer (row pitch 256) copied into it, and back into
;; a second buffer at 400h (the texture side is the packed layout, 32 bytes a row)
(defvar *cm-tex* (cm-res 1 3 8 8 1 1 28))
(defvar *cm-tmem* (d3-res-mem (d3-res-of *cm-tex*)))
(defvar *cm-fbuf* (cm-res 2 1 #x1000 1 1 1 0))
(defvar *cm-fmem* (d3-res-mem (d3-res-of *cm-fbuf*)))
(defvar *cm-b2* (cm-res 2 1 #x1000 1 1 1 0))
(defvar *cm-b2mem* (d3-res-mem (d3-res-of *cm-b2*)))
;; the locations: the texture (type 0, subresource 0) at 9600h, the footprint of the buffer (type 1) at 9640h, and the
;; footprint of the second buffer at 9680h, the texture again at 96C0h (D3D12_TEXTURE_COPY_LOCATION, include/d3d12.idl)
(mem-write 64 #x9600 *cm-tex* :le) (mem-write 32 #x9608 0 :le) (mem-write 32 #x9610 0 :le)
(mem-write 64 #x9640 *cm-fbuf* :le) (mem-write 32 #x9648 1 :le) (mem-write 64 #x9650 0 :le)
(mem-write 32 #x9658 28 :le) (mem-write 32 #x965C 8 :le) (mem-write 32 #x9660 8 :le) (mem-write 32 #x9664 1 :le)
(mem-write 32 #x9668 256 :le)
(mem-write 64 #x9680 *cm-b2* :le) (mem-write 32 #x9688 1 :le) (mem-write 64 #x9690 #x400 :le)
(mem-write 32 #x9698 28 :le) (mem-write 32 #x969C 8 :le) (mem-write 32 #x96A0 8 :le) (mem-write 32 #x96A4 1 :le)
(mem-write 32 #x96A8 256 :le)
(mem-write 64 #x96C0 *cm-tex* :le) (mem-write 32 #x96C8 0 :le) (mem-write 32 #x96D0 0 :le)
(d3-c-copy-tex *cm-list* #x9600 0 0 0 #x9640 0)
(d3-c-copy-tex *cm-list* #x9680 0 0 0 #x96C0 0)
(dotimes (y 8)
  (dotimes (x 8)
    (dotimes (c 4)
      (mem-write 8 (+ *cm-fmem* (* y 256) (* x 4) c) (cm-pat (+ (* y 32) (* x 4) c))))))
(cm-check "the texture is empty before the execute" (mem-read 8 (+ *cm-tmem* 5)) 0)

;; 3. depth clears of D32_FLOAT (40): a 4 x 4 texture, the whole of it at 0.5, then the rectangle (0,0)-(2,2) at 0.25
(defvar *cm-dtex* (cm-res 1 3 4 4 1 1 40))
(defvar *cm-dmem2* (d3-res-mem (d3-res-of *cm-dtex*)))
(setq *cm-dsv-res* *cm-dtex*)
(dotimes (i 64) (mem-write 8 (+ *cm-dmem2* i) 0))
(mem-write 64 #x9700 0 :le) (mem-write 64 #x9708 #x0000000200000002 :le)
(d3-c-clear-dsv *cm-list* #xD000 1 0.5 0 0 0)
(d3-c-clear-dsv *cm-list* #xD000 1 0.25 0 1 #x9700)
(cm-check "the depth is not written before the execute" (mem-read 32 *cm-dmem2* :le) 0)

;; 4. the state calls are recorded, and the list is closed and run
(d3-c-topology *cm-list* 4)
(cm-check "the records: two copies of two, two clears of one, a topology" (mem-read 32 (mem-read 64 (+ *cm-list* 24) :le) :le) 9)
(cm-check "the list closes" (d3-l-close *cm-list*) 0)
(mem-write 64 #x9500 *cm-list* :le)
(d3-q-execute *cm-queue* 1 #x9500)

;; the buffer copy: the source written after the recording arrives
(cm-check "the buffer copy runs at the execute" (mem-read 8 (+ *cm-dmem* #x100)) #x30)
(cm-check "its last byte" (mem-read 8 (+ *cm-dmem* #x1FF)) (logand (+ #xFF #x30) #xFF))
;; the texture of the footprint: the texel K of the packed layout, and the second buffer's rows
(cm-check "the texture from the footprint" (mem-read 8 (+ *cm-tmem* 0)) (cm-pat 0))
(cm-check "the texture's last texel" (mem-read 8 (+ *cm-tmem* 255)) (cm-pat 255))
(cm-check "the second buffer's row 1, texel 1"
          (mem-read 8 (+ *cm-b2mem* #x400 256 4 1)) (cm-pat (+ 32 4 1)))
(cm-check "the second buffer's row 7, texel 7"
          (mem-read 8 (+ *cm-b2mem* #x400 (* 7 256) 28 3)) (cm-pat (+ (* 7 32) 28 3)))
;; the depth: the whole texture at 0.5 (3F000000h), then the rectangle at 0.25 (3E800000h)
(cm-check "the rectangle's texel (1,1)" (mem-read 32 (+ *cm-dmem2* (* 4 (+ 4 1))) :le) #x3E800000)
(cm-check "the texel (3,3) is the whole clear" (mem-read 32 (+ *cm-dmem2* (* 4 15)) :le) #x3F000000)
(cm-check "the texel (2,0) is outside the rectangle" (mem-read 32 (+ *cm-dmem2* 8) :le) #x3F000000)

;; 5. Reset empties the stream: a second execute of the reset list runs nothing
(cm-check "a reset of the closed list" (d3-l-reset-cmds *cm-list* *cm-alloc* 0) 0)
(cm-check "the stream is empty after the reset" (mem-read 32 (mem-read 64 (+ *cm-list* 24) :le) :le) 0)
(mem-write 8 (+ *cm-b2mem* #x400) 0)
(cm-check "the list closes again" (d3-l-close *cm-list*) 0)
(d3-q-execute *cm-queue* 1 #x9500)
(cm-check "the reset list copies nothing" (mem-read 8 (+ *cm-b2mem* #x400)) 0)

(if (= *cm-fail* 0) (format t "PASS: recorded command lists~%") (format t "~D failed~%" *cm-fail*))
