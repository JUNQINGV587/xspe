;;;; rdnavk.lisp - the pair RDNA -> Vulkan: the PS5 GPU's draws through the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS5's command processor is the PS4's (src/isa/pm4, with gfx10's
;;;; packets) and its programs RDNA's; what a draw needs on Vulkan is here,
;;;; as the PS4's is in pm4vk*.lisp (which is GCN's: XSPE_ISEL_NEEDS_PM4VK).
;;;; Package RDNAVK. The registers by Mesa's gfx103.json [MESAREGS] (SH at
;;;; #xB000, context at #x28000, four bytes each):
;;;;
;;;;   programs   the vertex stage, a primitive shader (an NGG GS) at
;;;;              SPI_SHADER_PGM_LO_ES (#x2CC8) with SPI_SHADER_USER_DATA_GS_0..31
;;;;              (#x2C8C), as KytyPS5's agc.cpp sets it [KYTYPS5]; the
;;;;              fragment stage at SPI_SHADER_PGM_LO_PS (#x2C08) with
;;;;              SPI_SHADER_USER_DATA_PS_0.. (#x2C0C); their user SGPR counts
;;;;              SPI_SHADER_PGM_RSRC2_GS/PS (#x2C8B, #x2C0B) USER_SGPR [5:1],
;;;;              USER_SGPR_MSB [27]. Walked and translated by the AMD pair
;;;;              (src/isel/amdspvt.lisp, rdnaspv.lisp: GW-ISA +amd-gfx10+);
;;;;              modules cached by stage and the walk's hash
;;;;   data       the tables and the buffers the programs read, set 1 binding 2,
;;;;              as pm4vk.lisp lays them out
;;;;   textures   each image the fragment stage samples: its T# (gfx10's words,
;;;;              Mesa's gfx10-rsrc.json [MESARSRC]: BASE_ADDRESS word 0 and
;;;;              word 1 [7:0], FORMAT word 1 [28:20] (src/isa/rdna/desc.lisp),
;;;;              WIDTH word 1 [31:30] and word 2 [11:0], HEIGHT word 2 [27:14],
;;;;              DST_SEL_X..W word 3 [11:0], SW_MODE [24:20], TYPE [31:28]) and
;;;;              its S# (the PS4's words): a 2D image of SW_MODE 0 (linear,
;;;;              rows of the width) or #x1B (64 KiB R_X, the render-target
;;;;              tiling of src/isa/rdna/tile.lisp) is uploaded; another is a
;;;;              1 x 1 black image (TODO)
;;;;   target     colour target 0: CB_COLOR0_BASE (#xA318) and CB_COLOR0_BASE_EXT
;;;;              (#xA390) << 8, CB_COLOR0_INFO's FORMAT, NUMBER_TYPE and
;;;;              COMP_SWAP (#xA31C, GCN's fields), its size CB_COLOR0_ATTRIB2
;;;;              (#xA3B0: MIP0_HEIGHT [13:0], MIP0_WIDTH [27:14], each less 1),
;;;;              as a presenter image (one per address); a flip of a buffer at
;;;;              that address shows the image (PRESENT-PS5-TARGET-IMAGE,
;;;;              src/sys/ps5/display.lisp). Targets 1..7 and depth: TODO
;;;;   state      the rest as isa.pm4's derive.lisp gives it (the viewport, the
;;;;              scissors, blending, culling, the primitive type and the
;;;;              indices: registers that gfx10 keeps where gfx7 has them)
;;;;
;;;; The machine calls PRESENT-PS5-DRAW from its pm4-event (src/sys/ps5/gpu.lisp).

(defpackage :rdnavk
  (:use :cl :core :isa.pm4 :isa.vk :present)
  (:export #:present-ps5-draw #:present-ps5-target-image #:*ps5-draws* #:*ps5-skips* #:*ps5-why*
           #:*ps5-made* #:*ps5-failed-op*))

(in-package :rdnavk)

(defconstant +pgm-lo-es+ #x2CC8)
(defconstant +rsrc2-gs+ #x2C8B)
(defconstant +user-data-gs+ #x2C8C)
(defconstant +pgm-lo-ps+ #x2C08)
(defconstant +rsrc2-ps+ #x2C0B)
(defconstant +user-data-ps+ #x2C0C)
(defconstant +ps-input-ena+ #xA1B3)
(defconstant +ps-input-cntl-0+ #xA191)
(defconstant +cb-color0-base+ #xA318)
(defconstant +cb-color0-base-ext+ #xA390)
(defconstant +cb-color0-attrib2+ #xA3B0)
(defconstant +cb-target-mask+ #xA08E)

(defmacro ps5-modules () 64)

(declaim (type (simple-array u64 (64)) *mod-key* *mod-handle*) (type u32 *mod-count* *mod-next*)
         (type u32 *ps5-draws* *ps5-skips* *ps5-why* *ps5-made* *ps5-failed-op*))
(defparameter *mod-key* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *mod-handle* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *mod-count* 0)
(defparameter *mod-next* 0)
(defparameter *ps5-draws* 0)
(defparameter *ps5-skips* 0)
(defparameter *ps5-why* 0)              ; the last skip's reason: 1 walk, 2 translate, 3 data, 4 pass, 5 pipeline, 6 viewport
(defparameter *ps5-made* 0)             ; modules translated
(defparameter *ps5-failed-op* 0)        ; the last opcode index (+ 1) a translation failed on
(defparameter *gs-walk* (isel:make-gcn-walk :stage 0 :isa isel:+amd-gfx10+))
(defparameter *ps-walk* (isel:make-gcn-walk :stage 1 :isa isel:+amd-gfx10+))
(defparameter *xl* (isel:make-gcn-xl))

;;; ---- textures --------------------------------------------------------------------------------------

(defmacro ps5-textures () 32)

(declaim (type (simple-array u64 (32)) *tex-key* *tex-hash*) (type (simple-array u32 (32)) *tex-image* *tex-vk*)
         (type (simple-array u64 (32)) *tex-view*) (type (simple-array u64 (20)) *unit-view* *unit-sampler*)
         (type (simple-array u32 (20)) *unit-layout*) (type u32 *tex-count* *tex-next* *dummy*)
         (type (simple-array u64 (16)) *smp-key* *smp-handle*) (type u32 *smp-count*))
(defparameter *tex-key* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *tex-hash* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *tex-image* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *tex-vk* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *tex-view* (make-array 32 :element-type 'u64 :initial-element 0))
(defparameter *tex-count* 0)
(defparameter *tex-next* 0)
(defparameter *dummy* 0)
(defparameter *dummy-view* 0)
(defparameter *smp-key* (make-array 16 :element-type 'u64 :initial-element 0))
(defparameter *smp-handle* (make-array 16 :element-type 'u64 :initial-element 0))
(defparameter *smp-count* 0)
(defparameter *unit-view* (make-array 20 :element-type 'u64 :initial-element 0))     ; vk-texture-writes' 20 units
(defparameter *unit-sampler* (make-array 20 :element-type 'u64 :initial-element 0))
(defparameter *unit-layout* (make-array 20 :element-type 'u32 :initial-element 0))
(declaim (type u64 *dummy-view*))

(defun ps5-textures-close (p)
  (declare (type present p))
  (dotimes (i *tex-count*)
    (unless (= (aref *tex-view* i) 0) (vk-destroy-image-view (pr-device p) (aref *tex-view* i))))
  (unless (= *dummy-view* 0) (vk-destroy-image-view (pr-device p) *dummy-view*))
  (dotimes (i *smp-count*) (vk-destroy-sampler (pr-device p) (aref *smp-handle* i)))
  (setq *tex-count* 0 *tex-next* 0 *dummy* 0 *dummy-view* 0 *smp-count* 0)
  nil)

(defun ps5-derive-image (g u img base)
  "texture unit U and sampler U of G from the walk's T# at IMG[BASE..BASE+7] and the S# after it -> the
   SW_MODE + 1 of a 2D image this uploads, 0 otherwise"
  (declare (type gfx g) (type u8 u) (type (simple-array u32 (192)) img) (type u32 base))
  (let* ((t0 (aref img base)) (t1 (aref img (+ base 1))) (t2 (aref img (+ base 2))) (t3 (aref img (+ base 3)))
         (s0 (aref img (+ base 8))) (s1 (aref img (+ base 9))) (s2 (aref img (+ base 10))) (s3 (aref img (+ base 11)))
         (f (isa.rdna:rdna-desc-format (ldb (byte 9 20) t1)))
         (code (gcn-texture-format (ldb (byte 6 0) f) (ldb (byte 4 8) f)))
         (ty (ldb (byte 4 28) t3)) (sw (ldb (byte 5 20) t3)))
    (declare (type u32 t0 t1 t2 t3 s0 s1 s2 s3 f code ty sw))
    (setf (gfx-ref g texture u enable) 0)
    (setf (gfx-ref g texture u kind) (gfx-code texture-kind d2)
          (gfx-ref g texture u format) code
          (gfx-ref g texture u address) (ash (logior t0 (ash (ldb (byte 8 0) t1) 32)) 8)
          (gfx-ref g texture u layout) (gfx-code texture-layout linear)
          (gfx-ref g texture u tile-mode) sw
          (gfx-ref g texture u width) (+ 1 (logior (ldb (byte 2 30) t1) (ash (ldb (byte 12 0) t2) 2)))
          (gfx-ref g texture u height) (+ 1 (ldb (byte 14 14) t2))
          (gfx-ref g texture u depth) 1
          (gfx-ref g texture u pitch) (+ 1 (logior (ldb (byte 2 30) t1) (ash (ldb (byte 12 0) t2) 2)))
          (gfx-ref g texture u levels) 1
          (gfx-ref g texture u swizzle-r) (isa.pm4::gcn-dst-sel (ldb (byte 3 0) t3))
          (gfx-ref g texture u swizzle-g) (isa.pm4::gcn-dst-sel (ldb (byte 3 3) t3))
          (gfx-ref g texture u swizzle-b) (isa.pm4::gcn-dst-sel (ldb (byte 3 6) t3))
          (gfx-ref g texture u swizzle-a) (isa.pm4::gcn-dst-sel (ldb (byte 3 9) t3))
          (gfx-ref g texture u srgb) (if (= (ldb (byte 4 8) f) 9) 7 0)
          (gfx-ref g texture u unnormalized) (ldb (byte 1 15) s0)
          (gfx-ref g sampler u address-u) (isa.pm4::gcn-clamp (ldb (byte 3 0) s0))
          (gfx-ref g sampler u address-v) (isa.pm4::gcn-clamp (ldb (byte 3 3) s0))
          (gfx-ref g sampler u address-w) (isa.pm4::gcn-clamp (ldb (byte 3 6) s0))
          (gfx-ref g sampler u mag-filter) (if (logbitp 20 s2) (gfx-code filter linear) (gfx-code filter nearest))
          (gfx-ref g sampler u min-filter) (if (logbitp 22 s2) (gfx-code filter linear) (gfx-code filter nearest))
          (gfx-ref g sampler u mipmap-mode) (gfx-code mipmap-mode none)
          (gfx-ref g sampler u lod-bias) 0.0
          (gfx-ref g sampler u min-lod) 0.0
          (gfx-ref g sampler u max-lod) (/ (float (ldb (byte 12 12) s1) 1.0) 256.0)
          (gfx-ref g sampler u anisotropy) 1.0
          (gfx-ref g sampler u compare-enable) 0
          (gfx-ref g sampler u compare) (isa.pm4::gcn-compare (ldb (byte 3 12) s0)))
    (let ((b (ldb (byte 2 30) s3)))
      (setf (gfx-ref g sampler u border-r) (if (= b 2) 1.0 0.0) (gfx-ref g sampler u border-g) (if (= b 2) 1.0 0.0)
            (gfx-ref g sampler u border-b) (if (= b 2) 1.0 0.0)
            (gfx-ref g sampler u border-a) (if (or (= b 1) (= b 2)) 1.0 0.0)))
    (if (and (/= code 0) (= ty 9) (or (= sw 0) (= sw isa.rdna:+tile-mode-render-target+))
             (= (gcn-format-block-side code) 1)
             (let ((b (gcn-format-bytes code))) (or (= b 1) (= b 2) (= b 4) (= b 8) (= b 16))))
        (progn (setf (gfx-ref g texture u enable) 1) (+ sw 1))
        0)))

(defmacro ps5-guest-word (bytes offset)
  `(mem-read ,(* 8 bytes) (+ src ,offset) :le))
(defmacro ps5-host-word (bytes offset value)
  `(,(ecase bytes (1 'host-vkp-put8) (2 'host-vkp-put16) (4 'host-vkp-put32)) (+ dst ,offset) ,value))

(defun ps5-convert (code src dst gbytes)
  "one texel of format CODE from guest SRC to upload DST"
  (declare (type u32 code src dst gbytes))
  (if (= (vk-format-transform code :texture) 1)
      (vk-repack code :texture ps5-guest-word ps5-host-word)
      (host-vkp-put-guest dst src gbytes 0))
  nil)

(defun ps5-texture-at (g u x y)
  "the guest address of texel (X, Y) of unit U"
  (declare (type gfx g) (type u8 u) (type u32 x y))
  (let ((b (gcn-format-bytes (gfx-ref g texture u format))) (w (gfx-ref g texture u width))
        (base (wrap 32 (gfx-ref g texture u address))))
    (declare (type u32 b w base))
    (if (= (gfx-ref g texture u tile-mode) 0)
        (wrap 32 (+ base (* b (+ x (* y w)))))
        (wrap 32 (+ base (isa.rdna:rt-tile-offset b x y w))))))

(defun ps5-texture-view (p g u)
  "unit U's view: its image from the cache, uploaded when new or changed -> the view, 0 when it cannot be made"
  (declare (type present p) (type gfx g) (type u8 u))
  (let* ((code (gfx-ref g texture u format)) (vk (vk-format-of code :texture))
         (w (gfx-ref g texture u width)) (h (gfx-ref g texture u height)) (gbytes (gcn-format-bytes code))
         (hbytes (vk-format-host-bytes code :texture))
         (key (present-mix (present-mix (gfx-ref g texture u address) (logior code (ash w 16) (ash h 32)))
                           (logior (gfx-ref g texture u tile-mode) (ash (gfx-ref g texture u srgb) 8)
                                   (ash (gfx-ref g texture u swizzle-r) 16) (ash (gfx-ref g texture u swizzle-g) 24)
                                   (ash (gfx-ref g texture u swizzle-b) 32) (ash (gfx-ref g texture u swizzle-a) 40))))
         (hash #xCBF29CE484222325) (slot #xFFFFFFFF))
    (declare (type u32 code vk w h gbytes hbytes slot) (type u64 key hash))
    (when (or (= vk 0) (> (* w h) (* 4096 4096))) (return-from ps5-texture-view 0))
    ;; the content: 256 bytes of every 4 KiB of the rows' span
    (let ((span (* w h gbytes)) (base (wrap 32 (gfx-ref g texture u address))))
      (declare (type u32 span base))
      (loop for o of-type u32 from 0 below span by #x1000
            do (setq hash (present-mix hash (host-mem-hash (wrap 32 (+ base o)) (min 256 (- span o)))))))
    (dotimes (i *tex-count*)
      (when (= (aref *tex-key* i) key) (setq slot i) (return)))
    (when (and (/= slot #xFFFFFFFF) (= (aref *tex-hash* slot) hash))
      (return-from ps5-texture-view (aref *tex-view* slot)))
    (when (= slot #xFFFFFFFF)
      (if (< *tex-count* (ps5-textures))
          (setq slot *tex-count* *tex-count* (+ *tex-count* 1))
          (setq slot *tex-next* *tex-next* (mod (+ *tex-next* 1) (ps5-textures))))
      (unless (= (aref *tex-view* slot) 0) (vk-destroy-image-view (pr-device p) (aref *tex-view* slot)))
      (unless (= (aref *tex-image* slot) 0) (host-vkp-image-free (aref *tex-image* slot)))
      (setf (aref *tex-view* slot) 0 (aref *tex-key* slot) key (aref *tex-vk* slot) vk
            (aref *tex-image* slot) (host-vkp-texture w h 1 1 1 vk (if (= (vk-srgb-format vk) 0) 0 4)))
      (when (= (aref *tex-image* slot) 0) (setf (aref *tex-key* slot) 0) (return-from ps5-texture-view 0)))
    (let ((image (aref *tex-image* slot)) (at (present-align p)))
      (declare (type u32 image at))
      (when (> (+ at (* w h hbytes)) (pr-upload-size p)) (return-from ps5-texture-view 0))
      (dotimes (y h)
        (dotimes (x w)
          (ps5-convert code (ps5-texture-at g u x y) (+ at (* hbytes (+ x (* y w)))) gbytes)))
      (setf (pr-upload p) (+ at (* w h hbytes)))
      (present-end-pass p)
      (host-vkp-texture-copy image 0 0 w h 1 at)
      (host-vkp-image-use image 1)
      (setf (aref *tex-hash* slot) hash)
      (when (= (aref *tex-view* slot) 0)
        (let* ((srgb (and (= (gfx-ref g texture u srgb) 7) (/= (vk-srgb-format vk) 0)))
               (sw 0))
          (declare (type u32 sw))
          (dotimes (o 4)
            (let ((s (case o (0 (gfx-ref g texture u swizzle-r)) (1 (gfx-ref g texture u swizzle-g))
                       (2 (gfx-ref g texture u swizzle-b)) (otherwise (gfx-ref g texture u swizzle-a)))))
              (setq sw (logior sw (ash (if (< s (gfx-code component-swizzle r)) s
                                           (vk-texture-channel code (- s (gfx-code component-swizzle r))))
                                       (* 8 o))))))
          (setf (aref *tex-view* slot)
                (vk-emit-image-view *present-arena* (pr-device p) (host-vkp-image-handle image)
                                    (if srgb (vk-srgb-format vk) vk) (vk-value VK_IMAGE_VIEW_TYPE_2D) sw
                                    (vk-value VK_IMAGE_ASPECT_COLOR_BIT) 1 1))
          (vka-reset *present-arena*)))
      (aref *tex-view* slot))))

(defun ps5-dummy (p)
  "a 1 x 1 image of (0, 0, 0, 0) for a unit not uploaded -> its view"
  (declare (type present p))
  (let ((format (vk-value VK_FORMAT_R8G8B8A8_UNORM)))
    (when (= *dummy* 0)
      (let ((image (host-vkp-texture 1 1 1 1 1 format 0)) (at (present-align p)))
        (when (= image 0) (return-from ps5-dummy 0))
        (host-vkp-put32 at 0)
        (setf (pr-upload p) (+ at 4))
        (present-end-pass p)
        (host-vkp-texture-copy image 0 0 1 1 1 at)
        (host-vkp-image-use image 1)
        (setq *dummy* image
              *dummy-view* (vk-emit-image-view *present-arena* (pr-device p) (host-vkp-image-handle image) format
                                               (vk-value VK_IMAGE_VIEW_TYPE_2D) #x06050403
                                               (vk-value VK_IMAGE_ASPECT_COLOR_BIT) 1 1))
        (vka-reset *present-arena*)))
    *dummy-view*))

(defun ps5-sampler (p g u key)
  (declare (type present p) (type gfx g) (type u8 u) (type u64 key))
  (dotimes (i *smp-count*)
    (when (= (aref *smp-key* i) key) (return-from ps5-sampler (aref *smp-handle* i))))
  (let ((s (vk-emit-sampler *present-arena* (pr-device p) g u)))
    (vka-reset *present-arena*)
    (when (and (/= s 0) (< *smp-count* 16))
      (setf (aref *smp-key* *smp-count*) key (aref *smp-handle* *smp-count*) s *smp-count* (+ *smp-count* 1)))
    s))

(defun ps5-prepare-textures (p g w)
  "the fragment stage's images as units 0.. of G, uploaded (before the rendering) -> the mask of units"
  (declare (type present p) (type gfx g) (type isel:gcn-walk w))
  (let ((mask 0) (img (isel:gw-img w)))
    (declare (type u32 mask))
    (dotimes (k (min (isel:gw-nimg w) 16))
      (let ((u k) (key #xCBF29CE484222325))
        (declare (type u8 u) (type u64 key))
        (let ((sw (ps5-derive-image g u img (* 12 k))))
          (lib:say 3 "rdnavk: image " (udec k) " T# " (hex (aref img (* 12 k)) 8) " " (hex (aref img (+ (* 12 k) 1)) 8)
                   " " (hex (aref img (+ (* 12 k) 2)) 8) " " (hex (aref img (+ (* 12 k) 3)) 8) " "
                   (udec (gfx-ref g texture u width)) "x" (udec (gfx-ref g texture u height)) " format "
                   (hex (gfx-ref g texture u format) 1) " tiling " (udec sw))
          (setf (aref *unit-layout* u) (vk-value VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL))
          (let ((v (if (= sw 0) 0 (ps5-texture-view p g u))))
            (setf (aref *unit-view* u) (if (= v 0) (ps5-dummy p) v))))
        (dotimes (i 4) (setq key (present-mix key (aref img (+ (* 12 k) 8 i)))))
        (setf (aref *unit-sampler* u) (ps5-sampler p g u key))
        (setq mask (logior mask (ash 1 u)))))
    mask))

(defun ps5-bind-textures (p mask)
  "the prepared units of MASK for the draw (after the pipeline)"
  (declare (type present p) (type u32 mask))
  (let ((m mask))
    (declare (type u32 m))
    (unless (= m 0)
      (dotimes (u 16)
        (when (or (= (aref *unit-view* u) 0) (= (aref *unit-sampler* u) 0))
          (setq m (logand m (lognot (ash 1 u))))))
      (let ((writes (vk-texture-writes *present-arena* m *unit-view* *unit-sampler* *unit-layout* 0)))
        (declare (type (unsigned-byte 64) writes))
        (unless (= writes 0)
          (vk-emit-descriptors *present-arena* (pr-cb p) (pr-layout p) (pr-device p) (host-vkp-texture-pool)
                               (host-vkp-texture-set-layout) (logcount m) writes)))
      (vka-reset *present-arena*)))
  nil)

;;; ---- the presenter's GPU hooks, modules, walks, data ---------------------------------------------

(defun present-gpu-open (p)
  "the PS5's modules and textures start empty"
  (declare (type present p) (ignorable p))
  (setq *mod-count* 0 *mod-next* 0 *tex-count* 0 *tex-next* 0 *dummy* 0 *dummy-view* 0 *smp-count* 0)
  nil)

(defun present-gpu-close (p)
  (declare (type present p))
  (dotimes (i *mod-count*) (host-vk-destroy-shader-module (pr-device p) (aref *mod-handle* i) 0))
  (setq *mod-count* 0 *mod-next* 0)
  (ps5-textures-close p)
  nil)

(defun ps5-module (p w ps-ena extra)
  "the shader module of the walked program W, cached or translated -> its handle, 0 on failure"
  (declare (type present p) (type isel:gcn-walk w) (type u32 ps-ena) (type u64 extra))
  (let ((key (wrap 64 (logxor (isel:gw-hash w) (* ps-ena #x9E3779B9) extra))))
    (dotimes (i *mod-count*)
      (when (= (aref *mod-key* i) key) (return-from ps5-module (aref *mod-handle* i))))
    (let* ((x *xl*) (n (isel:gcnspv-translate x w ps-ena)))
      (when (= n 0)
        (setq *ps5-failed-op* (if (= (isel:gx-failed x) 0) #x20000 (isel:gx-failed x)))
        (lib:say 2 "rdnavk: stage " (udec (isel:gw-stage w)) " not translated: " (hex *ps5-failed-op* 1))
        (when (< (isel:gx-failed x) #x10000)
          (lib:say-on 2 "rdnavk:   the opcode ")
          (isa.rdna:rdna-say-op (- (isel:gx-failed x) 1))
          (lib:say 2 ""))
        (return-from ps5-module 0))
      (let* ((a *present-arena*) (code (vk-alloc a "uint32_t" n)) (words (isel:gx-words x)))
        (when (= (vka-overflow a) 1) (vka-reset a) (setq *ps5-failed-op* #x20001) (return-from ps5-module 0))
        (dotimes (i n) (vk-set a "uint32_t" (vk-elt "uint32_t" code i) (aref words i)))
        (let ((h (vk-emit-shader-module a (pr-device p) code (* 4 n))))
          (vka-reset a)
          (when (= h 0) (setq *ps5-failed-op* #x20002))
          (unless (= h 0)
            (let ((slot (if (< *mod-count* (ps5-modules))
                            (prog1 *mod-count* (setq *mod-count* (+ *mod-count* 1)))
                            (prog1 *mod-next*
                              (host-vk-destroy-shader-module (pr-device p) (aref *mod-handle* *mod-next*) 0)
                              (setq *mod-next* (mod (+ *mod-next* 1) (ps5-modules)))))))
              (setf (aref *mod-key* slot) key (aref *mod-handle* slot) h)
              (setq *ps5-made* (+ *ps5-made* 1))))
          h)))))

(defun ps5-walk (lvp w pgm user rsrc2 ngg)
  "walk the program whose address register is PGM with its user data from register USER (as many as RSRC2
   says, of 32), NGG 1 the vertex stage's start -> 1 or 0"
  (declare (type lvp lvp) (type isel:gcn-walk w) (type u32 pgm user rsrc2 ngg))
  (let ((address (wrap 32 (ash (logior (pm4-reg lvp pgm) (ash (ldb (byte 8 0) (pm4-reg lvp (+ pgm 1))) 32)) 8)))
        (n (min 32 (logior (ldb (byte 5 1) (pm4-reg lvp rsrc2)) (ash (ldb (byte 1 27) (pm4-reg lvp rsrc2)) 5)))))
    (declare (type u32 address n))
    (when (= address 0) (return-from ps5-walk 0))
    (dotimes (i 128) (setf (aref (isel:gw-sgpr w) i) 0))
    (dotimes (i 32)
      (let ((v (if (< i n) (pm4-reg lvp (+ user i)) 0)))
        (setf (aref (isel:gw-table w) i) v (aref (isel:gw-sgpr w) i) v)))
    (when (= ngg 1) (isel::rdna-ngg-walk-start (isel:gw-sgpr w) 32))
    (let ((r (isel:gcn-walk-program w address)))
      (when (= r 0)
        (lib:say 2 "rdnavk: stage " (udec (isel:gw-stage w)) " at " (hex address 8) " not walked: why "
                 (udec (isel:gw-why w)) " after " (udec (isel:gw-n w)) " instructions"))
      r)))

(defun ps5-index (lvp k)
  "index K of LVP's draw, 16 or 32-bit"
  (declare (type lvp lvp) (type u32 k))
  (let ((i (+ k (lvp-draw-first lvp))))
    (if (= (lvp-index-type lvp) 1) (mem-read 32 (wrap 32 (+ (lvp-index-base lvp) (* 4 i))) :le)
        (mem-read 16 (wrap 32 (+ (lvp-index-base lvp) (* 2 i))) :le))))

(defun ps5-data (p)
  "both stages' tables and their buffers into the upload buffer, bound -> 1, or 0 when there is no room"
  (declare (type present p))
  (let* ((at (logand (+ (pr-upload p) 255) (lognot 255))) (next (* 4 isel:+gcn-data-buffers+)))
    (declare (type u32 at next))
    (dotimes (s 2)
      (let ((w (if (= s 0) *gs-walk* *ps-walk*)))
       (dotimes (b (isel:gw-nbuf w))
        (let ((bytes (logand (+ (aref (isel:gw-buf-bytes w) b) 3) (lognot 3))))
          (when (or (> (+ next bytes) (* 16 1024 1024)) (> (+ at next bytes) (pr-upload-size p)))
            (return-from ps5-data 0))
          (host-vkp-put-guest (+ at next) (wrap 32 (aref (isel:gw-buf-addr w) b)) bytes 0)
          (setf (aref (isel:gw-table w) (aref (isel:gw-buf-slot w) b)) next)
          (setq next (logand (+ next bytes 15) (lognot 15)))))))
    (when (> (+ at next) (pr-upload-size p)) (return-from ps5-data 0))
    (dotimes (s 2)
      (let ((w (if (= s 0) *gs-walk* *ps-walk*)))
        (dotimes (i (isel:gw-tn w))
          (host-vkp-put32 (+ at (* 4 (+ i (* s isel:+gcn-table-dwords+)))) (aref (isel:gw-table w) i)))))
    (setf (pr-upload p) (+ at next))
    (host-vkp-bind-gcn at)
    1))

(defun ps5-skip (p why)
  (declare (type present p) (type u32 why))
  (setq *ps5-skips* (+ *ps5-skips* 1) *ps5-why* why)
  (lib:say 3 "rdnavk: draw skipped: " (udec why))
  (present-skip p 0)
  nil)

;;; ---- the draw -------------------------------------------------------------------------------------

(defun ps5-target (lvp g)
  "colour target 0 of the draw into G (the derived state's target 0 replaced by gfx10's), 1..7 off"
  (declare (type lvp lvp) (type gfx g))
  (let* ((base (logior (pm4-reg lvp +cb-color0-base+) (ash (ldb (byte 8 0) (pm4-reg lvp +cb-color0-base-ext+)) 32)))
         (a2 (pm4-reg lvp +cb-color0-attrib2+))
         (on (and (/= base 0) (/= (ldb (byte 4 0) (pm4-reg lvp +cb-target-mask+)) 0)))
         (w (+ 1 (ldb (byte 14 14) a2))) (h (+ 1 (ldb (byte 14 0) a2))))
    (declare (type u64 base) (type u32 a2 w h))
    (setf (gfx-ref g color-target count) (if on 1 0) (gfx-ref g blend count) (if on 1 0)
          (gfx-ref g color-target 0 format) (if on (isa.pm4::lvp-target-format lvp 0) 0)
          (gfx-ref g attachment 0 address) (ash base 8)
          (gfx-ref g attachment 0 pitch) (* 4 w)
          (gfx-ref g pass width) (if on w 0) (gfx-ref g pass height) (if on h 0)
          ;; depth: gfx10's DB registers, TODO
          (gfx-ref g depth-target format) 0 (gfx-ref g depth-target stencil-format) 0
          (gfx-ref g depth-attachment address) 0 (gfx-ref g depth test) 0 (gfx-ref g depth write) 0
          (gfx-ref g stencil test) 0))
  nil)

(defun present-ps5-draw (lvp)
  "the draw LVP's registers and derived state say, through the presenter"
  (declare (type lvp lvp))
  (let ((p *present*))
    (when (= (pr-open p) 0) (return-from present-ps5-draw nil))
    (present-frame p)
    (let* ((g (lvp-gfx lvp)) (pg *present-gfx*) (a *present-arena*) (cb (pr-cb p))
           (count (lvp-draw-count lvp)) (ena (pm4-reg lvp +ps-input-ena+)) (textures 0) (cntl-hash 0))
      (declare (type u32 count ena textures) (type u64 cntl-hash))
      (when (= count 0) (return-from present-ps5-draw nil))
      (ps5-target lvp g)
      (let ((vw (gfx-ref g viewport 0 width)) (vh (gfx-ref g viewport 0 height)))
        (unless (and (> (abs vw) 0.5) (> (abs vh) 0.5) (< (abs vw) 32768.0) (< (abs vh) 32768.0))
          (return-from present-ps5-draw (ps5-skip p 6))))
      (when (or (= (ps5-walk lvp *gs-walk* +pgm-lo-es+ +user-data-gs+ +rsrc2-gs+ 1) 0)
                (= (ps5-walk lvp *ps-walk* +pgm-lo-ps+ +user-data-ps+ +rsrc2-ps+ 0) 0))
        (return-from present-ps5-draw (ps5-skip p 1)))
      (let* ((cntl (isel::gx-ps-cntl *xl*)) (h #xCBF29CE484222325))
        (declare (type u64 h))
        (dotimes (i 32)
          (setf (aref cntl i) (pm4-reg lvp (+ +ps-input-cntl-0+ i)))
          (setq h (present-mix h (aref cntl i))))
        (setq cntl-hash h))
      (setf (isel:gx-rect *xl*) 0)
      (let ((vs (ps5-module p *gs-walk* 0 0)) (fs (ps5-module p *ps-walk* ena cntl-hash)))
        (when (or (= vs 0) (= fs 0)) (return-from present-ps5-draw (ps5-skip p 2)))
        (when (= (ps5-data p) 0) (return-from present-ps5-draw (ps5-skip p 3)))
        (setq textures (ps5-prepare-textures p g *ps-walk*))
        (when (= (present-pass p g) 0) (return-from present-ps5-draw (ps5-skip p 4)))
        (present-copy-gfx pg g)
        (setf (gfx-ref pg primitive topology) (gfx-rewrite-topology (gfx-ref g primitive topology)))
        (dotimes (i 8)
          (setf (gfx-ref pg color-target i format) (present-surface-vk-format (gfx-ref g color-target i format))))
        (dotimes (i 4)
          (when (= (aref (pr-pass-color p) i) 0) (setf (gfx-ref pg color-target i format) 0)))
        (setf (gfx-ref pg program (gfx-code shade-stage vertex) identity) vs
              (gfx-ref pg program (gfx-code shade-stage fragment) identity) fs
              (gfx-ref pg viewport count) 1 (gfx-ref pg scissor count) 1 (gfx-ref pg multisample samples) 1
              (gfx-ref pg primitive restart) 0
              (gfx-ref pg depth-target format) 0 (gfx-ref pg depth test) 0 (gfx-ref pg depth write) 0
              (gfx-ref pg depth-target stencil-format) 0 (gfx-ref pg stencil test) 0)
        (let ((pipeline (present-pipeline p pg)))
          (when (= pipeline 0) (return-from present-ps5-draw (ps5-skip p 5)))
          (unless (= pipeline (pr-pipeline p))
            (vk-emit-bind-pipeline a cb pipeline)
            (setf (pr-pipeline p) pipeline)))
        (ps5-bind-textures p textures)
        (vk-emit-viewport a cb 0 (gfx-ref g viewport 0 x) (gfx-ref g viewport 0 y) (gfx-ref g viewport 0 width)
                          (gfx-ref g viewport 0 height)
                          (min 1.0 (max 0.0 (gfx-ref g viewport 0 min-depth))) (min 1.0 (max 0.0 (gfx-ref g viewport 0 max-depth))))
        (let* ((x (min (gfx-ref g scissor 0 x) (pr-pass-width p))) (y (min (gfx-ref g scissor 0 y) (pr-pass-height p))))
          (vk-emit-scissor a cb 0 x y (min (gfx-ref g scissor 0 width) (- (pr-pass-width p) x))
                           (min (gfx-ref g scissor 0 height) (- (pr-pass-height p) y))))
        (vk-emit-depth a cb 0 0 (gfx-ref g depth compare))
        (vk-emit-raster a cb (gfx-ref g raster cull-mode) (gfx-ref g raster front-face))
        (vk-emit-stencil-reference a cb 1 0)
        (vk-emit-stencil-reference a cb 2 0)
        (vk-emit-blend-constants a cb (bits-f32 (pm4-reg lvp #xA105)) (bits-f32 (pm4-reg lvp #xA106))
                                 (bits-f32 (pm4-reg lvp #xA107)) (bits-f32 (pm4-reg lvp #xA108)))
        (if (or (= (lvp-draw-index lvp) 1) (= (gfx-rewrite-indexed (gfx-ref g primitive topology)) 1))
            (let* ((at (present-align p)) (topo (gfx-ref g primitive topology)) (n (gfx-rewrite-count topo count)))
              (declare (type u32 at n) (type u8 topo))
              (when (= n 0) (return-from present-ps5-draw (ps5-skip p 6)))
              (when (> (+ at (* 4 n)) (pr-upload-size p)) (return-from present-ps5-draw (ps5-skip p 3)))
              (dotimes (h n)
                (let ((k (gfx-rewrite-source topo h count)))
                  (host-vkp-put32 (+ at (* 4 h)) (if (= (lvp-draw-index lvp) 1) (ps5-index lvp k) k))))
              (setf (pr-upload p) (+ at (* 4 n)))
              (vk-emit-index-buffer a cb (present-upload-buffer-of p at) (present-upload-local p at) (gfx-code index-type uint32))
              (vk-emit-draw-indexed a cb n 1 0 0 0))
            (vk-emit-draw a cb count 1 0 0))
        (vka-reset a)
        (setq *ps5-draws* (+ *ps5-draws* 1))
        (lib:say 3 "rdnavk: draw " (udec *ps5-draws*) " of " (udec count) " to " (hex (gfx-ref g attachment 0 address) 8)
                 " " (udec (gfx-ref g pass width)) "x" (udec (gfx-ref g pass height)))
        (setf (pr-draws p) (+ (pr-draws p) 1)))))
  nil)

(defun present-ps5-target-image (address)
  "the presenter's image of the colour target at ADDRESS (a buffer the GPU drew), 0 for none"
  (declare (type u64 address))
  (let ((p *present*))
    (when (= (pr-open p) 0) (return-from present-ps5-target-image 0))
    (dotimes (i (pr-target-count p))
      (when (= (aref (pr-target-address p) i) address)
        (return-from present-ps5-target-image (aref (pr-target-image p) i))))
    0))
