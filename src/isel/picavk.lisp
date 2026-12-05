;;;; picavk.lisp - the pair PICA -> Vulkan: the 3DS GPU's triangles through the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The command processor (src/isa/pica) shades the vertices on the CPU and
;;;; hands over batches of triangles in clip coordinates (PICA-TRIANGLES),
;;;; with the registers derived into the abstract graphics state
;;;; (PICA-DERIVE). What only the PICA needs on Vulkan is here. Package
;;;; PICAVK. The binding contract with the shaders is in
;;;; src/present/envshade.lisp's header.
;;;;
;;;;   vertices   the batch's words as they are (24 floats a vertex), one
;;;;              binding of stride 96: location 0 the position (words 0-3),
;;;;              1 the colour (8-11), 2 texture coordinates 0 and 1
;;;;              (12-15), 3 texture coordinate 2 (22-23), 4 the normal's
;;;;              quaternion (4-7), 5 the view vector (18-20), 6 texture
;;;;              coordinate 0's w (16)
;;;;   transform  the vertex shader negates y and z: the PICA's clip z runs
;;;;              from 0 to -w, and the colour buffer's memory starts with
;;;;              its top row [AZAHAR] (rasterizer: y = height - y)
;;;;              *(unverified)*; the Vulkan viewport is the PICA's (corner
;;;;              and twice the half sizes) with y counted from the top, its
;;;;              depth range DEPTH_NEAR to DEPTH_NEAR - DEPTH_RANGE; the
;;;;              front face is the PICA's (the picture is not mirrored)
;;;;   fragments  the texture-environment stages, the depth fog and the
;;;;              alpha test (envshade.lisp), one module per state
;;;;              (PRESENT-ENV-KEY), cached
;;;;   textures   units 0-2 decoded on the CPU (PICA-TEXEL: every format
;;;;              with ETC1 and the 4-bit ones) into RGBA8 images, image row
;;;;              r = memory row r; every level the unit's LOD register
;;;;              asks for down to 8 x 8, one after another in memory;
;;;;              cached by address, format, size and levels, checked by a
;;;;              hash of their bytes once a frame; a unit at a colour
;;;;              target's address samples the target's image
;;;;   targets    the colour buffer as an RGBA8 image whatever its format
;;;;              (the format is applied when the image is written back),
;;;;              the depth buffer in its own format (the host's nearest),
;;;;              one per address
;;;;   coherence  before the CPU reads or writes GPU memory
;;;;              (PRESENT-PICA-SYNC, from the machine's transfers, fills and
;;;;              vblank), a target drawn since its last write-back is
;;;;              written back to memory in its format and 8x8 tiles (a
;;;;              depth target: its depth bytes; a D24S8 pixel's stencil
;;;;              byte stays), and every target in the range is marked stale
;;;;              (a new target is stale too): before the next draw to it, a
;;;;              stale target is loaded from memory (a depth target: its
;;;;              depth, and its stencil cleared to the first pixel's)
;;;;
;;;; Not drawn yet (counted and said once): fragment lighting's shadows and
;;;; bump maps, shadow cube textures (drawn as 2D), the shadow rendering
;;;; mode, the stages' 8-bit arithmetic bit for bit, the stencil written back or
;;;; loaded pixel by pixel.
;;;;
;;;; The machine calls PRESENT-PICA-DRAW from ISA.PICA:PICA-TRIANGLES and
;;;; PRESENT-PICA-SYNC from its CTR-GPU-SYNC (src/sys/ctr/gpuvk.lisp).

(defpackage :picavk
  (:use :cl :core :isa.vk :present)
  (:export #:present-pica-draw #:present-pica-sync #:pica-vk-say-status
           #:*pv-draws* #:*pv-skips* #:*pv-writebacks* #:*pv-loads* #:*pv-depth-writebacks* #:*pv-depth-loads*))

(in-package :picavk)

(defmacro pv-images () 2048)            ; PRESENT-MAX-IMAGES
(defmacro pv-modules () 64)
(defmacro pv-textures () 32)
(defmacro pv-samplers () 32)
(defmacro pv-views () 64)

(declaim (type u32 *pv-draws* *pv-skips* *pv-why* *pv-writebacks* *pv-loads* *pv-pending* *pv-vs*
               *pv-depth-writebacks* *pv-depth-loads*
               *pv-mod-count* *pv-mod-next* *pv-tex-count* *pv-tex-next* *pv-tex-decoded* *pv-smp-count*
               *pv-smp-next* *pv-view-count* *pv-view-next* *pv-dummy*)
         (type (simple-array u32 (9)) *pv-why-count*)
         (type (simple-array u8 (2048)) *pv-dirty* *pv-stale* *pv-known*)
         (type (simple-array u32 (2048)) *pv-format*)
         (type (simple-array u64 (64)) *pv-mod-key* *pv-mod-handle* *pv-view-key* *pv-view-handle*)
         (type (simple-array u32 (64)) *pv-view-image*)
         (type (simple-array u64 (32)) *pv-tex-key* *pv-tex-hash* *pv-smp-key* *pv-smp-handle*)
         (type (simple-array u32 (32)) *pv-tex-address* *pv-tex-image* *pv-tex-checked*)
         (type (simple-array u64 (20)) *pv-views* *pv-samplers*)
         (type (simple-array u32 (20)) *pv-layouts*))

(defparameter *pv-draws* 0)
(defparameter *pv-skips* 0)
(defparameter *pv-why* 0)                ; the last skip's reason: 1 modules, 2 data, 3 vertices, 4 pass,
                                         ; 5 pipeline, 6 viewport, 7 textures, 8 descriptors
(defparameter *pv-why-count* (make-array 9 :element-type 'u32 :initial-element 0))
(defparameter *pv-writebacks* 0)         ; colour targets written back to memory
(defparameter *pv-loads* 0)              ; colour targets loaded from memory
(defparameter *pv-depth-writebacks* 0)   ; depth targets written back
(defparameter *pv-depth-loads* 0)        ; depth targets loaded from memory
(defparameter *pv-pending* 0)            ; 1: draws recorded since the last flush
(defparameter *pv-vs* 0)                 ; the vertex shader's module: its slot + 1
;; per presenter image: drawn since its write-back, stale (memory is newer), its PICA format
;; (colour buffer format n, or #x100 + depth format n)
(defparameter *pv-dirty* (make-array 2048 :element-type 'u8 :initial-element 0))
(defparameter *pv-stale* (make-array 2048 :element-type 'u8 :initial-element 0))
(defparameter *pv-known* (make-array 2048 :element-type 'u8 :initial-element 0))
(defparameter *pv-format* (make-array 2048 :element-type 'u32 :initial-element 0))
;; fragment modules, by PRESENT-ENV-KEY (the vertex shader's in a slot of its own)
(defparameter *pv-mod-key* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *pv-mod-handle* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *pv-mod-count* 0)
(defparameter *pv-mod-next* 0)
;; textures
(defparameter *pv-tex-key* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *pv-tex-hash* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *pv-tex-address* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *pv-tex-image* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *pv-tex-checked* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *pv-tex-count* 0)
(defparameter *pv-tex-next* 0)
(defparameter *pv-tex-decoded* 0)        ; textures decoded (new or changed)
(defparameter *pv-smp-key* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *pv-smp-handle* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *pv-smp-count* 0)
(defparameter *pv-smp-next* 0)
(defparameter *pv-view-key* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *pv-view-handle* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *pv-view-image* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *pv-view-count* 0)
(defparameter *pv-view-next* 0)
(defparameter *pv-dummy* 0)
(defparameter *pv-views* (make-array 20 :element-type 'u64 :initial-element 0))
(defparameter *pv-samplers* (make-array 20 :element-type 'u64 :initial-element 0))
(defparameter *pv-layouts* (make-array 20 :element-type 'u32 :initial-element 0))

(defconstant +pv-rgba8+ 37)              ; VK_FORMAT_R8G8B8A8_UNORM
(defconstant +pv-target-code+ #x17100)   ; pica-c-rgba8: every colour target's image

(defun pv-skip (p why)
  (declare (type present p) (type u32 why))
  (setq *pv-skips* (+ *pv-skips* 1) *pv-why* why)
  (when (< why 9) (setf (aref *pv-why-count* why) (+ (aref *pv-why-count* why) 1)))
  (present-skip p 0)
  nil)

(defun present-gpu-open (p)
  (declare (type present p) (ignorable p))
  (setq *pv-mod-count* 0 *pv-mod-next* 0 *pv-vs* 0 *pv-tex-count* 0 *pv-tex-next* 0 *pv-smp-count* 0
        *pv-smp-next* 0 *pv-view-count* 0 *pv-view-next* 0 *pv-dummy* 0 *pv-pending* 0)
  (dotimes (i (pv-images)) (setf (aref *pv-dirty* i) 0 (aref *pv-stale* i) 0 (aref *pv-known* i) 0))
  nil)

(defun present-gpu-close (p)
  (declare (type present p))
  (dotimes (i *pv-mod-count*)
    (unless (= (aref *pv-mod-handle* i) 0) (host-vk-destroy-shader-module (pr-device p) (aref *pv-mod-handle* i) 0))
    (setf (aref *pv-mod-handle* i) 0 (aref *pv-mod-key* i) 0))
  (dotimes (i *pv-view-count*)
    (unless (= (aref *pv-view-handle* i) 0) (vk-destroy-image-view (pr-device p) (aref *pv-view-handle* i)))
    (setf (aref *pv-view-handle* i) 0 (aref *pv-view-image* i) 0))
  (dotimes (i *pv-smp-count*)
    (unless (= (aref *pv-smp-handle* i) 0) (vk-destroy-sampler (pr-device p) (aref *pv-smp-handle* i)))
    (setf (aref *pv-smp-handle* i) 0 (aref *pv-smp-key* i) 0))
  (dotimes (i *pv-tex-count*)
    (unless (= (aref *pv-tex-image* i) 0) (host-vkp-image-free (aref *pv-tex-image* i)))
    (setf (aref *pv-tex-image* i) 0 (aref *pv-tex-address* i) 0 (aref *pv-tex-key* i) 0))
  (setq *pv-mod-count* 0 *pv-mod-next* 0 *pv-view-count* 0 *pv-tex-count* 0 *pv-vs* 0 *pv-smp-count* 0 *pv-dummy* 0)
  nil)

;;; ---- guest memory, bytes ------------------------------------------------------------------------

(defun pv-read-bytes (pa n)
  "N (1-4) bytes at physical PA as a little-endian value"
  (declare (type u32 pa n))
  (if (and (= n 4) (= (logand pa 3) 0))
      (isa.pica:pica-read32 pa)
      (let ((v 0))
        (declare (type u32 v))
        (dotimes (i n)
          (let* ((a (wrap 32 (+ pa i))) (w (isa.pica:pica-read32 (logand a (lognot 3)))))
            (declare (type u32 a w))
            (setq v (logior v (ash (logand (ash w (- (* 8 (logand a 3)))) #xFF) (* 8 i))))))
        v)))

(defun pv-write-bytes (pa n v)
  "the N (1-4) low bytes of V at physical PA, little-endian"
  (declare (type u32 pa n v))
  (if (and (= n 4) (= (logand pa 3) 0))
      (isa.pica:pica-write32 pa v)
      (dotimes (i n)
        (let* ((a (wrap 32 (+ pa i))) (word (logand a (lognot 3))) (shift (* 8 (logand a 3)))
               (w (isa.pica:pica-read32 word)) (b (logand (ash v (- (* 8 i))) #xFF)))
          (declare (type u32 a word shift w b))
          (isa.pica:pica-write32 word (logior (logand w (lognot (ash #xFF shift))) (ash b shift))))))
  nil)

;;; ---- targets and coherence ----------------------------------------------------------------------

(defun pv-target-bytes (i)
  "the bytes of memory target slot I covers"
  (declare (type u32 i))
  (let* ((p *present*) (image (aref (pr-target-image p) i))
         (f (if (< image (pv-images)) (aref *pv-format* image) 0))
         (bpp (if (>= f #x100) (isa.pica:pica-depth-bytes (- f #x100)) (isa.pica:pica-pixel-bytes f))))
    (declare (type u32 image f bpp))
    (* (aref (pr-target-width p) i) (aref (pr-target-height p) i) (max bpp 1))))

(defun pv-depth-texel (vkf)
  "the bytes of a texel of the depth aspect of Vulkan format VKF in a copy to or from a buffer"
  (declare (type u32 vkf))
  (if (or (= vkf (vk-value VK_FORMAT_D16_UNORM)) (= vkf (vk-value VK_FORMAT_D16_UNORM_S8_UINT))) 2 4))

(defun pv-depth-float-p (vkf)
  (declare (type u32 vkf))
  (or (= vkf (vk-value VK_FORMAT_D32_SFLOAT)) (= vkf (vk-value VK_FORMAT_D32_SFLOAT_S8_UINT))))

(defun pv-depth-bits (n)
  "the depth bits of PICA depth format N"
  (declare (type u32 n))
  (if (= n 0) 16 24))

(defun pv-depth-to-pica (vkf texel n)
  "a depth TEXEL of Vulkan format VKF (as a buffer copy holds it) as PICA depth format N's value"
  (declare (type u32 vkf texel n))
  (let* ((bits (pv-depth-bits n)) (top (- (ash 1 bits) 1)))
    (declare (type u32 bits top))
    (cond ((pv-depth-float-p vkf)
           (let ((d (min 1.0 (max 0.0 (bits-f32 texel)))))
             (declare (type single-float d))
             (min top (truncate (+ (* d (float top 1.0)) 0.5)))))
          ((= (pv-depth-texel vkf) 2)
           (if (= bits 16) (ldb (byte 16 0) texel) (logior (ash (ldb (byte 16 0) texel) 8) (ldb (byte 8 8) texel))))
          (t (let ((v (ldb (byte 24 0) texel)))
               (if (= bits 24) v (ash v -8)))))))

(defun pv-depth-from-pica (vkf v n)
  "PICA depth format N's value V as a texel of Vulkan format VKF's depth aspect"
  (declare (type u32 vkf v n))
  (let* ((bits (pv-depth-bits n)) (top (- (ash 1 bits) 1)) (v (min v top)))
    (declare (type u32 bits top v))
    (cond ((pv-depth-float-p vkf) (f32-bits (/ (float v 1.0) (float top 1.0))))
          ((= (pv-depth-texel vkf) 2) (if (= bits 16) v (ash v -8)))
          (t (if (= bits 24) v (logior (ash v 8) (ash v -8)))))))

(defun pv-write-back-depth (p i)
  "depth target slot I into memory, in its format and 8x8 tiles: the depth bytes (a D24S8 pixel's stencil
   byte stays as memory has it)"
  (declare (type present p) (type u32 i))
  (let* ((image (aref (pr-target-image p) i)) (w (aref (pr-target-width p) i)) (h (aref (pr-target-height p) i))
         (address (wrap 32 (aref (pr-target-address p) i))) (n (- (aref *pv-format* image) #x100))
         (vkf (present-surface-vk-format (+ #x17200 n))) (tb (pv-depth-texel vkf))
         (bpp (isa.pica:pica-depth-bytes n)))
    (declare (type u32 image w h address n vkf tb bpp))
    (when (or (= bpp 0) (> (* tb w h) (* 16 1024 1024))) (return-from pv-write-back-depth nil))
    (present-end-pass p)
    (present-frame p)
    (unless (= (host-vkp-read-image image w h 0 tb) 0) (return-from pv-write-back-depth nil))
    (present-flush p)
    (host-vkp-wait)
    (setq *pv-pending* 0 *pv-depth-writebacks* (wrap 32 (+ *pv-depth-writebacks* 1)))
    (dotimes (y h)
      (dotimes (x w)
        (pv-write-bytes (wrap 32 (+ address (isa.pica:pica-tile8-offset x y w bpp))) (min bpp 3)
                        (pv-depth-to-pica vkf (host-vkp-get (* tb (+ x (* y w))) tb) n)))))
  nil)

(defun pv-load-depth (p image address w h n)
  "a stale depth target IMAGE's depth loaded from memory at ADDRESS (PICA depth format N, W x H) -> 1, 0 when
   there is no room"
  (declare (type present p) (type u32 image address w h n))
  (let* ((vkf (present-surface-vk-format (+ #x17200 n))) (tb (pv-depth-texel vkf))
         (bpp (isa.pica:pica-depth-bytes n)) (bytes (* tb w h)))
    (declare (type u32 vkf tb bpp bytes))
    (when (= bpp 0) (return-from pv-load-depth 0))
    (present-end-pass p)
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from pv-load-depth 0))
      (dotimes (y h)
        (dotimes (x w)
          (let ((v (pv-depth-from-pica
                    vkf (ldb (byte (pv-depth-bits n) 0)
                             (pv-read-bytes (wrap 32 (+ address (isa.pica:pica-tile8-offset x y w bpp))) bpp))
                    n))
                (o (+ at (* tb (+ x (* y w))))))
            (declare (type u32 v o))
            (if (= tb 2) (host-vkp-put16 o v) (host-vkp-put32 o v)))))
      (setf (pr-upload p) (+ at bytes))
      (host-vkp-texture-copy image 0 0 w h 1 at)
      (setq *pv-depth-loads* (wrap 32 (+ *pv-depth-loads* 1)))
      1)))

(defun pv-write-back (p i)
  "colour target slot I into memory, in its format and 8x8 tiles"
  (declare (type present p) (type u32 i))
  (let* ((image (aref (pr-target-image p) i)) (w (aref (pr-target-width p) i)) (h (aref (pr-target-height p) i))
         (address (wrap 32 (aref (pr-target-address p) i))) (n (aref *pv-format* image))
         (bpp (isa.pica:pica-pixel-bytes n)))
    (declare (type u32 image w h address n bpp))
    (when (or (= bpp 0) (> (* 4 w h) (* 16 1024 1024))) (return-from pv-write-back nil))
    (present-end-pass p)
    (present-frame p)
    (unless (= (host-vkp-read-image image w h 0 4) 0) (return-from pv-write-back nil))
    (present-flush p)
    (host-vkp-wait)
    (setq *pv-pending* 0 *pv-writebacks* (wrap 32 (+ *pv-writebacks* 1)))
    (dotimes (y h)
      (dotimes (x w)
        (pv-write-bytes (wrap 32 (+ address (isa.pica:pica-tile8-offset x y w bpp))) bpp
                        (isa.pica:pica-pixel-encode n (host-vkp-get (* 4 (+ x (* y w))) 4))))))
  nil)

(defun present-pica-sync (pa bytes)
  "before the CPU reads or writes BYTES at physical PA (0 and 0: all of memory): the colour targets there drawn
   since their last write-back written back, every target there marked stale, the frame's draws submitted"
  (declare (type u32 pa bytes))
  (let ((p *present*))
    (when (= (pr-open p) 0) (return-from present-pica-sync nil))
    (dotimes (i (pr-target-count p))
      (let* ((image (aref (pr-target-image p) i)) (start (wrap 32 (aref (pr-target-address p) i)))
             (end (+ start (pv-target-bytes i))))
        (declare (type u32 image start) (type u64 end))
        (when (and (< image (pv-images)) (/= image 0)
                   (or (= bytes 0) (and (< pa end) (< start (+ pa bytes)))))
          (when (= (aref *pv-dirty* image) 1)
            (if (< (aref *pv-format* image) #x100) (pv-write-back p i) (pv-write-back-depth p i))
            (setf (aref *pv-dirty* image) 0))
          (unless (= bytes 0) (setf (aref *pv-stale* image) 1)))))
    (when (= *pv-pending* 1)
      (present-flush p)
      (setq *pv-pending* 0)))
  nil)

(defun pv-load-target (p image address w h n)
  "a stale colour target IMAGE loaded from memory at ADDRESS (format N, W x H)"
  (declare (type present p) (type u32 image address w h n))
  (let ((bpp (isa.pica:pica-pixel-bytes n)) (bytes (* 4 w h)))
    (declare (type u32 bpp bytes))
    (present-end-pass p)
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)))
      (declare (type u32 at))
      (when (or (= bpp 0) (> (+ at bytes) (pr-upload-size p))) (return-from pv-load-target 0))
      (dotimes (y h)
        (dotimes (x w)
          (host-vkp-put32 (+ at (* 4 (+ x (* y w))))
                          (isa.pica:pica-pixel-decode
                           n (pv-read-bytes (wrap 32 (+ address (isa.pica:pica-tile8-offset x y w bpp))) bpp)))))
      (setf (pr-upload p) (+ at bytes))
      (host-vkp-texture-copy image 0 0 w h 1 at)
      (setq *pv-loads* (wrap 32 (+ *pv-loads* 1)))
      1)))

(defun pv-depth-fill (address n)
  "the first pixel of the depth buffer at ADDRESS (depth format N) -> depth (bits of an f32) and stencil << 32"
  (declare (type u32 address n))
  (let* ((bytes (isa.pica:pica-depth-bytes n)) (v (if (= bytes 0) 0 (pv-read-bytes address bytes)))
         (d (case n
              (0 (/ (float (ldb (byte 16 0) v) 1.0) 65535.0))
              (otherwise (/ (float (ldb (byte 24 0) v) 1.0) 16777215.0)))))
    (declare (type u32 bytes v) (type single-float d))
    (logior (f32-bits d) (ash (if (= n 3) (ldb (byte 8 24) v) 0) 32))))

;;; ---- modules ------------------------------------------------------------------------------------

(defun pv-module-at (i)
  (declare (type u32 i))
  (aref *pv-mod-handle* i))

(defun pv-module (p g kind)
  "the vertex shader (KIND 0) or the fragment shader of state G (KIND 1) -> its slot + 1, 0 on failure"
  (declare (type present p) (type gfx g) (type u8 kind))
  (let ((key (if (= kind 0) 1 (logior (present-env-key g) 2))))
    (declare (type u64 key))
    (dotimes (i *pv-mod-count*)
      (when (= (aref *pv-mod-key* i) key) (return-from pv-module (+ i 1))))
    (let ((h (present-env-module *present-arena* (pr-device p) g kind)))
      (declare (type u64 h))
      (vka-reset *present-arena*)
      (when (= h 0)
        (if (= kind 0)
            (lib:say 0 "picavk: the vertex shader could not be made")
            (lib:say 0 "picavk: a fragment shader could not be made"))
        (return-from pv-module 0))
      ;; a full cache replaces from slot 1: the vertex shader, made first, keeps slot 0
      (let ((slot (if (< *pv-mod-count* (pv-modules))
                      (prog1 *pv-mod-count* (setq *pv-mod-count* (+ *pv-mod-count* 1)))
                      (prog1 (+ 1 *pv-mod-next*) (setq *pv-mod-next* (mod (+ *pv-mod-next* 1) (- (pv-modules) 1)))))))
        (declare (type u32 slot))
        (let ((old (pv-module-at slot)))
          (declare (type u64 old))
          (unless (= old 0)
            (host-vk-destroy-shader-module (pr-device p) old 0)))
        (setf (aref *pv-mod-key* slot) key (aref *pv-mod-handle* slot) h)
        (+ slot 1)))))

;;; ---- textures -----------------------------------------------------------------------------------

(defun pv-texture-hash (address bytes)
  (declare (type u32 address bytes))
  (let ((h #xCBF29CE484222325))
    (declare (type u64 h))
    (dotimes (i (floor bytes 4))
      (setq h (present-mix h (isa.pica:pica-read32 (wrap 32 (+ address (* 4 i)))))))
    h))

(defun pv-face (g address f)
  "the address of layer F of a texture at ADDRESS: ADDRESS for 0, else G's cube face F's"
  (declare (type gfx g) (type u32 address f))
  (if (= f 0) address (wrap 32 (gfx-ref g cube-face f address))))

(defun pv-texture-hashes (g address bytes layers)
  "the hash of LAYERS faces (PV-FACE) of BYTES each"
  (declare (type gfx g) (type u32 address bytes layers))
  (let ((h 0))
    (declare (type u64 h))
    (dotimes (f layers h) (setq h (present-mix h (pv-texture-hash (pv-face g address f) bytes))))))

(defun pv-texture-bytes (n w h)
  (declare (type u32 n w h))
  (* (isa.pica:pica-tile-bytes n) (floor w 8) (floor h 8)))

(defun pv-levels (w h levels)
  "the levels of a W x H texture that LEVELS asks for and that are 8 x 8 or larger (a level is at least a
   tile)"
  (declare (type u32 w h levels))
  (let ((n 1))
    (declare (type u32 n))
    (loop (when (or (>= n levels) (< (ash w (- n)) 8) (< (ash h (- n)) 8)) (return))
          (setq n (+ n 1)))
    n))

(defun pv-level-offset (n w h k)
  "the byte offset of level K of a W x H texture of format N: the levels one after another, each half the
   last's width and height [3DBREW] \"GPU/Internal Registers\" (TEXUNITn_ADDR1 is level 0's) *(unverified)*"
  (declare (type u32 n w h k))
  (let ((at 0))
    (declare (type u32 at))
    (dotimes (i k at) (setq at (+ at (pv-texture-bytes n (ash w (- i)) (ash h (- i))))))))

(defun pv-decode (p image address n w h level layer flip)
  "LEVEL of the texture at ADDRESS (format N, level 0 W x H) decoded into IMAGE's LAYER (FLIP 1: its rows
   bottom up) -> 1, or 0 when there is no room"
  (declare (type present p) (type u32 image address n w h level layer flip))
  (let ((address (wrap 32 (+ address (pv-level-offset n w h level)))) (w (ash w (- level))) (h (ash h (- level))))
    (declare (type u32 address w h))
    (pv-decode-at p image address n w h level layer flip)))

(defun pv-decode-at (p image address n w h level layer flip)
  (declare (type present p) (type u32 image address n w h level layer flip))
  (let ((bytes (* 4 w h)))
    (declare (type u32 bytes))
    (present-end-pass p)
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from pv-decode-at 0))
      (dotimes (y h)
        (dotimes (x w)
          (host-vkp-put32 (+ at (* 4 (+ x (* (if (= flip 1) (- h 1 y) y) w)))) (isa.pica:pica-texel address w n x y))))
      (setf (pr-upload p) (+ at bytes))
      (host-vkp-texture-copy image level layer w h 1 at)
      (setq *pv-tex-decoded* (wrap 32 (+ *pv-tex-decoded* 1)))
      1)))

(defun pv-decode-levels (p g image address n w h levels layers)
  "LEVELS levels of the texture at ADDRESS (with LAYERS 6, a cube: G's other faces) into IMAGE, then sampled -> 1,
   or 0 when one had no room. A 2D texture's row k is memory's row k, sampled at (s, 1 - t): [SCARLETNX]
   (raster.c texture_color) reads row h - 1 - t h. A cube face's rows are reversed: Vulkan's face coordinates
   are ScarletNX's (raster.c cube), and Vulkan reads row t h of the face"
  (declare (type present p) (type gfx g) (type u32 image address n w h levels layers))
  (let ((ok 1))
    (declare (type u32 ok))
    (dotimes (f layers)
      (dotimes (k levels)
        (when (= (pv-decode p image (pv-face g address f) n w h k f (if (= layers 6) 1 0)) 0) (setq ok 0))))
    (host-vkp-image-use image 1)
    ok))

(defun pv-forget-views (p image)
  (declare (type present p) (type u32 image))
  (dotimes (i *pv-view-count*)
    (when (= (aref *pv-view-image* i) image)
      (vk-destroy-image-view (pr-device p) (aref *pv-view-handle* i))
      (setf (aref *pv-view-image* i) 0 (aref *pv-view-key* i) 0 (aref *pv-view-handle* i) 0)))
  nil)

(defun pv-view (p image levels cube)
  "an RGBA view of IMAGE's LEVELS levels (CUBE 1: its six layers as a cube), from the cache or made -> its handle,
   0 on failure"
  (declare (type present p) (type u32 image levels cube))
  (dotimes (i *pv-view-count*)
    (when (= (aref *pv-view-image* i) image) (return-from pv-view (aref *pv-view-handle* i))))
  (let ((v (vk-emit-image-view *present-arena* (pr-device p) (host-vkp-image-handle image) +pv-rgba8+
                               (if (= cube 1) (vk-value VK_IMAGE_VIEW_TYPE_CUBE) (vk-value VK_IMAGE_VIEW_TYPE_2D))
                               #x06050403 (vk-value VK_IMAGE_ASPECT_COLOR_BIT) levels (if (= cube 1) 6 1))))
    (vka-reset *present-arena*)
    (unless (= v 0)
      (let ((slot (if (< *pv-view-count* (pv-views))
                      (prog1 *pv-view-count* (setq *pv-view-count* (+ *pv-view-count* 1)))
                      (prog1 *pv-view-next* (setq *pv-view-next* (mod (+ *pv-view-next* 1) (pv-views)))))))
        (unless (= (aref *pv-view-handle* slot) 0)
          (vk-destroy-image-view (pr-device p) (aref *pv-view-handle* slot)))
        (setf (aref *pv-view-image* slot) image (aref *pv-view-key* slot) image (aref *pv-view-handle* slot) v)))
    v))

(defun pv-dummy (p)
  "a 1 x 1 image of (0, 0, 0, 0) for a unit that is off or cannot be made -> its view"
  (declare (type present p))
  (when (= *pv-dummy* 0)
    (let ((image (host-vkp-texture 1 1 1 1 1 +pv-rgba8+ 0)))
      (when (= image 0) (return-from pv-dummy 0))
      (present-end-pass p)
      (let ((at (present-align p)))
        (host-vkp-put32 at 0)
        (setf (pr-upload p) (+ at 4))
        (host-vkp-texture-copy image 0 0 1 1 1 at))
      (host-vkp-image-use image 1)
      (setq *pv-dummy* image)))
  (pv-view p *pv-dummy* 1 0))

(defun pv-texture-image (p g u)
  "unit U's image, decoded when new or changed -> the image, 0 when it cannot be made"
  (declare (type present p) (type gfx g) (type u8 u))
  (let* ((address (gfx-ref g texture u address)) (n (- (gfx-ref g texture u format) #x17000))
         (w (gfx-ref g texture u width)) (h (gfx-ref g texture u height))
         (levels (pv-levels w h (gfx-ref g texture u levels)))
         (key (logior n (ash w 8) (ash h 20) (ash levels 32))) (frame (+ (pr-frames p) 1)) (slot #xFFFFFFFF)
         (bytes (pv-level-offset n w h levels))
         (cube (if (and (= u 0) (= (gfx-ref g texture u kind) (gfx-code texture-kind cube))) 1 0))
         (layers (if (= cube 1) 6 1)))
    (declare (type u32 address n w h levels slot bytes cube layers) (type u64 key))
    (setq key (logior key (ash cube 40)))
    (when (or (> n 13) (= w 0) (= h 0) (> w 1024) (> h 1024) (= bytes 0)) (return-from pv-texture-image 0))
    (dotimes (i *pv-tex-count*)
      (when (and (= slot #xFFFFFFFF) (= (aref *pv-tex-address* i) address) (= (aref *pv-tex-key* i) key))
        (setq slot i)))
    (if (/= slot #xFFFFFFFF)
        (progn
          (unless (= (aref *pv-tex-checked* slot) frame)
            (setf (aref *pv-tex-checked* slot) frame)
            (let ((hash (pv-texture-hashes g address bytes layers)))
              (unless (= hash (aref *pv-tex-hash* slot))
                (setf (aref *pv-tex-hash* slot) hash)
                (when (= (pv-decode-levels p g (aref *pv-tex-image* slot) address n w h levels layers) 0)
                  (setf (aref *pv-tex-hash* slot) 0)))))
          (aref *pv-tex-image* slot))
        (progn
          (if (< *pv-tex-count* (pv-textures))
              (setq slot *pv-tex-count* *pv-tex-count* (+ *pv-tex-count* 1))
              (dotimes (k (pv-textures))
                (let ((i (mod (+ *pv-tex-next* k) (pv-textures))))
                  (when (and (= slot #xFFFFFFFF) (/= (aref *pv-tex-checked* i) frame)) (setq slot i)))))
          (when (= slot #xFFFFFFFF) (return-from pv-texture-image 0))
          (setq *pv-tex-next* (mod (+ slot 1) (pv-textures)))
          (unless (= (aref *pv-tex-image* slot) 0)
            (pv-forget-views p (aref *pv-tex-image* slot))
            (host-vkp-image-free (aref *pv-tex-image* slot)))
          (let ((image (host-vkp-texture w h 1 layers levels +pv-rgba8+ cube)))
            (setf (aref *pv-tex-address* slot) address (aref *pv-tex-key* slot) key (aref *pv-tex-image* slot) image
                  (aref *pv-tex-checked* slot) frame (aref *pv-tex-hash* slot) (pv-texture-hashes g address bytes layers))
            (when (or (= image 0) (= (pv-decode-levels p g image address n w h levels layers) 0))
              (setf (aref *pv-tex-address* slot) 0 (aref *pv-tex-key* slot) 0)
              (return-from pv-texture-image 0))
            image)))))

(defun pv-sampler (p g u)
  "the VkSampler of sampler U, from the cache or made"
  (declare (type present p) (type gfx g) (type u8 u))
  (let* ((k0 (present-mix (present-mix #xCBF29CE484222325
                                       (logior (gfx-ref g sampler u address-u) (ash (gfx-ref g sampler u address-v) 8)
                                               (ash (gfx-ref g sampler u min-filter) 16)
                                               (ash (gfx-ref g sampler u mag-filter) 24)
                                               (ash (gfx-ref g sampler u mipmap-mode) 32)))
                          (logior (f32-bits (gfx-ref g sampler u border-r)) (ash (f32-bits (gfx-ref g sampler u border-a)) 32))))
         (k1 (present-mix k0 (logior (f32-bits (gfx-ref g sampler u border-g))
                                     (ash (f32-bits (gfx-ref g sampler u border-b)) 32))))
         (k2 (present-mix k1 (logior (f32-bits (gfx-ref g sampler u min-lod))
                                     (ash (f32-bits (gfx-ref g sampler u max-lod)) 32))))
         (key (present-mix k2 (f32-bits (gfx-ref g sampler u lod-bias)))))
    (declare (type u64 k0 k1 k2))
    (declare (type u64 key))
    (dotimes (i *pv-smp-count*)
      (when (= (aref *pv-smp-key* i) key) (return-from pv-sampler (aref *pv-smp-handle* i))))
    (let ((s (vk-emit-sampler *present-arena* (pr-device p) g u)))
      (vka-reset *present-arena*)
      (unless (= s 0)
        (let ((slot (if (< *pv-smp-count* (pv-samplers))
                        (prog1 *pv-smp-count* (setq *pv-smp-count* (+ *pv-smp-count* 1)))
                        (prog1 *pv-smp-next* (setq *pv-smp-next* (mod (+ *pv-smp-next* 1) (pv-samplers)))))))
          (setf (aref *pv-smp-key* slot) key (aref *pv-smp-handle* slot) s)))
      s)))

(defun pv-target-at (p address)
  "the colour target at ADDRESS -> its image, 0 for none"
  (declare (type present p) (type u32 address))
  (dotimes (i (pr-target-count p) 0)
    (when (and (= (wrap 32 (aref (pr-target-address p) i)) address)
               (= (aref (pr-target-format p) i) +pv-target-code+))
      (return (aref (pr-target-image p) i)))))

(defun pv-prepare-textures (p g)
  "units 0-2's views and samplers (before the rendering: decoding ends it) -> the mask of units to bind"
  (declare (type present p) (type gfx g))
  (dotimes (u 3)
    (setf (aref *pv-layouts* u) (vk-value VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL))
    (if (= (gfx-ref g texture u enable) 0)
        (setf (aref *pv-views* u) (pv-dummy p))
        (let ((target (pv-target-at p (gfx-ref g texture u address))))
          (declare (type u32 target))
          (if (/= target 0)
              ;; render to texture: the target's image
              (progn
                (when (= (aref (pr-sampled p) target) 0)
                  (present-end-pass p)
                  (host-vkp-image-use target 1)
                  (setf (aref (pr-sampled p) target) 1))
                (setf (aref *pv-views* u) (pv-view p target 1 0)))
              (let ((image (pv-texture-image p g u)))
                (setf (aref *pv-views* u)
                      (if (= image 0)
                          (pv-dummy p)
                          (pv-view p image (pv-levels (gfx-ref g texture u width) (gfx-ref g texture u height)
                                                      (gfx-ref g texture u levels))
                                   (if (and (= u 0) (= (gfx-ref g texture u kind) (gfx-code texture-kind cube))) 1 0))))))))
    (setf (aref *pv-samplers* u) (pv-sampler p g u)))
  (let ((m 0))
    (declare (type u32 m))
    (dotimes (u 3)
      (unless (or (= (aref *pv-views* u) 0) (= (aref *pv-samplers* u) 0)) (setq m (logior m (ash 1 u)))))
    m))

(defun pv-bind-textures (p mask)
  "set 0's descriptors for the draw (after the pipeline) -> 1, or 0 when none could be made"
  (declare (type present p) (type u32 mask))
  (let ((ok 1))
    (declare (type u32 ok))
    (unless (= mask 0)
      (let ((writes (vk-texture-writes *present-arena* mask *pv-views* *pv-samplers* *pv-layouts* 0)))
        (declare (type u64 writes))
        (setq ok (if (= writes 0)
                     0
                     (vk-emit-descriptors *present-arena* (pr-cb p) (pr-layout p) (pr-device p) (host-vkp-texture-pool)
                                          (host-vkp-texture-set-layout) (logcount mask) writes))))
      (vka-reset *present-arena*))
    ok))

;;; ---- the draw's data ----------------------------------------------------------------------------

(defun pv-data (p g lut ptlut)
  "the data block (envshade.lisp's header) into the upload buffer, bound -> 1, or 0 when there is no room; with
   lighting on, the lights and the lighting tables (LUT, the GPU's copy); with the procedural texture on, its
   numbers and tables (PTLUT)"
  (declare (type present p) (type gfx g) (type (simple-array u32 (6144)) lut) (type (simple-array u32 (896)) ptlut))
  ;; the binding's range (present.c's GCN_DATA_BYTES, 16 MB) lies in the chunk
  (present-upload-room p (+ 256 (* 16 1024 1024)))
  (let ((at (logand (+ (pr-upload p) 255) (lognot 255))))
    (declare (type u32 at))
    (when (> (+ at (* 16 1024 1024)) (pr-upload-size p)) (return-from pv-data 0))
    (dotimes (s 6) (host-vkp-put32 (+ at (* 4 s)) (gfx-ref g env-stage s constant)))
    (host-vkp-put32 (+ at 24) (gfx-ref g env-buffer color))
    (host-vkp-put32 (+ at 28) (logior (gfx-ref g fog r) (ash (gfx-ref g fog g) 8) (ash (gfx-ref g fog b) 16) #xFF000000))
    (host-vkp-put32 (+ at 32) (min 255 (floor (+ (* (gfx-ref g alpha-test reference) 255.0) 0.5))))
    (dotimes (i 128)
      (host-vkp-put32 (+ at 64 (* 4 i))
                      (logior (ldb (byte 16 0) (gfx-ref g fog-lut i value))
                              (ash (ldb (byte 16 0) (gfx-ref g fog-lut i delta)) 16))))
    (host-vkp-put32 (+ at 36) (gfx-ref g lighting ambient))
    (host-vkp-put32 (+ at 48) (gfx-ref g shadow-texture bias))
    ;; the procedural texture's numbers and tables (envshade.lisp's word 6656 on)
    (when (= (gfx-ref g proctex enable) 1)
      (let ((b (+ at (* 4 6656))))
        (declare (type u32 b))
        (host-vkp-put32 b (f32-bits (gfx-ref g proctex u-amplitude)))
        (host-vkp-put32 (+ b 4) (f32-bits (gfx-ref g proctex v-amplitude)))
        (host-vkp-put32 (+ b 8) (f32-bits (gfx-ref g proctex u-phase)))
        (host-vkp-put32 (+ b 12) (f32-bits (gfx-ref g proctex v-phase)))
        (host-vkp-put32 (+ b 16) (f32-bits (gfx-ref g proctex u-frequency)))
        (host-vkp-put32 (+ b 20) (f32-bits (gfx-ref g proctex v-frequency)))
        (host-vkp-put32 (+ b 24) (f32-bits (float (- (max (gfx-ref g proctex width) 1) 1) 1.0)))
        (host-vkp-put32 (+ b 28) (f32-bits (float (gfx-ref g proctex offset) 1.0)))
        (dotimes (i 896) (host-vkp-put32 (+ b 32 (* 4 i)) (aref ptlut i)))))
    (if (= (gfx-ref g lighting enable) 0)
        (setf (pr-upload p) (+ at (if (= (gfx-ref g proctex enable) 1) (* 4 (+ 6656 8 896)) 576)))
        (progn
          (dotimes (n 8)
            (let ((b (+ at 640 (* 64 n))))
              (declare (type u32 b))
              (host-vkp-put32 b (gfx-ref g light n specular0))
              (host-vkp-put32 (+ b 4) (gfx-ref g light n specular1))
              (host-vkp-put32 (+ b 8) (gfx-ref g light n diffuse))
              (host-vkp-put32 (+ b 12) (gfx-ref g light n ambient))
              (host-vkp-put32 (+ b 16) (f32-bits (gfx-ref g light n x)))
              (host-vkp-put32 (+ b 20) (f32-bits (gfx-ref g light n y)))
              (host-vkp-put32 (+ b 24) (f32-bits (gfx-ref g light n z)))
              (host-vkp-put32 (+ b 28) (f32-bits (gfx-ref g light n spot-x)))
              (host-vkp-put32 (+ b 32) (f32-bits (gfx-ref g light n spot-y)))
              (host-vkp-put32 (+ b 36) (f32-bits (gfx-ref g light n spot-z)))
              (host-vkp-put32 (+ b 40) (f32-bits (gfx-ref g light n distance-bias)))
              (host-vkp-put32 (+ b 44) (f32-bits (gfx-ref g light n distance-scale)))))
          (dotimes (i 6144) (host-vkp-put32 (+ at 2048 (* 4 i)) (aref lut i)))
          (setf (pr-upload p) (+ at (if (= (gfx-ref g proctex enable) 1) (* 4 (+ 6656 8 896)) (+ 2048 (* 4 6144)))))))
    (host-vkp-bind-gcn at)
    1))

(defun pv-vertices (p b)
  "the batch's words into the upload buffer -> their offset, or #xFFFFFFFF when there is no room"
  (declare (type present p) (type isa.pica:pica-batch b))
  (let* ((n (* (isa.pica:pb-count b) isa.pica:+pica-vertex-words+)) (bytes (* 4 n)))
    (declare (type u32 n bytes))
    (present-upload-room p (+ bytes 16))
    (let ((at (present-align p)) (words (isa.pica:pb-words b)))
      (declare (type u32 at))
      (when (> (+ at bytes) (pr-upload-size p)) (return-from pv-vertices #xFFFFFFFF))
      (dotimes (i n) (host-vkp-put32 (+ at (* 4 i)) (aref words i)))
      (setf (pr-upload p) (+ at bytes))
      at)))

(defun pv-vertex-input (pg)
  "the batch's layout (the header) into PG"
  (declare (type gfx pg))
  (dotimes (i 16)
    (setf (gfx-ref pg vertex-attribute i enable) 0 (gfx-ref pg vertex-binding i stride) 0
          (gfx-ref pg vertex-binding i input-rate) (gfx-code input-rate vertex) (gfx-ref pg vertex-binding i divisor) 1))
  (dotimes (loc 7)
    (setf (gfx-ref pg vertex-attribute loc enable) 1 (gfx-ref pg vertex-attribute loc binding) 0
          (gfx-ref pg vertex-attribute loc format) (case loc
                                                     (3 (vk-value VK_FORMAT_R32G32_SFLOAT))
                                                     (5 (vk-value VK_FORMAT_R32G32B32_SFLOAT))
                                                     (6 (vk-value VK_FORMAT_R32_SFLOAT))
                                                     (otherwise (vk-value VK_FORMAT_R32G32B32A32_SFLOAT)))
          (gfx-ref pg vertex-attribute loc offset) (case loc (0 0) (1 32) (2 48) (3 88) (4 16) (5 72) (otherwise 64))))
  (setf (gfx-ref pg vertex-binding 0 stride) (* 4 isa.pica:+pica-vertex-words+)
        (gfx-ref pg vertex-binding count) 1)
  nil)

;;; ---- the draw -----------------------------------------------------------------------------------

(defun pv-note-target (image format)
  "IMAGE is a target of PICA format FORMAT: a new one is stale (memory holds what the guest put there)"
  (declare (type u32 image format))
  (when (and (/= image 0) (< image (pv-images)))
    (when (= (aref *pv-known* image) 0)
      (setf (aref *pv-known* image) 1 (aref *pv-stale* image) 1))
    (setf (aref *pv-format* image) format))
  nil)

(defun present-pica-draw (g b)
  "the triangles of batch B with G's derived abstract state (PG-GFX), through the presenter"
  (declare (type isa.pica:pica-gpu g) (type isa.pica:pica-batch b))
  (let ((p *present*))
    (when (or (= (pr-open p) 0) (< (isa.pica:pb-count b) 3)) (return-from present-pica-draw nil))
    (present-frame p)
    (let* ((gfx (isa.pica:pg-gfx g)) (pg *present-gfx*) (a *present-arena*)
           (w (gfx-ref gfx pass width)) (h (gfx-ref gfx pass height))
           (n (- (gfx-ref gfx color-target 0 format) #x17100))
           (caddr (wrap 32 (gfx-ref gfx attachment 0 address)))
           (daddr (wrap 32 (gfx-ref gfx depth-attachment address)))
           (dn (- (gfx-ref gfx depth-target format) #x17200))
           (cimg 0) (dimg 0) (clear-depth 0) (fill 0) (textures 0) (vertices 0))
      (declare (type u32 w h n caddr daddr dn cimg dimg clear-depth textures vertices) (type u64 fill))
      (when (or (> n 4) (= w 0) (= h 0)) (return-from present-pica-draw (pv-skip p 4)))
      (let ((vw (gfx-ref gfx viewport 0 width)) (vh (gfx-ref gfx viewport 0 height)))
        (unless (and (> (abs vw) 0.5) (> (abs vh) 0.5) (< (abs vw) 4096.0) (< (abs vh) 4096.0)
                     (> (gfx-ref gfx scissor 0 width) 0) (> (gfx-ref gfx scissor 0 height) 0))
          (return-from present-pica-draw (pv-skip p 6))))
      ;; every colour target is an RGBA8 image: the PICA's format applies at the write-back
      (setf (gfx-ref gfx color-target 0 format) +pv-target-code+)
      ;; the targets, loaded or cleared when memory is newer (both end the rendering)
      (unless (= caddr 0)
        (setq cimg (present-target p caddr w h +pv-target-code+))
        (pv-note-target cimg n)
        (when (and (/= cimg 0) (< cimg (pv-images)) (= (aref *pv-stale* cimg) 1))
          (setf (aref *pv-stale* cimg) 0)
          (pv-load-target p cimg caddr w h n)))
      (unless (or (= daddr 0) (> dn 3))
        (setq dimg (present-target p daddr w h (gfx-ref gfx depth-target format)))
        (pv-note-target dimg (+ #x100 dn))
        (when (and (/= dimg 0) (< dimg (pv-images)) (= (aref *pv-stale* dimg) 1))
          (setf (aref *pv-stale* dimg) 0)
          ;; the depth from memory; the stencil (D24S8) cleared to the first pixel's, or both when the
          ;; load had no room
          (setq fill (pv-depth-fill daddr dn)
                clear-depth (if (= (pv-load-depth p dimg daddr w h dn) 1) (if (= dn 3) 2 0) 1))))
      ;; modules and textures first: uploads end the rendering
      (when (= *pv-vs* 0) (setq *pv-vs* (pv-module p gfx 0)))
      (let ((fs (pv-module p gfx 1)))
        (declare (type u32 fs))
        (when (or (= *pv-vs* 0) (= fs 0)) (return-from present-pica-draw (pv-skip p 1)))
        (setq textures (pv-prepare-textures p gfx))
        (when (= (pv-data p gfx (isa.pica:pg-lut-light g) (isa.pica:pg-lut-proctex g)) 0) (return-from present-pica-draw (pv-skip p 2)))
        (setq vertices (pv-vertices p b))
        (when (= vertices #xFFFFFFFF) (return-from present-pica-draw (pv-skip p 3)))
        (when (= (present-pass p gfx) 0) (return-from present-pica-draw (pv-skip p 4)))
        (when (and (/= clear-depth 0) (/= (pr-pass-depth p) 0))
          (let ((aspects (logior (if (= clear-depth 1) 2 0) (if (= dn 3) 4 0))))
            (declare (type u32 aspects))
            (gfx-clear pg aspects 0 0.0 0.0 0.0 0.0 (min 1.0 (max 0.0 (bits-f32 (ldb (byte 32 0) fill))))
                       (ldb (byte 8 32) fill) 0 0 w h)
            (let ((gfx pg)) (vk-emit-clear a (pr-cb p) gfx))
            (vka-reset a)))
        ;; the pipeline's state: the derived state, with the host's formats, the modules, one sample
        (present-copy-gfx pg gfx)
        (pv-vertex-input pg)
        (setf (gfx-ref pg color-target 0 format) (present-surface-vk-format +pv-target-code+))
        (when (= (aref (pr-pass-color p) 0) 0) (setf (gfx-ref pg color-target 0 format) 0))
        (setf (gfx-ref pg program vertex) (pv-module-at (- *pv-vs* 1))
              (gfx-ref pg program fragment) (pv-module-at (- fs 1))
              (gfx-ref pg viewport count) 1 (gfx-ref pg scissor count) 1 (gfx-ref pg multisample samples) 1
              (gfx-ref pg primitive restart) 0
              (gfx-ref pg depth-target format) (present-surface-vk-format (gfx-ref gfx depth-target format))
              (gfx-ref pg depth-target stencil-format) (present-surface-vk-format (gfx-ref gfx depth-target stencil-format))
              (gfx-ref pg raster depth-negative-one) 0)
        (when (= (pr-pass-depth p) 0)
          (setf (gfx-ref pg depth-target format) 0 (gfx-ref pg depth test) 0 (gfx-ref pg depth write) 0
                (gfx-ref pg depth-target stencil-format) 0))
        (when (= (gfx-ref pg depth-target stencil-format) 0) (setf (gfx-ref pg stencil test) 0))
        ;; a logic op of COPY is no logic op (the feature logicOp is not required)
        (when (= (gfx-ref pg logic-op op) (gfx-code logic-op copy)) (setf (gfx-ref pg logic-op enable) 0))
        (let ((pipeline (present-pipeline p pg)))
          (when (= pipeline 0) (return-from present-pica-draw (pv-skip p 5)))
          (unless (= pipeline (pr-pipeline p))
            (vk-emit-bind-pipeline a (pr-cb p) pipeline)
            (setf (pr-pipeline p) pipeline)))
        (when (= (pv-bind-textures p textures) 0) (return-from present-pica-draw (pv-skip p 8)))
        (let* ((cb (pr-cb p)) (vy (gfx-ref gfx viewport 0 y)) (vh (gfx-ref gfx viewport 0 height))
               (near (gfx-ref gfx viewport 0 min-depth)) (far (gfx-ref gfx viewport 0 max-depth))
               (sy (gfx-ref gfx scissor 0 y)) (sh (gfx-ref gfx scissor 0 height))
               (top (if (> (+ sy sh) h) 0 (- h (+ sy sh)))))
          (declare (type u32 sy sh top))
          ;; y counted from the top
          (vk-emit-viewport a cb 0 (gfx-ref gfx viewport 0 x) (- (float h 1.0) (+ vy vh)) (gfx-ref gfx viewport 0 width) vh
                            (min 1.0 (max 0.0 near)) (min 1.0 (max 0.0 far)))
          (let ((x (min (gfx-ref gfx scissor 0 x) (pr-pass-width p))) (y (min top (pr-pass-height p))))
            (vk-emit-scissor a cb 0 x y (min (gfx-ref gfx scissor 0 width) (- (pr-pass-width p) x))
                             (min sh (- (pr-pass-height p) y))))
          (vk-emit-depth a cb (gfx-ref pg depth test) (gfx-ref pg depth write) (gfx-ref gfx depth compare))
          (vk-emit-raster a cb (gfx-ref gfx raster cull-mode) (gfx-ref gfx raster front-face))
          (vk-emit-stencil-reference a cb 1 (gfx-ref gfx stencil-face 0 reference))
          (vk-emit-stencil-reference a cb 2 (gfx-ref gfx stencil-face 1 reference))
          (vk-emit-blend-constants a cb (gfx-ref gfx blend-constant r) (gfx-ref gfx blend-constant g)
                                   (gfx-ref gfx blend-constant b) (gfx-ref gfx blend-constant a))
          (vk-emit-vertex-buffer a cb 0 (present-upload-buffer-of p vertices) (present-upload-local p vertices))
          (vk-emit-draw a cb (isa.pica:pb-count b) 1 0 0))
        (vka-reset a)
        (unless (or (= cimg 0) (>= cimg (pv-images))) (setf (aref *pv-dirty* cimg) 1))
        (unless (or (= dimg 0) (>= dimg (pv-images)) (= (pr-pass-depth p) 0) (= (gfx-ref pg depth write) 0))
          (setf (aref *pv-dirty* dimg) 1))
        (setq *pv-pending* 1 *pv-draws* (+ *pv-draws* 1))
        (setf (pr-draws p) (+ (pr-draws p) 1)))))
  nil)

(defun pica-vk-say-status ()
  "at the run's end: the draws, the skips by reason, the textures, the targets' traffic"
  (lib:say 0 "picavk: draws " (udec *pv-draws*) ", skipped " (udec *pv-skips*) " (modules "
           (udec (aref *pv-why-count* 1)) ", data " (udec (aref *pv-why-count* 2)) ", vertices "
           (udec (aref *pv-why-count* 3)) ", pass " (udec (aref *pv-why-count* 4)) ", pipeline "
           (udec (aref *pv-why-count* 5)) ", viewport " (udec (aref *pv-why-count* 6)) ", descriptors "
           (udec (aref *pv-why-count* 8)) "), fragment modules " (udec *pv-mod-count*) ", textures decoded "
           (udec *pv-tex-decoded*) ", write-backs " (udec *pv-writebacks*) ", loads " (udec *pv-loads*)
           ", depth write-backs " (udec *pv-depth-writebacks*) ", depth loads " (udec *pv-depth-loads*))
  nil)
