;;;; pm4vktx.lisp - the PS4's textures: a draw's T#/S# pairs as Vulkan images, views and samplers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The images a draw's programs sample (the walk's T#/S# pairs, src/isel/gcnspvt.lisp) are derived
;;;; into texture and sampler units of the abstract state (isa.pm4:gcn-derive-image: the fragment
;;;; stage's k-th image unit k, the vertex stage's 16 + k), then each unit becomes a view and a
;;;; sampler pushed as set 0 binding u, as the RSX's units are (src/isel/rsxvktx.lisp, whose cache
;;;; this one follows):
;;;;
;;;;   images    guest texture -> image, keyed by address and the shape (format, size, pitch, tile
;;;;             mode); checked against guest memory once per frame when used (a hash of its bytes:
;;;;             all of them up to 64 KiB, else 256 bytes of every 4 KiB) and uploaded again when it
;;;;             differs. A unit whose address is a colour target's samples the target's image
;;;;             (render to texture).
;;;;   upload    level 0: each block read where the tile mode puts it (isa.pm4:tile-offset, addrlib's
;;;;             layouts: the detiling), rows at once when linear; converted by the format's plan
;;;;             (src/isa/vk/format.lisp: copied, or repacked by code generated per format)
;;;;   views     per image, format and component mapping (the T#'s DST_SEL through the plan's
;;;;             mapping; the _SRGB sibling for an sRGB number format)
;;;;   samplers  per S# (and depth compare)

(in-package :pm4vk)

(defmacro ps4-textures () 256)
(defmacro ps4-views () 512)
(defmacro ps4-samplers () 64)

