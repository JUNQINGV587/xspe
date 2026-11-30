;;;; frame.lisp - the presenter: each RSX clear, draw and flip as Vulkan commands, frames shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RSX calls RSX-EVENT after every clear, draw and flip (src/isa/rsx/state.lisp);
;;;; this file defines it again. While the presenter is open (PRESENT-OPEN):
;;;;
;;;;   frame    the first event after a flip begins a frame: the device layer
;;;;            hands out a command buffer (host-vkp-frame-begin)
;;;;   pass     the colour surfaces and the depth surface the RSX renders to
;;;;            are images, one per guest address, size and format (a cache);
;;;;            a clear or a draw for other images ends the rendering and
;;;;            begins it again (the planner's :pass :restart)
;;;;   clear    vkCmdClearAttachments in the rendering, clamped to it
;;;;   draw     the RSX state copied to a pipeline state: the placeholder
;;;;            shaders (shader.lisp), arrays 0 and 3, Vulkan's topology. A
;;;;            pipeline per key (a hash of every baked field the presenter
;;;;            does not leave to dynamic state) from a cache; the dynamic
;;;;            state (viewport, scissor, depth, cull, front face, stencil
;;;;            reference, blend constants) set before each draw; vertex and
;;;;            index data copied from guest memory into the upload buffer,
;;;;            swapped to little-endian per component, restart indices made
;;;;            all ones, quads split into triangles
;;;;   flip     the rendering ends and the frame shows the image of the
;;;;            display buffer the flip names (black if nothing rendered to it)
;;;;
;;;; What is skipped is counted (PR-SKIPPED): point lists (the shaders write
;;;; no point size), arrays the vertex input cannot take (CMP, 3 x 8 bits on
;;;; some devices), surfaces of an unknown format, a zero viewport, more
;;;; data than the upload buffer holds. Colour clears with a partial mask
;;;; clear every channel (TODO: a masked clear is a draw).

(in-package :lps3.present)

(defmacro present-targets () 32)
(defmacro present-pipelines () 64)

(defstruct (present (:conc-name pr-))
  (open 0 :type u1)
  (quit 0 :type u1)                     ; the window was asked to close
  (device 0 :type u64)
  (layout 0 :type u64)
  (vs 0 :type u64)
  (fs 0 :type u64)
  (upload-buffer 0 :type u64)
  (upload-size 0 :type u32)
  (upload 0 :type u32)                  ; the next free byte of the upload buffer in this frame
  (cb 0 :type u64)                      ; the frame's command buffer, 0 between frames
  ;; the rendering open in the frame
  (pass-open 0 :type u1)
  (pass-count 0 :type u8)
  (pass-color (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (pass-depth 0 :type u32)
  (pass-width 0 :type u32)
  (pass-height 0 :type u32)
  (want-color (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  ;; render targets: guest surface -> image
  (target-address (make-array 32 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (32)))
  (target-width (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (32)))
  (target-height (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (32)))
  (target-format (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (32)))
  (target-image (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (32)))
  (target-count 0 :type u32)
  (target-next 0 :type u32)             ; the slot to replace when the cache is full
  ;; pipelines: key -> handle
  (pipe-key (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (64)))
  (pipe-handle (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (64)))
  (pipe-count 0 :type u32)
  (pipe-next 0 :type u32)
  (pipeline 0 :type u64)                ; bound in this frame
  ;; counters
  (frames 0 :type u32)
  (draws 0 :type u32)
  (clears 0 :type u32)
  (skipped 0 :type u32))

(declaim (type present *present*) (type vk-arena *present-arena*) (type gfx *present-gfx*))
(defvar *present* (make-present))
(defvar *present-arena* (make-vk-arena))
(defvar *present-gfx* (make-gfx))       ; scratch: the state a rendering or a pipeline is made from

;;; ---- the states the presenter leaves dynamic, and the pipeline key -------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *present-dynamic-states*
    '("VK_DYNAMIC_STATE_VIEWPORT" "VK_DYNAMIC_STATE_SCISSOR" "VK_DYNAMIC_STATE_CULL_MODE"
      "VK_DYNAMIC_STATE_FRONT_FACE" "VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE" "VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE"
      "VK_DYNAMIC_STATE_DEPTH_COMPARE_OP" "VK_DYNAMIC_STATE_STENCIL_REFERENCE" "VK_DYNAMIC_STATE_BLEND_CONSTANTS"))

  (defun present-dynamic-mask ()
    (reduce #'logior (mapcar (lambda (d) (ash 1 (lps3.vk::vk-dynamic-bit d))) *present-dynamic-states*)))

  (defun present-key-fields ()
    "the baked fields no dynamic state of the presenter's covers: what a pipeline is made of"
    (remove-if (lambda (f) (/= 0 (logand (present-dynamic-mask) (lps3.vk::vk-field-dynamic-mask f))))
               (lps3.vk::gfx-baked-fields))))

(defmacro present-dynamic () (present-dynamic-mask))

(defun present-mix (h v)
  "FNV-1a over 64-bit values"
  (declare (type (unsigned-byte 64) h v))
  (wrap 64 (* (logxor h v) #x100000001B3)))

(defmacro define-present-pipeline-key ()
  (flet ((value (f form) (if (eq (gfx-lisp-type (gff-type f)) 'single-float) `(f32-bits ,form) form)))
    `(defun present-pipeline-key (gfx)
       "the hash of the fields of GFX a pipeline bakes, the dynamic ones left out"
       (declare (type gfx gfx))
       (let ((h #xCBF29CE484222325))
         (declare (type (unsigned-byte 64) h))
         ,@(mapcar (lambda (f)
                     (let ((acc (gfx-sym 'gfx (gff-slot f))))
                       (if (and (gff-index f) (not (gff-count f)))
                           `(dotimes (i ,(gff-index f))
                              (setq h (present-mix h ,(value f `(aref (,acc gfx) i)))))
                           `(setq h (present-mix h ,(value f `(,acc gfx)))))))
                   (present-key-fields))
         h))))
(define-present-pipeline-key)

(defmacro define-present-copy-gfx ()
  `(defun present-copy-gfx (to from)
     "every field of FROM into TO"
     (declare (type gfx to from))
     ,@(mapcar (lambda (f)
                 (let ((acc (gfx-sym 'gfx (gff-slot f))))
                   (if (and (gff-index f) (not (gff-count f)))
                       `(dotimes (i ,(gff-index f)) (setf (aref (,acc to) i) (aref (,acc from) i)))
                       `(setf (,acc to) (,acc from)))))
               *gfx-fields*)
     nil))
(define-present-copy-gfx)

;;; ---- opening and closing -------------------------------------------------------------------------

(defun present-reset (p)
  (declare (type present p))
  (setf (pr-open p) 0 (pr-quit p) 0 (pr-cb p) 0 (pr-upload p) 0 (pr-pass-open p) 0 (pr-pass-count p) 0
        (pr-pass-depth p) 0 (pr-pass-width p) 0 (pr-pass-height p) 0 (pr-target-count p) 0
        (pr-target-next p) 0 (pr-pipe-count p) 0 (pr-pipe-next p) 0 (pr-pipeline p) 0 (pr-frames p) 0
        (pr-draws p) 0 (pr-clears p) 0 (pr-skipped p) 0)
  (dotimes (i 4) (setf (aref (pr-pass-color p) i) 0))
  nil)

(defun present-open (width height mode)
  "Open the device and a WIDTH x HEIGHT window (MODE 1), an offscreen image
   (2), or whichever the platform has (0) -> 0, or a negative error. From
   then on RSX events are presented."
  (declare (type u32 width height mode))
  (let ((p *present*) (a *present-arena*))
    (when (= (pr-open p) 1)
      (return-from present-open 0))
    (present-reset p)
    (let ((r (host-vkp-open width height mode)))
      (unless (= r 0)
        (return-from present-open r)))
    (vka-init a)
    (setf (pr-device p) (host-vkp-device)
          (pr-layout p) (host-vkp-pipeline-layout)
          (pr-upload-buffer p) (host-vkp-upload-buffer)
          (pr-upload-size p) (host-vkp-upload-size))
    (setf (pr-vs p) (present-shader-module a (pr-device p) 0))
    (vka-reset a)
    (setf (pr-fs p) (present-shader-module a (pr-device p) 1))
    (vka-reset a)
    (when (or (= (pr-vs p) 0) (= (pr-fs p) 0))
      (host-vkp-close)
      (return-from present-open -3))
    (setf (pr-open p) 1)
    0))

(defun present-close ()
  "End the frame being recorded and close the device"
  (let ((p *present*))
    (when (= (pr-open p) 1)
      (present-end-pass p)
      (unless (= (pr-cb p) 0)
        (host-vkp-frame-end 0))
      (dotimes (i (pr-pipe-count p))
        (host-vk-destroy-pipeline (pr-device p) (aref (pr-pipe-handle p) i) 0))
      (host-vk-destroy-shader-module (pr-device p) (pr-vs p) 0)
      (host-vk-destroy-shader-module (pr-device p) (pr-fs p) 0)
      (host-vkp-close)
      (setf (pr-open p) 0 (pr-cb p) 0))
    nil))

(defun present-poll ()
  "1 once the window was asked to close"
  (pr-quit *present*))

;;; ---- frames, images, renderings ------------------------------------------------------------------

(defun present-frame (p)
  "begin a frame unless one is being recorded"
  (declare (type present p))
  (when (= (pr-cb p) 0)
    (setf (pr-cb p) (host-vkp-frame-begin)
          (pr-upload p) 0 (pr-pipeline p) 0 (pr-pass-open p) 0))
  nil)

(defun present-end-pass (p)
  (declare (type present p))
  (when (= (pr-pass-open p) 1)
    (vk-emit-end-rendering *present-arena* (pr-cb p))
    (host-vkp-pass-barrier)
    (setf (pr-pass-open p) 0))
  nil)

(defun present-depth-format-p (format)
  (declare (type u32 format))
  (or (= format (vk-value VK_FORMAT_D16_UNORM)) (= format (vk-value VK_FORMAT_D24_UNORM_S8_UINT))
      (= format (vk-value VK_FORMAT_D32_SFLOAT)) (= format (vk-value VK_FORMAT_D32_SFLOAT_S8_UINT))))

(defun present-target (p address width height format)
  "the image of the surface at ADDRESS -> its number, 0 when it cannot be made"
  (declare (type present p) (type u64 address) (type u32 width height format))
  (dotimes (i (pr-target-count p))
    (when (and (= (aref (pr-target-address p) i) address) (= (aref (pr-target-format p) i) format)
               (= (aref (pr-target-width p) i) width) (= (aref (pr-target-height p) i) height))
      (return-from present-target (aref (pr-target-image p) i))))
  (let ((image (host-vkp-image width height format)))
    (unless (= image 0)
      (let ((slot (if (< (pr-target-count p) (present-targets))
                      (prog1 (pr-target-count p) (setf (pr-target-count p) (+ (pr-target-count p) 1)))
                      (prog1 (pr-target-next p)
                        (setf (pr-target-next p) (mod (+ (pr-target-next p) 1) (present-targets)))))))
        (setf (aref (pr-target-address p) slot) address (aref (pr-target-format p) slot) format
              (aref (pr-target-width p) slot) width (aref (pr-target-height p) slot) height
              (aref (pr-target-image p) slot) image)))
    image))

(defun present-pass (p rsx)
  "the rendering to the RSX's current surfaces, open -> 1, or 0 when there is nothing to render to"
  (declare (type present p) (type rsx rsx))
  (let* ((g (rsx-gfx rsx)) (pg *present-gfx*) (want (pr-want-color p))
         (n (min 4 (gfx-ref g color-target count)))
         (w (gfx-ref g pass width)) (h (gfx-ref g pass height))
         (depth 0) (any 0) (same 1))
    (declare (type u32 depth) (type u1 any same))
    (when (or (= w 0) (= h 0))
      (return-from present-pass 0))
    (dotimes (i 4)
      (setf (aref want i) 0)
      (when (< i n)
        (let ((address (gfx-ref g attachment i address)) (format (gfx-ref g color-target i format)))
          (unless (or (= address 0) (= format 0))
            (setf (aref want i) (present-target p address w h format))
            (unless (= (aref want i) 0) (setq any 1))))))
    (unless (or (= (gfx-ref g depth-attachment address) 0) (= (gfx-ref g depth-target format) 0))
      (setq depth (present-target p (gfx-ref g depth-attachment address) w h (gfx-ref g depth-target format)))
      (unless (= depth 0) (setq any 1)))
    (when (= any 0)
      (return-from present-pass 0))
    (unless (and (= (pr-pass-open p) 1) (= (pr-pass-count p) n) (= (pr-pass-depth p) depth)
                 (= (pr-pass-width p) w) (= (pr-pass-height p) h))
      (setq same 0))
    (dotimes (i 4)
      (unless (= (aref want i) (aref (pr-pass-color p) i)) (setq same 0)))
    (when (= same 0)
      (present-end-pass p)
      (setf (gfx-ref pg color-target count) n
            (gfx-ref pg depth-attachment view) (host-vkp-image-view depth)
            (gfx-ref pg depth-target format) (if (= depth 0) 0 (gfx-ref g depth-target format))
            (gfx-ref pg depth-target stencil-format) (if (= depth 0) 0 (gfx-ref g depth-target stencil-format))
            (gfx-ref pg pass x) 0 (gfx-ref pg pass y) 0 (gfx-ref pg pass width) w (gfx-ref pg pass height) h
            (gfx-ref pg pass layers) 1)
      (dotimes (i 4)
        (setf (gfx-ref pg attachment i view) (host-vkp-image-view (aref want i))
              (aref (pr-pass-color p) i) (aref want i)))
      (let ((gfx pg))
        (vk-emit-begin-rendering *present-arena* (pr-cb p) gfx 0))
      (vka-reset *present-arena*)
      (setf (pr-pass-open p) 1 (pr-pass-count p) n (pr-pass-depth p) depth
            (pr-pass-width p) w (pr-pass-height p) h))
    1))

;;; ---- clears --------------------------------------------------------------------------------------

(defun present-clear (p rsx)
  (declare (type present p) (type rsx rsx))
  (present-frame p)
  (let* ((g (rsx-gfx rsx)) (pg *present-gfx*)
         (aspects (gfx-ref g clear aspects)) (att (gfx-ref g clear attachment)))
    (when (= (present-pass p rsx) 0)
      (setf (pr-skipped p) (+ (pr-skipped p) 1))
      (return-from present-clear nil))
    ;; what the rendering has: the colour attachment, depth, stencil
    (if (logbitp 0 aspects)
        (when (or (>= att 4) (= (aref (pr-pass-color p) att) 0)) (setq aspects 0))
        (progn
          (when (= (pr-pass-depth p) 0) (setq aspects 0))
          (when (= (gfx-ref pg depth-target stencil-format) 0) (setq aspects (logand aspects 2)))))
    (let* ((x (min (max (gfx-ref g clear x) 0) (pr-pass-width p)))
           (y (min (max (gfx-ref g clear y) 0) (pr-pass-height p)))
           (w (min (gfx-ref g clear width) (- (pr-pass-width p) x)))
           (h (min (gfx-ref g clear height) (- (pr-pass-height p) y))))
      (if (or (= aspects 0) (= w 0) (= h 0))
          (setf (pr-skipped p) (+ (pr-skipped p) 1))
          (progn
            (gfx-clear pg aspects att (gfx-ref g clear r) (gfx-ref g clear g) (gfx-ref g clear b) (gfx-ref g clear a)
                       (gfx-ref g clear depth) (gfx-ref g clear stencil) x y w h)
            (let ((gfx pg))
              (vk-emit-clear *present-arena* (pr-cb p) gfx))
            (vka-reset *present-arena*)
            (setf (pr-clears p) (+ (pr-clears p) 1))))))
  nil)

;;; ---- draws ---------------------------------------------------------------------------------------

(defun present-topology (topology)
  "the Vulkan topology (a canonical code) a draw of TOPOLOGY becomes; #xFF: not drawn"
  (declare (type u8 topology))
  (cond ((= topology (gfx-code topology point-list)) #xFF)           ; the shaders write no point size
        ((= topology (gfx-code topology quad-list)) (gfx-code topology triangle-list))
        ((= topology (gfx-code topology quad-strip)) (gfx-code topology triangle-strip))
        ((= topology (gfx-code topology polygon)) (gfx-code topology triangle-fan))
        ((= topology (gfx-code topology line-loop)) (gfx-code topology line-strip)) ; TODO: the closing line
        ((> topology (gfx-code topology triangle-fan)) #xFF)
        (t topology)))

(defun present-align (p)
  (declare (type present p))
  (setf (pr-upload p) (logand (+ (pr-upload p) 15) (lognot 15)))
  (pr-upload p))

(defun present-guest-index (rsx k)
  "index K of the RSX's index array (big-endian u16 or u32), with the restart index as #xFFFFFFFF"
  (declare (type rsx rsx) (type u32 k))
  (let* ((g (rsx-gfx rsx))
         (wide (= (gfx-ref g index type) (gfx-code index-type uint32)))
         (at (wrap 32 (+ (gfx-ref g index address) (* (if wide 4 2) k))))
         (i (if wide (mem-read 32 at) (mem-read 16 at))))
    (if (and (= (gfx-ref g primitive restart) 1)
             (= i (logand (gfx-ref g primitive restart-index) (if wide #xFFFFFFFF #xFFFF))))
        #xFFFFFFFF
        i)))

(defun present-upload-indices (p rsx count first quads)
  "the draw's COUNT indices from FIRST in guest memory into the upload buffer
   as u32, the restart index as all ones, quads as two triangles -> the
   largest index, or #xFFFFFFFF when there is no room"
  (declare (type present p) (type rsx rsx) (type u32 count first) (type u1 quads))
  (let* ((n (if (= quads 1) (* 6 (floor count 4)) count))
         (at (present-align p))
         (largest 0))
    (declare (type u32 largest))
    (when (> (+ at (* 4 n)) (pr-upload-size p))
      (return-from present-upload-indices #xFFFFFFFF))
    (dotimes (k count)
      (let ((i (present-guest-index rsx (+ first k))))
        (unless (= i #xFFFFFFFF)
          (setq largest (max largest i)))
        (if (= quads 1)
            ;; quad q (vertices a b c d) is triangles a b c and a c d
            (let ((o (+ at (* 24 (floor k 4)))))
              (when (< k (* 4 (floor count 4)))
                (case (mod k 4)
                  (0 (host-vkp-put32 o i) (host-vkp-put32 (+ o 12) i))
                  (1 (host-vkp-put32 (+ o 4) i))
                  (2 (host-vkp-put32 (+ o 8) i) (host-vkp-put32 (+ o 16) i))
                  (otherwise (host-vkp-put32 (+ o 20) i)))))
            (host-vkp-put32 (+ at (* 4 k)) i))))
    (setf (pr-upload p) (+ at (* 4 n)))
    largest))

(defun present-quad-indices (p count first)
  "indices that draw COUNT vertices from FIRST as quads, two triangles each -> 0, or 1 when there is no room"
  (declare (type present p) (type u32 count first))
  (let ((at (present-align p)) (quads (floor count 4)))
    (when (> (+ at (* 24 quads)) (pr-upload-size p))
      (return-from present-quad-indices 1))
    (dotimes (q quads)
      (let ((v (+ first (* 4 q))) (o (+ at (* 24 q))))
        (host-vkp-put32 o v) (host-vkp-put32 (+ o 4) (+ v 1)) (host-vkp-put32 (+ o 8) (+ v 2))
        (host-vkp-put32 (+ o 12) v) (host-vkp-put32 (+ o 16) (+ v 2)) (host-vkp-put32 (+ o 20) (+ v 3))))
    (setf (pr-upload p) (+ at (* 24 quads)))
    0))

(defun present-upload-array (p rsx i last)
  "vertices 0..LAST of RSX array I, little-endian per component, into the
   upload buffer -> the offset, or #xFFFFFFFF when there is no room"
  (declare (type present p) (type rsx rsx) (type u8 i) (type u32 last))
  (let* ((g (rsx-gfx rsx))
         (address (gfx-ref g vertex-buffer i address))
         (stride (gfx-ref g vertex-binding i stride))
         (unit (rsx-vertex-component-bytes rsx i))
         (element (rsx-vertex-element-bytes rsx i))
         (units (if (= unit 0) 0 (floor element unit)))
         (vertices (if (= stride 0) 1 (+ last 1)))
         (at (present-align p)))
    (when (or (= unit 0) (> (+ at (* vertices (max stride element))) (pr-upload-size p)))
      (return-from present-upload-array #xFFFFFFFF))
    (dotimes (v vertices)
      (dotimes (k units)
        (let ((from (wrap 32 (+ address (* v stride) (* k unit)))) (to (+ at (* v stride) (* k unit))))
          (case unit
            (1 (host-vkp-put8 to (mem-read 8 from)))
            (2 (host-vkp-put16 to (mem-read 16 from)))
            (otherwise (host-vkp-put32 to (mem-read 32 from)))))))
    (setf (pr-upload p) (+ at (* vertices (max stride element))))
    at))

(defun present-white (p)
  "a vec4 of ones in the upload buffer -> its offset (array 3 when the RSX has none)"
  (declare (type present p))
  (let ((at (present-align p)))
    (dotimes (k 4) (host-vkp-put32 (+ at (* 4 k)) #x3F800000))
    (setf (pr-upload p) (+ at 16))
    at))

(defun present-pipeline (p gfx)
  "the pipeline of state GFX, from the cache or made -> its handle, 0 on failure"
  (declare (type present p) (type gfx gfx))
  (let ((key (present-pipeline-key gfx)))
    (dotimes (i (pr-pipe-count p))
      (when (= (aref (pr-pipe-key p) i) key)
        (return-from present-pipeline (aref (pr-pipe-handle p) i))))
    (let ((handle (vk-emit-graphics-pipeline *present-arena* (pr-device p) (pr-layout p) gfx (present-dynamic))))
      (vka-reset *present-arena*)
      (unless (= handle 0)
        (let ((slot (if (< (pr-pipe-count p) (present-pipelines))
                        (prog1 (pr-pipe-count p) (setf (pr-pipe-count p) (+ (pr-pipe-count p) 1)))
                        (prog1 (pr-pipe-next p)
                          (setf (pr-pipe-next p) (mod (+ (pr-pipe-next p) 1) (present-pipelines)))))))
          (setf (aref (pr-pipe-key p) slot) key (aref (pr-pipe-handle p) slot) handle)))
      handle)))

(defun present-skip (p)
  (declare (type present p))
  (setf (pr-skipped p) (+ (pr-skipped p) 1))
  nil)

(defun present-draw (p rsx)
  (declare (type present p) (type rsx rsx))
  (present-frame p)
  (let* ((g (rsx-gfx rsx)) (pg *present-gfx*) (a *present-arena*) (cb (pr-cb p))
         (topology (present-topology (gfx-ref g primitive topology)))
         (quads (if (= (gfx-ref g primitive topology) (gfx-code topology quad-list)) 1 0))
         (indexed (= (gfx-ref g draw kind) (gfx-code draw-kind indexed)))
         (count (gfx-ref g draw count)) (first (gfx-ref g draw first))
         (vertex-offset (max 0 (gfx-ref g draw vertex-offset)))
         (last 0) (indices 0) (index-count count))
    (declare (type u32 last indices index-count))
    (when (or (= topology #xFF) (= count 0) (= (present-pass p rsx) 0)
              (= (gfx-ref g vertex-attribute 0 enable) 0) (= (gfx-ref g vertex-attribute 0 format) 0)
              (and (= (gfx-ref g vertex-attribute 3 enable) 1) (= (gfx-ref g vertex-attribute 3 format) 0))
              (<= (gfx-ref g viewport 0 width) 0.0) (= (gfx-ref g viewport 0 height) 0.0)
              (= (gfx-ref g scissor 0 width) 0) (= (gfx-ref g scissor 0 height) 0))
      (return-from present-draw (present-skip p)))
    ;; indices: the guest's, converted; or quads' made up
    (cond (indexed
           (setq indices (present-align p))
           (let ((largest (present-upload-indices p rsx count first quads)))
             (when (= largest #xFFFFFFFF)
               (return-from present-draw (present-skip p)))
             (setq last (+ largest vertex-offset)
                   index-count (if (= quads 1) (* 6 (floor count 4)) count))))
          ((= quads 1)
           (setq indices (present-align p) index-count (* 6 (floor count 4)) last (+ first count -1))
           (unless (= (present-quad-indices p count first) 0)
             (return-from present-draw (present-skip p))))
          (t (setq last (+ first count -1))))
    ;; vertex arrays 0 and 3
    (let ((position (present-upload-array p rsx 0 last))
          (color (if (= (gfx-ref g vertex-attribute 3 enable) 1)
                     (present-upload-array p rsx 3 last)
                     (present-white p))))
      (when (or (= position #xFFFFFFFF) (= color #xFFFFFFFF))
        (return-from present-draw (present-skip p)))
      ;; the pipeline state: the RSX's, with the placeholder shaders and their inputs
      (present-copy-gfx pg g)
      (setf (gfx-ref pg program vertex) (pr-vs p) (gfx-ref pg program fragment) (pr-fs p)
            (gfx-ref pg viewport count) 1 (gfx-ref pg scissor count) 1
            (gfx-ref pg primitive topology) topology
            (gfx-ref pg multisample samples) 1
            (gfx-ref pg vertex-binding count) 4)
      (when (or (= topology (gfx-code topology triangle-list)) (= topology (gfx-code topology line-list)))
        (setf (gfx-ref pg primitive restart) 0))          ; lists restart only with a feature
      (dotimes (l 16)
        (unless (or (= l 0) (= l 3))
          (setf (gfx-ref pg vertex-attribute l enable) 0)))
      (dotimes (b 4)
        (setf (gfx-ref pg vertex-binding b input-rate) (gfx-code input-rate vertex)
              (gfx-ref pg vertex-binding b divisor) 1))
      (setf (gfx-ref pg vertex-attribute 0 binding) 0 (gfx-ref pg vertex-attribute 0 offset) 0
            (gfx-ref pg vertex-attribute 3 enable) 1 (gfx-ref pg vertex-attribute 3 binding) 3
            (gfx-ref pg vertex-attribute 3 offset) 0)
      (when (= (gfx-ref g vertex-attribute 3 enable) 0)
        (setf (gfx-ref pg vertex-attribute 3 format) (vk-value VK_FORMAT_R32G32B32A32_SFLOAT)
              (gfx-ref pg vertex-binding 3 stride) 0))
      (dotimes (i 4)
        (when (= (aref (pr-pass-color p) i) 0)
          (setf (gfx-ref pg color-target i format) 0)))
      (when (= (pr-pass-depth p) 0)
        (setf (gfx-ref pg depth-target format) 0 (gfx-ref pg depth-target stencil-format) 0
              (gfx-ref pg depth test) 0 (gfx-ref pg depth write) 0 (gfx-ref pg stencil test) 0))
      (let ((pipeline (present-pipeline p pg)))
        (when (= pipeline 0)
          (return-from present-draw (present-skip p)))
        (unless (= pipeline (pr-pipeline p))
          (vk-emit-bind-pipeline a cb pipeline)
          (setf (pr-pipeline p) pipeline)))
      ;; the dynamic state, from the RSX's
      (vk-emit-viewport a cb 0 (gfx-ref g viewport 0 x) (gfx-ref g viewport 0 y) (gfx-ref g viewport 0 width)
                        (gfx-ref g viewport 0 height) (gfx-ref g viewport 0 min-depth)
                        (gfx-ref g viewport 0 max-depth))
      (let* ((x (min (max (gfx-ref g scissor 0 x) 0) (pr-pass-width p)))
             (y (min (max (gfx-ref g scissor 0 y) 0) (pr-pass-height p))))
        (vk-emit-scissor a cb 0 x y (min (gfx-ref g scissor 0 width) (- (pr-pass-width p) x))
                         (min (gfx-ref g scissor 0 height) (- (pr-pass-height p) y))))
      (vk-emit-depth a cb (gfx-ref pg depth test) (gfx-ref pg depth write) (gfx-ref g depth compare))
      (vk-emit-raster a cb (gfx-ref g raster cull-mode) (gfx-ref g raster front-face))
      (vk-emit-stencil-reference a cb 3 (gfx-ref g stencil-face 0 reference))
      (vk-emit-blend-constants a cb (gfx-ref g blend-constant r) (gfx-ref g blend-constant g)
                               (gfx-ref g blend-constant b) (gfx-ref g blend-constant a))
      (vk-emit-vertex-buffer a cb 0 (pr-upload-buffer p) position)
      (vk-emit-vertex-buffer a cb 3 (pr-upload-buffer p) color)
      (if (or indexed (= quads 1))
          (progn
            (vk-emit-index-buffer a cb (pr-upload-buffer p) indices (gfx-code index-type uint32))
            (vk-emit-draw-indexed a cb index-count 1 0 (if indexed vertex-offset 0) 0))
          (vk-emit-draw a cb count 1 first 0))
      (vka-reset a)
      (setf (pr-draws p) (+ (pr-draws p) 1))))
  nil)

;;; ---- flips ---------------------------------------------------------------------------------------

(defun present-display-image (p rsx)
  "the image the display buffer of the last flip is: a colour target at its address, 0 for none"
  (declare (type present p) (type rsx rsx))
  (let* ((b (ldb (byte 3 0) (rsx-flip-buffer rsx)))
         (address (wrap 32 (+ (rsx-local-base rsx) (aref (rsx-display-offset rsx) b))))
         (found 0))
    (declare (type u32 found))
    (dotimes (i (pr-target-count p))
      (when (and (= (aref (pr-target-address p) i) address)
                 (not (present-depth-format-p (aref (pr-target-format p) i))))
        (setq found (aref (pr-target-image p) i))
        (when (and (= (aref (pr-target-width p) i) (aref (rsx-display-width rsx) b))
                   (= (aref (pr-target-height p) i) (aref (rsx-display-height rsx) b)))
          (return))))
    found))

(defun present-flip (p rsx)
  (declare (type present p) (type rsx rsx))
  (present-frame p)
  (present-end-pass p)
  (host-vkp-frame-end (present-display-image p rsx))
  (setf (pr-cb p) 0 (pr-pipeline p) 0 (pr-frames p) (+ (pr-frames p) 1))
  (when (= (host-vkp-poll) 1)
    (setf (pr-quit p) 1))
  nil)

;;; ---- the RSX's event sink ------------------------------------------------------------------------

(defun rsx-event (rsx kind)
  "the RSX's events while the presenter is open: clears and draws are
   recorded into the frame, a flip shows it"
  (declare (type rsx rsx) (type u8 kind))
  (let ((p *present*))
    (when (= (pr-open p) 1)
      (cond ((= kind +rsx-event-clear+) (present-clear p rsx))
            ((= kind +rsx-event-draw+) (present-draw p rsx))
            ((= kind +rsx-event-flip+) (present-flip p rsx)))))
  nil)
