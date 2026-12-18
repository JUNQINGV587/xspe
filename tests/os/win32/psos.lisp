;;;; psos.lisp - win32_psos: pipeline state objects, their records and their copies (d3d/d3dpso.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; vkd3d's rules ([WINE1123] libs/vkd3d/libs/vkd3d/state.c, device.c): a compute state needs its CS (a null one is
;;;; E_INVALIDARG *(unverified, see d3dpso.lisp)*), a graphics state's stages are optional, a stream with both a VS and
;;;; a CS is E_INVALIDARG. The bytecode copies equal the originals and are not the title's memory; the root signature is
;;;; held (one reference more). A null root signature is refused (the embedded RTS0 is not parsed), as is a StreamOutput.

(in-package :os.win32)

(defvar *ps-fail* 0)
(defun ps-check (what got want)
  (unless (eql got want)
    (incf *ps-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; the n bytes at a and at b are equal -> T
(defun ps-same (a b n)
  (dotimes (i n t)
    (unless (= (mem-read 8 (+ a i)) (mem-read 8 (+ b i)))
      (return nil))))

;; the IIDs: IUnknown at #x5000 (as lists.lisp), ID3D12PipelineState at #x5020 (its Data4 as the 64-bit little-endian word)
(mem-write 64 #x5000 0 :le)
(mem-write 64 #x5008 #x46000000000000C0 :le)
(mem-write 32 #x5020 #x765A30F3 :le)
(mem-write 16 #x5024 #xF624 :le)
(mem-write 16 #x5026 #x4C6F :le)
(mem-write 64 #x5028 #x45246248E9AC28A8 :le)

;; the device, and a root signature object (a kind of its own, refs 1)
(defvar *ps-dev* (d3-new +d3-k-device+ 0 1))
(defvar *ps-root* (d3-new +d3-k-rootsig+ 0 1))
(ps-check "the device is a device" (d3-kind-of *ps-dev*) +d3-k-device+)

;; the bytecodes (the title's memory): CS 16 bytes at #x5100, VS 24 bytes at #x5200, PS 32 bytes at #x5280
(dotimes (i 16) (mem-write 8 (+ #x5100 i) (+ 17 (* 3 i))))
(dotimes (i 24) (mem-write 8 (+ #x5200 i) (+ 5 (* 7 i))))
(dotimes (i 32) (mem-write 8 (+ #x5280 i) (+ 9 (* 11 i))))

;; the semantic names: "POSITION" at #x5300 and "COLOR" at #x5320, each with its NUL
(loop for c across "POSITION" for i from 0 do (mem-write 8 (+ #x5300 i) (char-code c)))
(mem-write 8 (+ #x5300 8) 0)
(loop for c across "COLOR" for i from 0 do (mem-write 8 (+ #x5320 i) (char-code c)))
(mem-write 8 (+ #x5320 5) 0)

;; the input layout (the title's memory): POSITION as R32G32B32A32_FLOAT (2) and COLOR as R8G8B8A8_UNORM (28)
(mem-write 64 #x5800 #x5300 :le) (mem-write 32 #x5808 0 :le) (mem-write 32 #x580C 2 :le)
(mem-write 32 #x5810 0 :le) (mem-write 32 #x5814 0 :le) (mem-write 32 #x5818 0 :le) (mem-write 32 #x581C 0 :le)
(mem-write 64 #x5820 #x5320 :le) (mem-write 32 #x5828 0 :le) (mem-write 32 #x582C 28 :le)
(mem-write 32 #x5830 0 :le) (mem-write 32 #x5834 16 :le) (mem-write 32 #x5838 0 :le) (mem-write 32 #x583C 0 :le)

;; a compute description at #x5700 (root, CS, NodeMask, CachedPSO, Flags), 56 bytes
(defun ps-cdesc (d root ptr len)
  (guest-zero d 56)
  (mem-write 64 d root :le)
  (mem-write 64 (+ d 8) ptr :le)
  (mem-write 64 (+ d 16) len :le))

;; a graphics description (D3D12_GRAPHICS_PIPELINE_STATE_DESC, 656 bytes) at D: VS and PS, one RT of R8G8B8A8_UNORM,
;; the input layout at #x5800 of two elements, the mask all ones, the rasterizer solid, the depth enabled, TRIANGLE
(defun ps-gdesc (d root vs vsn ps psn)
  (guest-zero d 656)
  (mem-write 64 d root :le)
  (mem-write 64 (+ d 8) vs :le)
  (mem-write 64 (+ d 16) vsn :le)
  (mem-write 64 (+ d 24) ps :le)
  (mem-write 64 (+ d 32) psn :le)
  (mem-write 8 (+ d 164) 15)
  (mem-write 32 (+ d 448) #xFFFFFFFF :le)
  (mem-write 32 (+ d 452) 3 :le)
  (mem-write 32 (+ d 456) 3 :le)
  (mem-write 32 (+ d 476) 1 :le)
  (mem-write 32 (+ d 496) 1 :le)
  (mem-write 32 (+ d 504) 2 :le)
  (mem-write 64 (+ d 552) #x5800 :le)
  (mem-write 32 (+ d 560) 2 :le)
  (mem-write 32 (+ d 572) 3 :le)
  (mem-write 32 (+ d 576) 1 :le)
  (mem-write 32 (+ d 580) 28 :le)
  (mem-write 32 (+ d 616) 1 :le)
  nil)

;;; ---- the compute state ----------------------------------------------------------------------------------------
(ps-cdesc #x5700 *ps-root* #x5100 16)
(mem-write 64 #x5900 0 :le)
(ps-check "compute: S_OK" (d3-pso-compute *ps-dev* #x5700 #x5000 #x5900) 0)
(defvar *ps-c* (mem-read 64 #x5900 :le))
(ps-check "compute: an object of the pipeline kind" (d3-kind-of *ps-c*) +d3-k-pso+)
(defvar *ps-cr* (d3-payload *ps-c*))
(ps-check "compute: a compute record" (pso-word *ps-cr* +pso-kind+) +pso-compute+)
(ps-check "compute: the root signature held" (pso-word *ps-cr* +pso-root+) *ps-root*)
(ps-check "compute: one reference more on the root signature" (mem-read 64 (+ *ps-root* 16) :le) 2)
(ps-check "compute: the CS pointer is a copy" (if (= (pso-word *ps-cr* (+ +pso-stage+ 80)) #x5100) 0 1) 1)
(ps-check "compute: the CS length" (pso-word *ps-cr* (+ +pso-stage+ 88)) 16)
(ps-check "compute: the CS bytes equal the original" (if (ps-same (pso-word *ps-cr* (+ +pso-stage+ 80)) #x5100 16) 1 0) 1)
(ps-check "compute: the object's references" (mem-read 64 (+ *ps-c* 16) :le) 1)

;; QueryInterface of the pipeline state's own IID (pso-out) gives the same object, one reference more
(mem-write 64 #x5908 0 :le)
(ps-check "compute: the pipeline state's IID" (pso-out *ps-c* #x5020 #x5908) 0)
(ps-check "compute: the same object" (mem-read 64 #x5908 :le) *ps-c*)
(ps-check "compute: its reference from the query" (mem-read 64 (+ *ps-c* 16) :le) 2)

;; a null CS is refused as vkd3d refuses it (E_INVALIDARG), and the out pointer is null
(ps-cdesc #x5720 *ps-root* 0 0)
(mem-write 64 #x5920 #x1234 :le)
(ps-check "compute: a null CS is E_INVALIDARG" (d3-pso-compute *ps-dev* #x5720 #x5000 #x5920) +hr-e-invalidarg+)
(ps-check "compute: its out pointer null" (mem-read 64 #x5920 :le) 0)

;;; ---- the graphics state: a VS, a PS and an input layout -------------------------------------------------------
(ps-gdesc #x5400 *ps-root* #x5200 24 #x5280 32)
(mem-write 64 #x5910 0 :le)
(ps-check "graphics: S_OK" (d3-pso-graphics *ps-dev* #x5400 #x5000 #x5910) 0)
(defvar *ps-g* (mem-read 64 #x5910 :le))
(ps-check "graphics: an object of the pipeline kind" (d3-kind-of *ps-g*) +d3-k-pso+)
(defvar *ps-gr* (d3-payload *ps-g*))
(ps-check "graphics: a graphics record" (pso-word *ps-gr* +pso-kind+) +pso-graphics+)
(ps-check "graphics: the root signature held" (pso-word *ps-gr* +pso-root+) *ps-root*)
(ps-check "graphics: the VS pointer is a copy" (if (= (pso-word *ps-gr* +pso-stage+) #x5200) 0 1) 1)
(ps-check "graphics: the VS length" (pso-word *ps-gr* (+ +pso-stage+ 8)) 24)
(ps-check "graphics: the VS bytes equal the original" (if (ps-same (pso-word *ps-gr* +pso-stage+) #x5200 24) 1 0) 1)
(ps-check "graphics: the PS pointer is a copy" (if (= (pso-word *ps-gr* (+ +pso-stage+ 16)) #x5280) 0 1) 1)
(ps-check "graphics: the PS length" (pso-word *ps-gr* (+ +pso-stage+ 24)) 32)
(ps-check "graphics: the PS bytes equal the original" (if (ps-same (pso-word *ps-gr* (+ +pso-stage+ 16)) #x5280 32) 1 0) 1)
(ps-check "graphics: no CS" (pso-word *ps-gr* (+ +pso-stage+ 80)) 0)
(ps-check "graphics: two input elements" (pso-word *ps-gr* +pso-nelem+) 2)
(defvar *ps-elems* (pso-word *ps-gr* +pso-elems+))
(ps-check "graphics: the element array is a copy" (if (= *ps-elems* #x5800) 0 1) 1)
(ps-check "graphics: the first name is a copy of POSITION" (if (ps-same (mem-read 64 *ps-elems* :le) #x5300 9) 1 0) 1)
(ps-check "graphics: the second name is a copy of COLOR" (if (ps-same (mem-read 64 (+ *ps-elems* 32) :le) #x5320 6) 1 0) 1)
(ps-check "graphics: the second element's format" (mem-read 32 (+ *ps-elems* 44) :le) 28)
(ps-check "graphics: one render target" (pso-word *ps-gr* +pso-nrt+) 1)
(ps-check "graphics: its format" (pso-rtv *ps-gr* 0) 28)
(ps-check "graphics: the topology type" (pso-word *ps-gr* +pso-topo+) 3)
(ps-check "graphics: the blend write mask copied" (mem-read 8 (+ *ps-gr* +pso-blend+ 44)) 15)

;; a null root signature is refused (E_NOTIMPL): the embedded one is not parsed here
(ps-gdesc #x5400 0 #x5200 24 #x5280 32)
(mem-write 64 #x5930 #x1234 :le)
(ps-check "graphics: a null root signature is E_NOTIMPL" (d3-pso-graphics *ps-dev* #x5400 #x5000 #x5930) +hr-e-notimpl+)
(ps-check "graphics: its out pointer null" (mem-read 64 #x5930 :le) 0)

;; a StreamOutput with entries is refused (E_NOTIMPL)
(ps-gdesc #x5400 *ps-root* #x5200 24 #x5280 32)
(mem-write 32 (+ #x5400 96) 1 :le)
(mem-write 64 #x5950 0 :le)
(ps-check "graphics: a StreamOutput is E_NOTIMPL" (d3-pso-graphics *ps-dev* #x5400 #x5000 #x5950) +hr-e-notimpl+)

;;; ---- the stream form: a root signature and a VS (graphics), and a VS with a CS (E_INVALIDARG) ---------------
;; subobject 0 (root) at offset 0: its pointer at 8; subobject 1 (VS) at offset 16: its pointer at 24, length at 32
(mem-write 32 #x5B00 0 :le)
(mem-write 64 #x5B08 *ps-root* :le)
(mem-write 32 #x5B10 1 :le)
(mem-write 64 #x5B18 #x5200 :le)
(mem-write 64 #x5B20 24 :le)
(mem-write 64 #x5A00 40 :le)
(mem-write 64 #x5A08 #x5B00 :le)
(mem-write 64 #x5940 0 :le)
(ps-check "stream: S_OK" (d3-pso-stream *ps-dev* #x5A00 #x5000 #x5940) 0)
(defvar *ps-s* (mem-read 64 #x5940 :le))
(defvar *ps-sr* (d3-payload *ps-s*))
(ps-check "stream: a graphics record" (pso-word *ps-sr* +pso-kind+) +pso-graphics+)
(ps-check "stream: the root signature held" (pso-word *ps-sr* +pso-root+) *ps-root*)
(ps-check "stream: the VS bytes equal the original" (if (ps-same (pso-word *ps-sr* +pso-stage+) #x5200 24) 1 0) 1)

;; subobject 2 (CS) at offset 40: its pointer at 48, length at 56; the size 64
(mem-write 32 #x5B28 6 :le)
(mem-write 64 #x5B30 #x5100 :le)
(mem-write 64 #x5B38 16 :le)
(mem-write 64 #x5A10 64 :le)
(mem-write 64 #x5A18 #x5B00 :le)
(mem-write 64 #x5950 0 :le)
(ps-check "stream: a VS and a CS are E_INVALIDARG" (d3-pso-stream *ps-dev* #x5A10 #x5000 #x5950) +hr-e-invalidarg+)
(ps-check "stream: its out pointer null" (mem-read 64 #x5950 :le) 0)

(if (= *ps-fail* 0) (format t "PASS: pipeline state objects~%") (format t "~D failed~%" *ps-fail*))