(defstruct (ps4-texcache (:conc-name ptc-))
  (address (make-array 256 :element-type 'u64 :initial-element 0) :type (simple-array u64 (256)))
  (key (make-array 256 :element-type 'u64 :initial-element 0) :type (simple-array u64 (256)))
  (hash (make-array 256 :element-type 'u64 :initial-element 0) :type (simple-array u64 (256)))
  (image (make-array 256 :element-type 'u32 :initial-element 0) :type (simple-array u32 (256)))
  (vkformat (make-array 256 :element-type 'u32 :initial-element 0) :type (simple-array u32 (256)))
  (checked (make-array 256 :element-type 'u32 :initial-element 0) :type (simple-array u32 (256)))
  (count 0 :type u32) (next 0 :type u32)
  (view-image (make-array 512 :element-type 'u32 :initial-element 0) :type (simple-array u32 (512)))
  (view-key (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (view-handle (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (view-count 0 :type u32) (view-next 0 :type u32)
  (sampler-key (make-array 64 :element-type 'u64 :initial-element 0) :type (simple-array u64 (64)))
  (sampler-handle (make-array 64 :element-type 'u64 :initial-element 0) :type (simple-array u64 (64)))
  (sampler-count 0 :type u32) (sampler-next 0 :type u32)
  (dummy 0 :type u32)
  ;; this draw's units
  (views (make-array 20 :element-type 'u64 :initial-element 0) :type (simple-array u64 (20)))
  (samplers (make-array 20 :element-type 'u64 :initial-element 0) :type (simple-array u64 (20)))
  (layouts (make-array 20 :element-type 'u32 :initial-element 0) :type (simple-array u32 (20)))
  (uploads 0 :type u32) (hits 0 :type u32) (rtt 0 :type u32) (full 0 :type u32) (failed 0 :type u32))

(declaim (type ps4-texcache *ps4-tc*))
(defparameter *ps4-tc* (make-ps4-texcache))

(defun ps4-textures-reset ()
  (let ((c *ps4-tc*))
    (setf (ptc-count c) 0 (ptc-next c) 0 (ptc-view-count c) 0 (ptc-view-next c) 0 (ptc-sampler-count c) 0
          (ptc-sampler-next c) 0 (ptc-dummy c) 0 (ptc-uploads c) 0 (ptc-hits c) 0 (ptc-rtt c) 0 (ptc-full c) 0
          (ptc-failed c) 0))
  nil)

(defun ps4-textures-close (p)
  "destroy the views and samplers (the device layer destroys the images)"
  (declare (type present p))
  (let ((c *ps4-tc*))
    (dotimes (i (ptc-view-count c))
      (unless (= (aref (ptc-view-handle c) i) 0) (vk-destroy-image-view (pr-device p) (aref (ptc-view-handle c) i))))
    (dotimes (i (ptc-sampler-count c))
      (vk-destroy-sampler (pr-device p) (aref (ptc-sampler-handle c) i))))
  (ps4-textures-reset))

;;; ---- images ----------------------------------------------------------------------------------------

(defun ps4-texture-key (g u)
  (declare (type gfx g) (type u8 u))
  (present-mix (present-mix (present-mix #xCBF29CE484222325 (gfx-ref g texture u format))
                            (logior (gfx-ref g texture u width) (ash (gfx-ref g texture u height) 16)
                                    (ash (gfx-ref g texture u depth) 32)))
               (logior (gfx-ref g texture u pitch) (ash (gfx-ref g texture u tile-mode) 16)
                       (ash (gfx-ref g texture u layout) 24))))

(defun ps4-texture-geometry (g u)
  "the level's blocks across (the pitch, aligned for its tile mode) x down -> blocks across in the
   low 32 bits, rows in the high"
  (declare (type gfx g) (type u8 u))
  (let* ((code (gfx-ref g texture u format)) (side (gcn-format-block-side code))
         (bits (* 8 (gcn-format-bytes code))) (mode (gfx-ref g texture u tile-mode))
         (pa (tile-pitch-align mode bits)) (ha (tile-height-align mode bits))
         (pitch (floor (+ (max (gfx-ref g texture u pitch) (gfx-ref g texture u width)) side -1) side))
         (rows (floor (+ (gfx-ref g texture u height) side -1) side)))
    (declare (type u32 code side bits mode pa ha pitch rows))
    (when (= (gfx-ref g texture u layout) (gfx-code texture-layout amd-tiled))
      (setq pitch (* pa (floor (+ pitch pa -1) pa)) rows (* ha (floor (+ rows ha -1) ha))))
    (logior pitch (ash rows 32))))

(defun ps4-texture-bytes (g u)
  (declare (type gfx g) (type u8 u))
  (let ((geo (ps4-texture-geometry g u)))
    (* (ldb (byte 32 0) geo) (ldb (byte 32 32) geo) (gfx-ref g texture u depth)
       (gcn-format-bytes (gfx-ref g texture u format)))))

(defun ps4-texture-hash (address bytes)
  "the content hash of BYTES of guest memory: all of it up to 64 KiB, else 256 bytes per 4 KiB"
  (declare (type u32 address bytes))
  (if (<= bytes #x10000)
      (host-mem-hash address bytes)
      (let ((h #xCBF29CE484222325))
        (declare (type u64 h))
        (loop for o of-type u32 from 0 below bytes by #x1000
              do (setq h (present-mix h (host-mem-hash (wrap 32 (+ address o)) (min 256 (- bytes o))))))
        (present-mix h bytes))))

;; one block converted by a repack plan: the guest's words little-endian
(defmacro ps4-guest-word (bytes offset)
  `(mem-read ,(* 8 bytes) (+ src ,offset) :le))
(defmacro ps4-host-word (bytes offset value)
  `(,(ecase bytes (1 'host-vkp-put8) (2 'host-vkp-put16) (4 'host-vkp-put32)) (+ dst ,offset) ,value))

(defun ps4-convert (code src dst n gbytes hbytes)
  "N blocks of format CODE from guest SRC (GBYTES apart) to upload DST (HBYTES apart)"
  (declare (type u32 code src dst n gbytes hbytes))
  (if (= (vk-format-transform code :texture) 1)
      (dotimes (k n)
        (let ((src (wrap 32 (+ src (* k gbytes)))) (dst (+ dst (* k hbytes))))
          (declare (type u32 src dst) (ignorable src dst))
          (vk-repack code :texture ps4-guest-word ps4-host-word)))
      (host-vkp-put-guest dst src (* n gbytes) 0))
  nil)

(defun ps4-upload (p g u image)
  "level 0 of unit U's texture into IMAGE, detiled -> 0, 1 when the upload buffer is full"
  (declare (type present p) (type gfx g) (type u8 u) (type u32 image))
  (let* ((code (gfx-ref g texture u format)) (side (gcn-format-block-side code))
         (gbytes (gcn-format-bytes code)) (hbytes (vk-format-host-bytes code :texture))
         (w (gfx-ref g texture u width)) (h (gfx-ref g texture u height)) (d (gfx-ref g texture u depth))
         (wb (floor (+ w side -1) side)) (hb (floor (+ h side -1) side))
         (geo (ps4-texture-geometry g u)) (pitch (ldb (byte 32 0) geo)) (rows (ldb (byte 32 32) geo))
         (mode (gfx-ref g texture u tile-mode)) (tiled (= (gfx-ref g texture u layout) (gfx-code texture-layout amd-tiled)))
         (base (wrap 32 (gfx-ref g texture u address)))
         (at (present-align p)) (size (* wb hb d hbytes)))
    (declare (type u32 code side gbytes hbytes w h d wb hb pitch rows mode base at size))
    (when (> (+ at size) (pr-upload-size p)) (return-from ps4-upload 1))
    (dotimes (z d)
      (let ((slice (wrap 32 (+ base (* z pitch rows gbytes)))))     ; thick modes: TODO
        (dotimes (y hb)
          (let ((row (+ at (* hbytes wb (+ y (* hb z))))))
            (if tiled
                (dotimes (x wb)
                  (ps4-convert code (wrap 32 (+ slice (tile-offset mode (* 8 gbytes) x y pitch rows)))
                               (+ row (* x hbytes)) 1 gbytes hbytes))
                (ps4-convert code (wrap 32 (+ slice (* y pitch gbytes))) row wb gbytes hbytes))))))
    (setf (pr-upload p) (+ at size))
    (host-vkp-texture-copy image 0 0 w h d at)
    (host-vkp-image-use image 1)
    (setf (ptc-uploads *ps4-tc*) (+ (ptc-uploads *ps4-tc*) 1))
    0))

(defun ps4-texture-image (p g u)
  "unit U's image, uploaded when new or changed -> its cache entry + 1, 0 when it cannot be made"
  (declare (type present p) (type gfx g) (type u8 u))
  (let* ((c *ps4-tc*) (address (gfx-ref g texture u address)) (key (ps4-texture-key g u))
         (frame (+ (pr-frames p) 1)) (bytes (ps4-texture-bytes g u)) (slot #xFFFFFFFF))
    (declare (type u32 slot))
    (dotimes (i (ptc-count c))
      (when (and (= (aref (ptc-address c) i) address) (= (aref (ptc-key c) i) key))
        (setq slot i)
        (return)))
    (if (/= slot #xFFFFFFFF)
        (progn
          (unless (= (aref (ptc-checked c) slot) frame)
            (setf (aref (ptc-checked c) slot) frame)
            (let ((hash (ps4-texture-hash (wrap 32 address) bytes)))
              (unless (= hash (aref (ptc-hash c) slot))
                (setf (aref (ptc-hash c) slot) hash)
                (present-end-pass p)
                (unless (= (ps4-upload p g u (aref (ptc-image c) slot)) 0)
                  (setf (aref (ptc-hash c) slot) 0 (ptc-full c) (+ (ptc-full c) 1))))))
          (setf (ptc-hits c) (+ (ptc-hits c) 1))
          (+ slot 1))
        (let* ((code (gfx-ref g texture u format)) (vk (vk-format-of code :texture))
               (flags (logior (if (= (gfx-ref g texture u kind) (gfx-code texture-kind d3)) 2 0)
                              (if (= (vk-srgb-format vk) 0) 0 4))))
          (when (= vk 0) (return-from ps4-texture-image 0))
          (if (< (ptc-count c) (ps4-textures))
              (setq slot (ptc-count c))
              (dotimes (k (ps4-textures))
                (let ((i (mod (+ (ptc-next c) k) (ps4-textures))))
                  (unless (= (aref (ptc-checked c) i) frame) (setq slot i) (return)))))
          (when (= slot #xFFFFFFFF) (return-from ps4-texture-image 0))
          (when (= slot (ptc-count c)) (setf (ptc-count c) (+ (ptc-count c) 1)))
          (setf (ptc-next c) (mod (+ slot 1) (ps4-textures)))
          (unless (= (aref (ptc-image c) slot) 0)
            (ps4-forget-views p (aref (ptc-image c) slot))
            (host-vkp-image-free (aref (ptc-image c) slot)))
          (let ((image (host-vkp-texture (gfx-ref g texture u width) (gfx-ref g texture u height)
                                         (gfx-ref g texture u depth) 1 1 vk flags)))
            (setf (aref (ptc-address c) slot) address (aref (ptc-key c) slot) key (aref (ptc-image c) slot) image
                  (aref (ptc-vkformat c) slot) vk (aref (ptc-checked c) slot) frame
                  (aref (ptc-hash c) slot) (ps4-texture-hash (wrap 32 address) bytes))
            (when (= image 0)
              (setf (aref (ptc-address c) slot) 0 (aref (ptc-key c) slot) 0)
              (return-from ps4-texture-image 0))
            (present-end-pass p)
            (unless (= (ps4-upload p g u image) 0)
              (setf (aref (ptc-hash c) slot) 0 (ptc-full c) (+ (ptc-full c) 1)))
            (+ slot 1))))))

;;; ---- views, samplers -------------------------------------------------------------------------------

(defun ps4-forget-views (p image)
  (declare (type present p) (type u32 image))
  (let ((c *ps4-tc*))
    (dotimes (i (ptc-view-count c))
      (when (= (aref (ptc-view-image c) i) image)
        (vk-destroy-image-view (pr-device p) (aref (ptc-view-handle c) i))
        (setf (aref (ptc-view-image c) i) 0 (aref (ptc-view-key c) i) 0 (aref (ptc-view-handle c) i) 0))))
  nil)

(defun ps4-view (p image format view-type swizzle aspect)
  "a view of IMAGE (level 0, layer 0), from the cache or made -> its handle, 0 on failure"
  (declare (type present p) (type u32 image format view-type swizzle aspect))
  (let ((c *ps4-tc*) (key (present-mix (logior format (ash view-type 32) (ash aspect 40)) swizzle)))
    (declare (type u64 key))
    (dotimes (i (ptc-view-count c))
      (when (and (= (aref (ptc-view-image c) i) image) (= (aref (ptc-view-key c) i) key))
        (return-from ps4-view (aref (ptc-view-handle c) i))))
    (let ((v (vk-emit-image-view *present-arena* (pr-device p) (host-vkp-image-handle image) format view-type
                                 swizzle aspect 1 1)))
      (vka-reset *present-arena*)
      (unless (= v 0)
        (let ((slot (if (< (ptc-view-count c) (ps4-views))
                        (prog1 (ptc-view-count c) (setf (ptc-view-count c) (+ (ptc-view-count c) 1)))
                        (prog1 (ptc-view-next c) (setf (ptc-view-next c) (mod (+ (ptc-view-next c) 1) (ps4-views)))))))
          (unless (= (aref (ptc-view-handle c) slot) 0)
            (vk-destroy-image-view (pr-device p) (aref (ptc-view-handle c) slot)))
          (setf (aref (ptc-view-image c) slot) image (aref (ptc-view-key c) slot) key (aref (ptc-view-handle c) slot) v)))
      v)))

(defun ps4-sampler (p g u key)
  "the VkSampler of sampler U (KEY: its S# and compare, hashed), from the cache or made"
  (declare (type present p) (type gfx g) (type u8 u) (type u64 key))
  (let ((c *ps4-tc*))
    (dotimes (i (ptc-sampler-count c))
      (when (= (aref (ptc-sampler-key c) i) key) (return-from ps4-sampler (aref (ptc-sampler-handle c) i))))
    (let ((s (vk-emit-sampler *present-arena* (pr-device p) g u)))
      (vka-reset *present-arena*)
      (unless (= s 0)
        (let ((slot (if (< (ptc-sampler-count c) (ps4-samplers))
                        (prog1 (ptc-sampler-count c) (setf (ptc-sampler-count c) (+ (ptc-sampler-count c) 1)))
                        (prog1 (ptc-sampler-next c)
                          (setf (ptc-sampler-next c) (mod (+ (ptc-sampler-next c) 1) (ps4-samplers)))))))
          ;; TODO: a replaced sampler may still be in use by the frame being recorded
          (setf (aref (ptc-sampler-key c) slot) key (aref (ptc-sampler-handle c) slot) s)))
      s)))

(defun ps4-swizzle-word (code g u rtt)
  "the view's component mapping of unit U: its swizzle over the format's channels, through the
   plan's mapping (a render target's channels as they are)"
  (declare (type u32 code) (type gfx g) (type u8 u) (type u1 rtt))
  (let ((w 0))
    (declare (type u32 w))
    (dotimes (o 4)
      (let* ((s (case o (0 (gfx-ref g texture u swizzle-r)) (1 (gfx-ref g texture u swizzle-g))
                  (2 (gfx-ref g texture u swizzle-b)) (otherwise (gfx-ref g texture u swizzle-a))))
             (v (if (or (< s (gfx-code component-swizzle r)) (= rtt 1))
                    s
                    (vk-texture-channel code (- s (gfx-code component-swizzle r))))))
        (setq w (logior w (ash v (* 8 o))))))
    w))

(defun ps4-depth-swizzle (w)
  "a mapping word W with every channel selected (R G B A) reading R: a depth view's one channel"
  (declare (type u32 w))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (o 4)
      (let ((v (ldb (byte 8 (* 8 o)) w)))
        (setq r (logior r (ash (if (>= v (gfx-code component-swizzle r)) (gfx-code component-swizzle r) v) (* 8 o))))))
    r))

(defun ps4-dummy (p)
  "a 1 x 1 image of (0, 0, 0, 0) for a unit that cannot be made -> its view"
  (declare (type present p))
  (let ((c *ps4-tc*) (format (vk-value VK_FORMAT_R8G8B8A8_UNORM)))
    (when (= (ptc-dummy c) 0)
      (let ((image (host-vkp-texture 1 1 1 1 1 format 0)) (at (present-align p)))
        (when (= image 0) (return-from ps4-dummy 0))
        (host-vkp-put32 at 0)
        (setf (pr-upload p) (+ at 4))
        (present-end-pass p)
        (host-vkp-texture-copy image 0 0 1 1 1 at)
        (host-vkp-image-use image 1)
        (setf (ptc-dummy c) image)))
    (ps4-view p (ptc-dummy c) format (vk-value VK_IMAGE_VIEW_TYPE_2D) #x06050403 (vk-value VK_IMAGE_ASPECT_COLOR_BIT))))

(defun ps4-prepare-unit (p g u key)
  "unit U's view, sampler and layout for this draw (uploads end the rendering)"
  (declare (type present p) (type gfx g) (type u8 u) (type u64 key))
  (let* ((c *ps4-tc*) (read-only (vk-value VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL))
         (target (if (= (gfx-ref g texture u enable) 1) (ps4-target-at p (gfx-ref g texture u address)) 0)))
    (setf (aref (ptc-layouts c) u) read-only)
    (cond ((= (gfx-ref g texture u enable) 0)
           (setf (ptc-failed c) (+ (ptc-failed c) 1) (aref (ptc-views c) u) (ps4-dummy p)))
          ((/= target 0)
           ;; render to texture: the target's image, whatever guest memory holds. A depth buffer sampled
           ;; (its Z surface's address in the T#): its depth aspect, every channel the T# selects reading
           ;; the depth, in DEPTH_STENCIL_READ_ONLY_OPTIMAL (as rsxvktx.lisp's depth units)
           (let* ((image (aref (pr-target-image p) (- target 1)))
                  (vk (present-surface-vk-format (aref (pr-target-format p) (- target 1))))
                  (depth (vk-depth-format-p vk)))
             (when (= (aref (pr-sampled p) image) 0)
               (present-end-pass p)
               (host-vkp-image-use image 1)
               (setf (aref (pr-sampled p) image) 1))
             (setf (ptc-rtt c) (+ (ptc-rtt c) 1)
                   (aref (ptc-views c) u) (ps4-view p image vk (vk-value VK_IMAGE_VIEW_TYPE_2D)
                                                    (if depth (ps4-depth-swizzle (ps4-swizzle-word 0 g u 1))
                                                        (ps4-swizzle-word 0 g u 1))
                                                    (if depth (vk-value VK_IMAGE_ASPECT_DEPTH_BIT)
                                                        (vk-value VK_IMAGE_ASPECT_COLOR_BIT))))
             (when depth
               (setf (aref (ptc-layouts c) u) (vk-value VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL)))))
          (t
           (let ((entry (ps4-texture-image p g u)))
             (if (= entry 0)
                 (setf (ptc-failed c) (+ (ptc-failed c) 1) (aref (ptc-views c) u) (ps4-dummy p))
                 (let* ((code (gfx-ref g texture u format)) (vk (aref (ptc-vkformat c) (- entry 1)))
                        (srgb (and (= (gfx-ref g texture u srgb) 7) (/= (vk-srgb-format vk) 0))))
                   (setf (aref (ptc-views c) u)
                         (ps4-view p (aref (ptc-image c) (- entry 1)) (if srgb (vk-srgb-format vk) vk)
                                   (if (= (gfx-ref g texture u kind) (gfx-code texture-kind d3))
                                       (vk-value VK_IMAGE_VIEW_TYPE_3D) (vk-value VK_IMAGE_VIEW_TYPE_2D))
                                   (ps4-swizzle-word code g u 0) (vk-value VK_IMAGE_ASPECT_COLOR_BIT))))))))
    (setf (aref (ptc-samplers c) u) (ps4-sampler p g u key))
    nil))

(defun ps4-target-at (p address)
  "the colour target image at guest ADDRESS -> its slot + 1, 0 for none"
  (declare (type present p) (type u64 address))
  (dotimes (i (pr-target-count p) 0)
    (when (= (aref (pr-target-address p) i) address) (return (+ i 1)))))

(defun ps4-prepare-textures (p g w first)
  "the walk W's images as units FIRST.. of G, prepared (before the rendering) -> the mask of units"
  (declare (type present p) (type gfx g) (type isel:gcn-walk w) (type u8 first))
  (let ((mask 0) (img (isel:gw-img w)))
    (declare (type u32 mask))
    (dotimes (k (min (isel:gw-nimg w) (if (= first 0) 16 4)))
      (let ((u (+ first k)) (key #xCBF29CE484222325))
        (declare (type u8 u) (type u64 key))
        (gcn-derive-image g u img (* 12 k) (aref (isel:gw-img-shadow w) k))
        (dotimes (i 4) (setq key (present-mix key (aref img (+ (* 12 k) 8 i)))))
        (setq key (present-mix key (aref (isel:gw-img-shadow w) k)))
        (ps4-prepare-unit p g u key)
        (setq mask (logior mask (ash 1 u)))))
    mask))

(defun ps4-bind-textures (p mask)
  "push the prepared units of MASK for the draw (after the pipeline)"
  (declare (type present p) (type u32 mask))
  (let ((c *ps4-tc*) (m mask))
    (declare (type u32 m))
    (unless (= m 0)
      (dotimes (u 20)
        (when (or (= (aref (ptc-views c) u) 0) (= (aref (ptc-samplers c) u) 0))
          (setq m (logand m (lognot (ash 1 u))))))
      ;; pushed (VK_KHR_push_descriptor) or, without it, a set of the frame's texture pool, as the
      ;; RSX's are (src/isel/rsxvktx.lisp present-bind-textures)
      (if (vk-extension "VK_KHR_push_descriptor")
          (vk-emit-push-textures *present-arena* (pr-cb p) (pr-layout p) 0 m (ptc-views c) (ptc-samplers c)
                                 (ptc-layouts c))
          (let ((writes (vk-texture-writes *present-arena* m (ptc-views c) (ptc-samplers c) (ptc-layouts c))))
            (declare (type (unsigned-byte 64) writes))
            (unless (= writes 0)
              (host-vkp-bind-textures (pr-cb p) (pr-layout p) (logcount m) writes))))
      (vka-reset *present-arena*)))
  nil)
