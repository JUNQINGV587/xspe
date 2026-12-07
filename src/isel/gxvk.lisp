;;;; gxvk.lisp - the pair GX -> Vulkan: the GameCube's triangles through the presenter, the EFB a Vulkan image.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; GX (src/isa/gx) transforms the vertices on the CPU, as its reference
;;;; rasterizer does, and hands each triangle to its host (GX-HOST-TRIANGLE,
;;;; bound here by src/sys/gc/gpuvk.lisp); the registers are derived into the
;;;; abstract graphics state (ISA.GX:GX-DERIVE). What only GX needs on
;;;; Vulkan is here. Package GXVK. The binding contract with the shaders is
;;;; in src/present/envgx.lisp's header (envshade's GX mode, in integers).
;;;;
;;;;   batch      triangles are kept until a register changes (GX-HOST-FLUSH),
;;;;              a copy or the CPU reads the EFB, or the batch is full; then
;;;;              drawn in one draw. A vertex is 44 floats: the clip position
;;;;              (the reference's screen position over the EFB's 640 x 528,
;;;;              depth over 2^24 - 1, times w), colour 0 and 1 (each channel
;;;;              / 255), texture coordinates 0-7 (s t q 0)
;;;;   targets    the EFB's colour, an RGBA8 image of 640 x 528 (gx-efb-rgba8),
;;;;              and its depth (gx-efb-z24), the presenter's targets at keys no
;;;;              guest address has; the viewport the whole EFB, depth 0 to 1
;;;;   fragments  the TEV in integers (PRESENT-GX-MODULE), one module per
;;;;              state (PRESENT-GX-KEY), cached
;;;;   textures   texture maps 0-7 decoded on the CPU (ISA.GX:TEX-TEXEL, every
;;;;              format, TLUTs) into RGBA8 images, image row r = texture row
;;;;              r; cached by address, format, size and TLUT, checked by a
;;;;              hash of their bytes once a frame; the base level only. The
;;;;              modules, samplers, views and textures are kept in the
;;;;              presenter's PAIR-CACHE (src/present/paircache.lisp), as the
;;;;              PICA's pair keeps its own
;;;;   coherence  the EFB is the GPU's: before a copy or the CPU reads it
;;;;              (GX-HOST-SYNC; GX-HOST-SYNC-DEPTH for a depth copy or read) its
;;;;              colour or depth is read back into the reference's (FL-COLOR,
;;;;              FL-DEPTH), drawn since; what the CPU's side changes there (a
;;;;              copy's clear: GX-HOST-CLEAR; the CPU's write: GX-HOST-POKED) is
;;;;              loaded back before the next draw, the depth a clear writes
;;;;              cleared on the GPU too. Not yet: the copies kept on the GPU
;;;;              (each copy reads the EFB back)
;;;;   check      with --raster-check N, every N-th sync after a draw compares the GPU's EFB
;;;;              with the reference rasterizer's, run beside it, and carries
;;;;              on from the reference's pixels (GV-CHECK)

(defpackage :gxvk
  (:use :cl :core :isa.vk :present)
  (:export #:present-gx-triangle #:present-gx-flush #:present-gx-sync #:present-gx-clear #:gx-vk-say-status
           #:present-gx-sync-depth #:present-gx-poked
           #:*gv-draws* #:*gv-skips* #:*gv-syncs* #:*gv-loads* #:*gv-check-every* #:*gv-checks* #:*gv-differ*))

(in-package :gxvk)

(defconstant +gv-floats+ 44)              ; a vertex
(defconstant +gv-batch+ 12288)            ; vertices a batch holds
(defconstant +gv-efb+ #xF0000000)         ; the EFB's colour image's key: no guest address
(defconstant +gv-zbuf+ #xF1000000)        ; its depth's
(defconstant +gv-color-code+ #x18100)     ; gx-efb-rgba8 (src/isa/gx/state.lisp)
(defconstant +gv-depth-code+ #x18200)     ; gx-efb-z24
(defconstant +gv-rgba8+ 37)               ; VK_FORMAT_R8G8B8A8_UNORM

(declaim (type u32 *gv-draws* *gv-skips* *gv-why* *gv-syncs* *gv-loads* *gv-pending* *gv-dirty* *gv-cpu-newer*
               *gv-count* *gv-vs* *gv-tex-decoded* *gv-check-every* *gv-sync-number* *gv-checks* *gv-zdirty*
               *gv-zcpu-newer* *gv-zsyncs* *gv-zloads*)
         (type u64 *gv-differ*)
         (type (simple-array u32 (9)) *gv-why-count*)
         (type (simple-array single-float (540672)) *gv-batch*)
         (type pair-cache *gv-cache*))

(defparameter *gv-draws* 0)
(defparameter *gv-skips* 0)
(defparameter *gv-why* 0)                 ; the last skip's reason: 1 modules, 2 data, 3 vertices, 4 pass,
                                          ; 5 pipeline, 6 the EFB's images, 7 textures, 8 descriptors
(defparameter *gv-why-count* (make-array 9 :element-type 'u32 :initial-element 0))
(defparameter *gv-syncs* 0)               ; EFB colour read back
(defparameter *gv-loads* 0)               ; EFB colour loaded from the CPU's side
(defparameter *gv-pending* 0)             ; 1: draws recorded since the last flush
(defparameter *gv-dirty* 0)               ; 1: the EFB drawn since it was last read back
(defparameter *gv-cpu-newer* 1)           ; 1: the CPU's side is newer (load it before the next draw)
(defparameter *gv-count* 0)               ; vertices in the batch
(defparameter *gv-batch* (make-array 540672 :element-type 'single-float :initial-element 0.0))
(defparameter *gv-vs* 0)                  ; the vertex shader's module: its slot + 1
;; the modules (by PRESENT-GX-KEY), samplers, views and decoded textures (src/present/paircache.lisp)
(defparameter *gv-cache* (make-pair-cache))
(defparameter *gv-tex-decoded* 0)
;; --raster-check: every N-th sync compared (0 never); the syncs so far; the compares and the pixels that differed
(defparameter *gv-check-every* 0)
(defparameter *gv-sync-number* 0)
(defparameter *gv-checks* 0)
(defparameter *gv-differ* 0)
(defparameter *gv-zdirty* 0)              ; 1: the EFB's depth drawn since it was last read back
(defparameter *gv-zcpu-newer* 1)          ; 1: the CPU's side of the depth is newer (load it before the next draw)
(defparameter *gv-zsyncs* 0)              ; EFB depth read back
(defparameter *gv-zloads* 0)              ; EFB depth loaded from the CPU's side

(defun gv-skip (p why)
  (declare (type present p) (type u32 why))
  (setq *gv-skips* (+ *gv-skips* 1) *gv-why* why)
  (when (< why 9) (setf (aref *gv-why-count* why) (+ (aref *gv-why-count* why) 1)))
  (present-skip p 0)
  nil)

(defun present-gpu-open (p)
  (declare (type present p) (ignorable p))
  (pair-cache-open *gv-cache*)
  (setq *gv-vs* 0 *gv-pending* 0 *gv-dirty* 0 *gv-cpu-newer* 1 *gv-zdirty* 0 *gv-zcpu-newer* 1 *gv-count* 0)
  nil)

(defun present-gpu-close (p)
  (declare (type present p))
  (pair-cache-close *gv-cache* p)
  (setq *gv-vs* 0)
  nil)

;;; ---- the batch ----------------------------------------------------------------------------------

(defun gv-put-vertex (g slot)
  "vertex SLOT of the reference's primitive into the batch (the header's layout)"
  (declare (type isa.gx:flipper g) (type (unsigned-byte 2) slot))
  (let* ((at (* +gv-floats+ *gv-count*)) (b *gv-batch*)
         (w (aref (isa.gx:fl-vw g) slot))
         (c0 (aref (isa.gx:fl-vc0 g) slot)) (c1 (aref (isa.gx:fl-vc1 g) slot)) (vt (isa.gx:fl-vt g)))
    (declare (type u32 at c0 c1) (type single-float w))
    (setf (aref b at) (* w (- (/ (* 2.0 (aref (isa.gx:fl-vx g) slot)) 640.0) 1.0))
          (aref b (+ at 1)) (* w (- (/ (* 2.0 (aref (isa.gx:fl-vy g) slot)) 528.0) 1.0))
          (aref b (+ at 2)) (* w (/ (aref (isa.gx:fl-vz g) slot) 16777215.0))
          (aref b (+ at 3)) w)
    (dotimes (i 4)
      (setf (aref b (+ at 4 i)) (/ (float (ldb (byte 8 (- 24 (* 8 i))) c0) 1.0) 255.0)
            (aref b (+ at 8 i)) (/ (float (ldb (byte 8 (- 24 (* 8 i))) c1) 1.0) 255.0)))
    (dotimes (n 8)
      (setf (aref b (+ at 12 (* 4 n))) (aref vt (+ (* 24 slot) (* 3 n)))
            (aref b (+ at 13 (* 4 n))) (aref vt (+ (* 24 slot) (* 3 n) 1))
            (aref b (+ at 14 (* 4 n))) (aref vt (+ (* 24 slot) (* 3 n) 2))
            (aref b (+ at 15 (* 4 n))) 0.0))
    (setq *gv-count* (+ *gv-count* 1)))
  nil)

;;; ---- modules, textures, samplers ------------------------------------------------------------------

(define-pair-module gv-module *gv-cache* present-gx-module g (present-gx-key g) "gxvk")

(defun gv-texture-bytes (fmt w h)
  "the bytes of a texture of GX format FMT, W x H, in whole tiles"
  (declare (type (unsigned-byte 4) fmt) (type u32 w h))
  (case fmt
    ((0 8 14) (* 32 (ash (+ w 7) -3) (ash (+ h 7) -3)))
    ((1 2 9) (* 32 (ash (+ w 7) -3) (ash (+ h 3) -2)))
    (6 (* 64 (ash (+ w 3) -2) (ash (+ h 3) -2)))
    (t (* 32 (ash (+ w 3) -2) (ash (+ h 3) -2)))))

(defun gv-hash (g address bytes tlut fmt)
  "an FNV-1a hash of a texture's BYTES at ADDRESS and, for an indexed FMT, its TLUT's entries"
  (declare (type isa.gx:flipper g) (type u32 address bytes tlut) (type (unsigned-byte 4) fmt))
  (let ((h #xCBF29CE484222325))
    (declare (type u64 h))
    (dotimes (i bytes)
      (setq h (wrap 64 (* (logxor h (isa.gx:gx-read8 g (+ address i))) #x100000001B3))))
    (when (or (= fmt 8) (= fmt 9) (= fmt 10))
      (dotimes (i (case fmt (8 32) (9 512) (t 2048)))
        (setq h (wrap 64 (* (logxor h (aref (isa.gx:fl-tmem g) (logand (+ (* 512 (ldb (byte 10 0) tlut)) i) #x7FFFF)))
                            #x100000001B3)))))
    h))

(defun gv-decode (p g image map)
  "texture map MAP decoded into IMAGE (the base level) -> 1, or 0 with no room"
  (declare (type present p) (type isa.gx:flipper g) (type u32 image) (type (unsigned-byte 3) map))
  (let* ((hi (if (>= map 4) #x20 0)) (m (logand map 3)) (bp (isa.gx:fl-bp g))
         (img0 (aref bp (+ #x88 hi m))) (base (ash (ldb (byte 24 0) (aref bp (+ #x94 hi m))) 5))
         (tlut (aref bp (+ #x98 hi m)))
         (w (+ (ldb (byte 10 0) img0) 1)) (h (+ (ldb (byte 10 10) img0) 1)) (fmt (ldb (byte 4 20) img0))
         (bytes (* 4 w h)))
    (declare (type u32 img0 base tlut w h bytes) (type (unsigned-byte 4) fmt))
    (present-end-pass p)
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from gv-decode 0))
      (dotimes (y h)
        (dotimes (x w)
          (let ((c (isa.gx:tex-texel g fmt base w x y tlut)))
            (declare (type u32 c))
            ;; #xRRGGBBAA as the image's bytes R G B A
            (host-vkp-put32 (+ at (* 4 (+ x (* y w))))
                            (logior (ldb (byte 8 24) c) (ash (ldb (byte 8 16) c) 8) (ash (ldb (byte 8 8) c) 16)
                                    (ash (ldb (byte 8 0) c) 24))))))
      (setf (pr-upload p) (+ at bytes))
      (host-vkp-texture-copy image 0 0 w h 1 at)
      (host-vkp-image-use image 1)
      (setq *gv-tex-decoded* (wrap 32 (+ *gv-tex-decoded* 1)))
      1)))

(defun gv-texture-image (p g map)
  "texture map MAP's image, decoded when new or changed -> the image, 0 when it cannot be made"
  (declare (type present p) (type isa.gx:flipper g) (type (unsigned-byte 3) map))
  (let* ((c *gv-cache*) (hi (if (>= map 4) #x20 0)) (m (logand map 3)) (bp (isa.gx:fl-bp g))
         (img0 (aref bp (+ #x88 hi m))) (address (ash (ldb (byte 24 0) (aref bp (+ #x94 hi m))) 5))
         (tlut (aref bp (+ #x98 hi m)))
         (w (+ (ldb (byte 10 0) img0) 1)) (h (+ (ldb (byte 10 10) img0) 1)) (fmt (ldb (byte 4 20) img0))
         (key (logior fmt (ash w 4) (ash h 14) (ash (ldb (byte 12 0) tlut) 24)))
         (bytes (gv-texture-bytes fmt w h)) (frame (+ (pr-frames p) 1)) (slot (pair-texture-find c address key)))
    (declare (type u32 img0 address tlut w h bytes slot) (type (unsigned-byte 4) fmt) (type u64 key))
    (if (/= slot #xFFFFFFFF)
        (progn
          (when (= (pair-texture-check c slot frame) 1)
            (let ((hash (gv-hash g address bytes tlut fmt)))
              (unless (= hash (aref (pc-tex-hash c) slot))
                (setf (aref (pc-tex-hash c) slot) hash)
                (when (= (gv-decode p g (aref (pc-tex-image c) slot) map) 0)
                  (setf (aref (pc-tex-hash c) slot) 0)))))
          (aref (pc-tex-image c) slot))
        (progn
          (setq slot (pair-texture-new c p frame))
          (when (= slot #xFFFFFFFF) (return-from gv-texture-image 0))
          (let ((image (host-vkp-texture w h 1 1 1 +gv-rgba8+ 0)))
            (setf (aref (pc-tex-address c) slot) address (aref (pc-tex-key c) slot) key (aref (pc-tex-image c) slot) image
                  (aref (pc-tex-checked c) slot) frame (aref (pc-tex-hash c) slot) (gv-hash g address bytes tlut fmt))
            (when (or (= image 0) (= (gv-decode p g image map) 0))
              (setf (aref (pc-tex-address c) slot) 0 (aref (pc-tex-key c) slot) 0)
              (return-from gv-texture-image 0))
            image)))))

(defun gv-dummy (p)
  "a 1 x 1 white image for a map no stage reads -> its view"
  (declare (type present p))
  (pair-dummy *gv-cache* p #xFFFFFFFF))

(defun gv-wrap-mode (w)
  "GX's wrap (0 clamp, 1 repeat, 2 mirror) as the abstract state's address mode"
  (declare (type (unsigned-byte 2) w))
  (case w (1 (gfx-code address-mode repeat)) (2 (gfx-code address-mode mirrored-repeat))
    (t (gfx-code address-mode clamp-to-edge))))

(defun gv-sampler (p g map)
  "texture map MAP's VkSampler (wraps and filters from SETMODE0, the base level), from the cache or made"
  (declare (type present p) (type isa.gx:flipper g) (type (unsigned-byte 3) map))
  (let ((mode0 (aref (isa.gx:fl-bp g) (+ #x80 (if (>= map 4) #x20 0) (logand map 3)))) (gfx (isa.gx:fl-gfx g)))
    (declare (type u32 mode0))
    (setf (gfx-ref gfx sampler 0 address-u) (gv-wrap-mode (ldb (byte 2 0) mode0))
          (gfx-ref gfx sampler 0 address-v) (gv-wrap-mode (ldb (byte 2 2) mode0))
          (gfx-ref gfx sampler 0 address-w) (gfx-code address-mode clamp-to-edge)
          (gfx-ref gfx sampler 0 mag-filter) (if (logbitp 4 mode0) (gfx-code filter linear) (gfx-code filter nearest))
          (gfx-ref gfx sampler 0 min-filter) (if (logbitp 4 mode0) (gfx-code filter linear) (gfx-code filter nearest))
          (gfx-ref gfx sampler 0 mipmap-mode) (gfx-code mipmap-mode none)
          (gfx-ref gfx sampler 0 max-lod) 0.0)
    (pair-sampler *gv-cache* p gfx 0)))

(defun gv-prepare-textures (p g)
  "the eight maps' views and samplers (before the rendering: decoding ends it) -> the mask of bindings"
  (declare (type present p) (type isa.gx:flipper g))
  (let ((used 0) (gfx (isa.gx:fl-gfx g)))
    (declare (type u32 used))
    (dotimes (s (min 16 (gfx-ref gfx tev-stage count)))
      (when (= (gfx-ref gfx tev-stage s texture-enable) 1)
        (setq used (logior used (ash 1 (logand (gfx-ref gfx tev-stage s texture) 7))))))
    (dotimes (u 8)
      (setf (aref (pc-layouts *gv-cache*) u) (vk-value VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL))
      (if (logbitp u used)
          (let ((image (gv-texture-image p g u)))
            (declare (type u32 image))
            (setf (aref (pc-views *gv-cache*) u) (if (= image 0) (gv-dummy p) (pair-view *gv-cache* p image 1 0))
                  (aref (pc-samplers *gv-cache*) u) (gv-sampler p g u)))
          (setf (aref (pc-views *gv-cache*) u) (gv-dummy p) (aref (pc-samplers *gv-cache*) u) (gv-sampler p g u))))
    (let ((mask 0))
      (declare (type u32 mask))
      (dotimes (u 8)
        (unless (or (= (aref (pc-views *gv-cache*) u) 0) (= (aref (pc-samplers *gv-cache*) u) 0)) (setq mask (logior mask (ash 1 u)))))
      mask)))

;;; ---- the draw's data and vertices -----------------------------------------------------------------

(defun gv-data (p g)
  "the data block (envgx.lisp's header) into the upload buffer, bound -> 1, or 0 when there is no room"
  (declare (type present p) (type isa.gx:flipper g))
  (present-upload-room p (+ 256 (* 16 1024 1024)))
  (let ((at (logand (+ (pr-upload p) 255) (lognot 255))))
    (declare (type u32 at))
    (when (> (+ at (* 16 1024 1024)) (pr-upload-size p)) (return-from gv-data 0))
    (dotimes (k 21) (host-vkp-put32 (+ at (* 4 k)) (isa.gx:gx-draw-word g k)))
    (setf (pr-upload p) (+ at 256))
    (host-vkp-bind-gcn at)
    1))

(defun gv-vertices (p)
  "the batch into the upload buffer -> its offset, or #xFFFFFFFF when there is no room"
  (declare (type present p))
  (let* ((n (* *gv-count* +gv-floats+)) (bytes (* 4 n)))
    (declare (type u32 n bytes))
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)) (b *gv-batch*))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from gv-vertices #xFFFFFFFF))
      (dotimes (i n) (host-vkp-put32 (+ at (* 4 i)) (f32-bits (aref b i))))
      (setf (pr-upload p) (+ at bytes))
      at)))

(defun gv-vertex-input (pg)
  "the batch's layout into PG: eleven vec4s, 176 bytes a vertex"
  (declare (type gfx pg))
  (dotimes (i 16)
    (setf (gfx-ref pg vertex-attribute i enable) 0 (gfx-ref pg vertex-binding i stride) 0
          (gfx-ref pg vertex-binding i input-rate) (gfx-code input-rate vertex) (gfx-ref pg vertex-binding i divisor) 1))
  (dotimes (loc 11)
    (setf (gfx-ref pg vertex-attribute loc enable) 1 (gfx-ref pg vertex-attribute loc binding) 0
          (gfx-ref pg vertex-attribute loc format) (vk-value VK_FORMAT_R32G32B32A32_SFLOAT)
          (gfx-ref pg vertex-attribute loc offset) (* 16 loc)))
  (setf (gfx-ref pg vertex-binding 0 stride) (* 4 +gv-floats+) (gfx-ref pg vertex-binding count) 1)
  nil)

;;; ---- the EFB's images -----------------------------------------------------------------------------

(defun gv-efb-images (p)
  "the EFB's colour and depth images -> the colour's in the low half, the depth's in the high, 0 when
   either cannot be made"
  (declare (type present p))
  (let ((c (present-target p +gv-efb+ isa.gx:+efb-width+ isa.gx:+efb-height+ +gv-color-code+))
        (d (present-target p +gv-zbuf+ isa.gx:+efb-width+ isa.gx:+efb-height+ +gv-depth-code+)))
    (declare (type u32 c d))
    (if (or (= c 0) (= d 0)) 0 (logior c (ash d 32)))))

(defun gv-load (p g image)
  "the CPU's side of the EFB's colour (FL-COLOR) into IMAGE"
  (declare (type present p) (type isa.gx:flipper g) (type u32 image))
  (let ((bytes (* 4 isa.gx:+efb-width+ isa.gx:+efb-height+)) (color (isa.gx:fl-color g)))
    (declare (type u32 bytes))
    (present-end-pass p)
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from gv-load 0))
      (dotimes (i (* isa.gx:+efb-width+ isa.gx:+efb-height+))
        (let ((c (aref color i)))
          (declare (type u32 c))
          (host-vkp-put32 (+ at (* 4 i)) (logior (ldb (byte 8 24) c) (ash (ldb (byte 8 16) c) 8)
                                                 (ash (ldb (byte 8 8) c) 16) (ash (ldb (byte 8 0) c) 24)))))
      (setf (pr-upload p) (+ at bytes))
      (host-vkp-texture-copy image 0 0 isa.gx:+efb-width+ isa.gx:+efb-height+ 1 at)
      (setq *gv-loads* (wrap 32 (+ *gv-loads* 1)) *gv-cpu-newer* 0)
      1)))

(defun gv-depth-format ()
  "the Vulkan format the EFB's depth image is"
  (present-surface-vk-format +gv-depth-code+))

(defun gv-load-depth (p g image)
  "the CPU's side of the EFB's depth (FL-DEPTH, 24 bits) into IMAGE"
  (declare (type present p) (type isa.gx:flipper g) (type u32 image))
  (let* ((vkf (gv-depth-format)) (tb (pair-depth-texel vkf)) (bytes (* tb isa.gx:+efb-width+ isa.gx:+efb-height+))
         (depth (isa.gx:fl-depth g)))
    (declare (type u32 vkf tb bytes))
    (present-end-pass p)
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from gv-load-depth 0))
      (dotimes (i (* isa.gx:+efb-width+ isa.gx:+efb-height+))
        (let ((v (pair-depth-from-bits vkf (aref depth i) 24)))
          (declare (type u32 v))
          (if (= tb 2) (host-vkp-put16 (+ at (* 2 i)) v) (host-vkp-put32 (+ at (* 4 i)) v))))
      (setf (pr-upload p) (+ at bytes))
      (host-vkp-texture-copy image 0 0 isa.gx:+efb-width+ isa.gx:+efb-height+ 1 at)
      (setq *gv-zloads* (wrap 32 (+ *gv-zloads* 1)) *gv-zcpu-newer* 0)
      1)))

(defun gv-clear-depth (p g x y w h)
  "the EFB's depth in the rectangle cleared to BP 51h's value, inside a rendering of the EFB"
  (declare (type present p) (type isa.gx:flipper g) (type u32 x y w h))
  (let ((pg *present-gfx*) (gfx (isa.gx:fl-gfx g)))
    (when (and (= (present-pass p gfx) 1) (/= (pr-pass-depth p) 0))
      (gfx-clear pg 2 0 0.0 0.0 0.0 0.0
                 (/ (float (ldb (byte 24 0) (aref (isa.gx:fl-bp g) #x51)) 1.0) 16777215.0) 0 x y w h)
      (let ((gfx pg)) (vk-emit-clear *present-arena* (pr-cb p) gfx))
      (vka-reset *present-arena*)))
  nil)

(defun gv-targets (gfx)
  "the EFB as the state's colour target 0 and depth target"
  (declare (type gfx gfx))
  (setf (gfx-ref gfx pass width) isa.gx:+efb-width+ (gfx-ref gfx pass height) isa.gx:+efb-height+
        (gfx-ref gfx color-target count) 1 (gfx-ref gfx attachment 0 address) +gv-efb+
        (gfx-ref gfx color-target 0 format) +gv-color-code+
        (gfx-ref gfx depth-attachment address) +gv-zbuf+ (gfx-ref gfx depth-target format) +gv-depth-code+)
  nil)

;;; ---- the draw -----------------------------------------------------------------------------------

(defun gv-draw (g)
  "the batch's triangles with the state G's registers say, through the presenter"
  (declare (type isa.gx:flipper g))
  (let ((p *present*))
    (when (or (= (pr-open p) 0) (< *gv-count* 3)) (setq *gv-count* 0) (return-from gv-draw nil))
    (present-frame p)
    (let* ((gfx (isa.gx:fl-gfx g)) (pg *present-gfx*) (a *present-arena*)
           (images (gv-efb-images p)) (cimg (ldb (byte 32 0) images))
           (textures 0) (vertices 0))
      (declare (type u64 images) (type u32 cimg textures vertices))
      (when (= images 0) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 6)))
      (isa.gx:gx-derive g gfx)
      (gv-targets gfx)
      ;; the CPU's side first when it is newer (a load ends the rendering)
      (when (= *gv-cpu-newer* 1) (gv-load p g cimg))
      (when (= *gv-zcpu-newer* 1) (gv-load-depth p g (ldb (byte 32 32) images)))
      (when (= *gv-vs* 0) (setq *gv-vs* (gv-module p gfx 0)))
      (let ((fs (gv-module p gfx 1)))
        (declare (type u32 fs))
        (when (or (= *gv-vs* 0) (= fs 0)) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 1)))
        (setq textures (gv-prepare-textures p g))
        (when (= (gv-data p g) 0) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 2)))
        (setq vertices (gv-vertices p))
        (when (= vertices #xFFFFFFFF) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 3)))
        (when (= (present-pass p gfx) 0) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 4)))
        (present-copy-gfx pg gfx)
        (gv-vertex-input pg)
        (setf (gfx-ref pg color-target 0 format) (present-surface-vk-format +gv-color-code+)
              (gfx-ref pg program (gfx-code shade-stage vertex) identity) (pair-module-at *gv-cache* (- *gv-vs* 1))
              (gfx-ref pg program (gfx-code shade-stage fragment) identity) (pair-module-at *gv-cache* (- fs 1))
              (gfx-ref pg viewport count) 1 (gfx-ref pg scissor count) 1 (gfx-ref pg multisample samples) 1
              (gfx-ref pg primitive restart) 0 (gfx-ref pg primitive topology) (gfx-code topology triangle-list)
              (gfx-ref pg depth-target format) (present-surface-vk-format +gv-depth-code+)
              (gfx-ref pg depth-target stencil-format) 0 (gfx-ref pg stencil test) 0
              (gfx-ref pg raster depth-negative-one) 0)
        (when (= (pr-pass-depth p) 0)
          (setf (gfx-ref pg depth-target format) 0 (gfx-ref pg depth test) 0 (gfx-ref pg depth write) 0))
        ;; a logic op of COPY is no logic op (the feature logicOp is not required)
        (when (= (gfx-ref pg logic-op op) (gfx-code logic-op copy)) (setf (gfx-ref pg logic-op enable) 0))
        (let ((pipeline (present-pipeline p pg)))
          (when (= pipeline 0) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 5)))
          (unless (= pipeline (pr-pipeline p))
            (vk-emit-bind-pipeline a (pr-cb p) pipeline)
            (setf (pr-pipeline p) pipeline)))
        (when (= (pair-bind-textures *gv-cache* p textures) 0) (setq *gv-count* 0) (return-from gv-draw (gv-skip p 8)))
        (let ((cb (pr-cb p)))
          (vk-emit-viewport a cb 0 0.0 0.0 (float isa.gx:+efb-width+ 1.0) (float isa.gx:+efb-height+ 1.0) 0.0 1.0)
          (vk-emit-scissor a cb 0 (gfx-ref gfx scissor 0 x) (gfx-ref gfx scissor 0 y)
                           (gfx-ref gfx scissor 0 width) (gfx-ref gfx scissor 0 height))
          (vk-emit-depth a cb (gfx-ref pg depth test) (gfx-ref pg depth write) (gfx-ref gfx depth compare))
          (vk-emit-raster a cb (gfx-ref gfx raster cull-mode) (gfx-ref gfx raster front-face))
          (vk-emit-blend-constants a cb 0.0 0.0 0.0 0.0)
          (vk-emit-vertex-buffer a cb 0 (present-upload-buffer-of p vertices) (present-upload-local p vertices))
          (vk-emit-draw a cb *gv-count* 1 0 0))
        (vka-reset a)
        (setq *gv-pending* 1 *gv-dirty* 1 *gv-draws* (+ *gv-draws* 1) *gv-count* 0)
        (when (= (gfx-ref pg depth write) 1) (setq *gv-zdirty* 1))
        (setf (pr-draws p) (+ (pr-draws p) 1)))))
  nil)

(defun present-gx-triangle (g ia ib ic)
  "a triangle of the reference's slots IA IB IC into the batch, drawn first when the batch is full"
  (declare (type isa.gx:flipper g) (type (unsigned-byte 2) ia ib ic))
  (when (> (+ *gv-count* 3) +gv-batch+) (gv-draw g))
  (gv-put-vertex g ia) (gv-put-vertex g ib) (gv-put-vertex g ic)
  nil)

(defun present-gx-flush (g)
  "the batch drawn, before a register changes"
  (declare (type isa.gx:flipper g))
  (unless (= *gv-count* 0) (gv-draw g))
  nil)

;;; ---- coherence and the check ----------------------------------------------------------------------

(defun gv-read-image (p image w h texel)
  "IMAGE (W x H, TEXEL bytes a texel) read into the host's buffer, the frame's commands done -> 1, or 0
   when it could not be"
  (declare (type present p) (type u32 image w h texel))
  (present-end-pass p)
  (present-frame p)
  (let ((r (host-vkp-read-image image w h 0 texel)))
    (declare (type (signed-byte 32) r))
    (unless (= r 0)
      (lib:say 0 "gxvk: an image of the EFB (" (udec w) "x" (udec h) ", " (udec texel) " bytes a texel) was not read back ("
               (dec r) "): the CPU's side keeps what it last read")
      (return-from gv-read-image 0)))
  (present-flush p)
  (host-vkp-wait)
  (setq *gv-pending* 0)
  1)

(defun gv-read-back (p image)
  "IMAGE (the EFB's colour) read into the host's buffer -> 1, or 0 when it could not be"
  (declare (type present p) (type u32 image))
  (gv-read-image p image isa.gx:+efb-width+ isa.gx:+efb-height+ 4))

(defun gv-gpu-pixel (i)
  "pixel I of the read-back EFB as #xRRGGBBAA"
  (declare (type u32 i))
  (let ((v (host-vkp-get (* 4 i) 4)))
    (declare (type u32 v))
    (logior (ash (ldb (byte 8 0) v) 24) (ash (ldb (byte 8 8) v) 16) (ash (ldb (byte 8 16) v) 8) (ldb (byte 8 24) v))))

(defun gv-check (g)
  "the GPU's EFB against the reference's (FL-COLOR, drawn beside it): the pixels that differ in red,
   green or blue counted and said; the GPU's EFB then carries on from the reference's"
  (declare (type isa.gx:flipper g))
  (let ((color (isa.gx:fl-color g)) (differ 0) (first #xFFFFFFFF))
    (declare (type u32 differ first))
    (dotimes (i (* isa.gx:+efb-width+ isa.gx:+efb-height+))
      (unless (= (logand (gv-gpu-pixel i) #xFFFFFF00) (logand (aref color i) #xFFFFFF00))
        (when (= differ 0) (setq first i))
        (setq differ (+ differ 1))))
    (setq *gv-checks* (wrap 32 (+ *gv-checks* 1)) *gv-differ* (wrap 64 (+ *gv-differ* differ)) *gv-cpu-newer* 1)
    (if (= differ 0)
        (lib:say 0 "raster check copy " (udec *gv-sync-number*) ": EFB equal")
        (lib:say 0 "raster check copy " (udec *gv-sync-number*) ": " (udec differ) " of "
                 (udec (* isa.gx:+efb-width+ isa.gx:+efb-height+)) " pixels differ, the first ("
                 (udec (mod first isa.gx:+efb-width+)) "," (udec (floor first isa.gx:+efb-width+)) ") gpu "
                 (hex (ash (gv-gpu-pixel first) -8) 6) ", reference " (hex (ash (aref color first) -8) 6))))
  nil)

(defun present-gx-sync (g)
  "before the EFB's colour is read on the CPU's side: the batch drawn, then the GPU's EFB read back into
   FL-COLOR, or, on a sync --raster-check names, compared with it"
  (declare (type isa.gx:flipper g))
  (let ((p *present*))
    (when (= (pr-open p) 0) (return-from present-gx-sync nil))
    (present-gx-flush g)
    ;; the syncs that follow a draw are counted: a read of an EFB nothing drew on since is not
    (when (= *gv-dirty* 1) (setq *gv-sync-number* (+ *gv-sync-number* 1)))
    ;; with the check on, the reference draws beside the GPU and its side stays its own: the GPU's
    ;; EFB is read only on the syncs it names, compared, then loaded from the reference's
    (if (/= *gv-check-every* 0)
        (when (= *gv-dirty* 1)
          (setq *gv-dirty* 0)
          (when (= (mod *gv-sync-number* *gv-check-every*) 0)
            (let ((images (gv-efb-images p)))
              (declare (type u64 images))
              (unless (or (= images 0) (= (gv-read-back p (ldb (byte 32 0) images)) 0))
                (setq *gv-syncs* (wrap 32 (+ *gv-syncs* 1)))
                (gv-check g)))))
        (when (= *gv-dirty* 1)
          (let ((images (gv-efb-images p)))
            (declare (type u64 images))
            (unless (or (= images 0) (= (gv-read-back p (ldb (byte 32 0) images)) 0))
              (setq *gv-syncs* (wrap 32 (+ *gv-syncs* 1)) *gv-dirty* 0)
              (let ((color (isa.gx:fl-color g)))
                (dotimes (i (* isa.gx:+efb-width+ isa.gx:+efb-height+))
                  (setf (aref color i) (gv-gpu-pixel i)))))))))
  nil)

(defun present-gx-sync-depth (g)
  "before the EFB's depth is read on the CPU's side: the batch drawn, then the GPU's depth, drawn since it
   was last read, read back into FL-DEPTH; with --raster-check the reference's stays its own"
  (declare (type isa.gx:flipper g))
  (let ((p *present*))
    (when (or (= (pr-open p) 0) (/= *gv-check-every* 0)) (return-from present-gx-sync-depth nil))
    (present-gx-flush g)
    (when (= *gv-zdirty* 1)
      (let ((images (gv-efb-images p)) (vkf (gv-depth-format)))
        (declare (type u64 images) (type u32 vkf))
        (unless (or (= images 0)
                    (= (gv-read-image p (ldb (byte 32 32) images) isa.gx:+efb-width+ isa.gx:+efb-height+
                                      (pair-depth-texel vkf))
                       0))
          (let ((depth (isa.gx:fl-depth g)) (tb (pair-depth-texel vkf)))
            (declare (type u32 tb))
            (dotimes (i (* isa.gx:+efb-width+ isa.gx:+efb-height+))
              (setf (aref depth i) (pair-depth-to-bits vkf (host-vkp-get (* tb i) tb) 24))))
          (setq *gv-zsyncs* (wrap 32 (+ *gv-zsyncs* 1)) *gv-zdirty* 0)))))
  nil)

(defun present-gx-poked (g depth)
  "the CPU wrote the CPU's side of the EFB's colour (DEPTH 0) or depth (1), brought up to date first:
   loaded before the next draw"
  (declare (type isa.gx:flipper g) (type (unsigned-byte 1) depth) (ignorable g))
  (if (= depth 1) (setq *gv-zcpu-newer* 1) (setq *gv-cpu-newer* 1))
  nil)

(defun present-gx-clear (g x0 y0 w h)
  "the CPU's side changed the EFB's colour in the rectangle (a copy's clear): loaded before the next
   draw; its depth, when the clear writes it, cleared on the GPU too"
  (declare (type isa.gx:flipper g) (type u32 x0 y0 w h))
  (let ((p *present*))
    (when (= (pr-open p) 0) (return-from present-gx-clear nil))
    (let ((images (gv-efb-images p)))
      (declare (type u64 images))
      (unless (= images 0)
        (gv-load p g (ldb (byte 32 0) images))
        (when (logbitp 4 (aref (isa.gx:fl-bp g) #x40))
          (gv-targets (isa.gx:fl-gfx g))
          (gv-clear-depth p g x0 y0 w h)))))
  nil)

(defun gx-vk-say-status ()
  "at the run's end: the draws, the skips by reason, the textures, the EFB's traffic, the checks"
  (lib:say 0 "gxvk: draws " (udec *gv-draws*) ", skipped " (udec *gv-skips*) " (modules "
           (udec (aref *gv-why-count* 1)) ", data " (udec (aref *gv-why-count* 2)) ", vertices "
           (udec (aref *gv-why-count* 3)) ", pass " (udec (aref *gv-why-count* 4)) ", pipeline "
           (udec (aref *gv-why-count* 5)) ", EFB images " (udec (aref *gv-why-count* 6)) ", descriptors "
           (udec (aref *gv-why-count* 8)) "), fragment modules " (udec (pc-mod-count *gv-cache*)) ", textures decoded "
           (udec *gv-tex-decoded*) ", EFB read back " (udec *gv-syncs*) ", loaded " (udec *gv-loads*)
           ", its depth read back " (udec *gv-zsyncs*) ", loaded " (udec *gv-zloads*))
  (unless (= *gv-check-every* 0)
    (lib:say 0 "raster check: " (udec *gv-checks*) " compares, " (udec *gv-differ*) " pixels differed"))
  nil)
