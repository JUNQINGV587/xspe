;;;; dlss.lisp - the Switch 2's DLSS: the network builder, the network and the parameters of an evaluation.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; After ScarletNX's src/nx/gpu/nvn/nvn_dlss.c, nvn_dlss_sizes.h and nvn_obj.h ([SCARLETNX]).
;;;;
;;;; The builder (0xc0 bytes), the parameters (0xc8 bytes) and the network
;;;; (0x258 bytes) keep their fields at the offsets of the game's driver, as
;;;; its setters and getters do. No network runs: an evaluation is said once
;;;; (cmdwork.lisp), and Initialize says once that no network runs.
;;;;
;;;; The render sizes that GetOptimalSettings, Initialize and Resize give
;;;; follow the driver's rule for an output size and a method: method 1
;;;; renders at a third of the output, method 2 at the output's size, and
;;;; another method at 0.58 of it (a single precision product, rounded to
;;;; nearest, halves away from zero). A scale from a half up to 1 may vary
;;;; between a half of the output (0.99 at 1) and all of it. A smaller scale
;;;; is fixed. Each size is 1 or more. ScarletNX's internal resolution setting
;;;; is not here, so the optimal size is always the driver's.

(in-package :sys.nx.nvn)

;; NVNdlssNetworkBuilder (0xc0)
(defconstant +dnb-device+ #x00)
(defconstant +dnb-pool+ #x08)               ; SetTextureIDs's pool
(defconstant +dnb-memory+ #x10)
(defconstant +dnb-memory-size+ #x18)
(defconstant +dnb-flags+ #x20)              ; i32
(defconstant +dnb-method+ #x24)             ; i32
(defconstant +dnb-preset+ #x28)             ; i32
(defconstant +dnb-width+ #x2C)              ; i32, the output size
(defconstant +dnb-height+ #x30)             ; i32
(defconstant +dnb-max-entries+ #x34)        ; i32
(defconstant +dnb-ids+ #x38)                ; SetTextureIDs's 128 bytes
(defconstant +dnb-bytes+ #xC0)
;; NVNdlssParameters (0xc8)
(defconstant +dp-input+ #x00)               ; each texture {texture, view}, 16 bytes
(defconstant +dp-output+ #x10)
(defconstant +dp-motion+ #x20)
(defconstant +dp-depth+ #x30)
(defconstant +dp-bias+ #x40)
(defconstant +dp-jitter+ #x50)              ; two floats
(defconstant +dp-motion-scale+ #x58)        ; two floats
(defconstant +dp-pre-exposure+ #x60)        ; a float
(defconstant +dp-exposure+ #x68)
(defconstant +dp-history-reset+ #x78)       ; a byte
(defconstant +dp-evaluation-index+ #x7C)    ; i32
(defconstant +dp-input-size+ #x80)          ; two i32
(defconstant +dp-base+ #x88)                ; five pairs of i32: input, depth, motion, bias, output
(defconstant +dp-overlay+ #xB0)             ; four i32: debug layer, full screen, show NaNs, jitter debug
(defconstant +dp-bytes+ #xC8)
;; NVNdlssNetwork (0x258): the fields that the driver's Initialize and Resize write
(defconstant +dn-device+ #x08)
(defconstant +dn-method+ #x20C)
(defconstant +dn-flags+ #x210)
(defconstant +dn-method2+ #x214)
(defconstant +dn-preset+ #x218)
(defconstant +dn-render+ #x21C)             ; the optimal render size
(defconstant +dn-size+ #x224)               ; the output size, a second time
(defconstant +dn-render-min+ #x230)
(defconstant +dn-render-max+ #x238)
(defconstant +dn-output+ #x240)
(defconstant +dn-output-max+ #x248)         ; the builder's, which Resize may not go past
(defconstant +dn-builder-flags+ #x250)
(defconstant +dn-bytes+ #x258)

(defun nvn-pair-set (at a b)
  "two 32-bit values at AT"
  (declare (type (unsigned-byte 64) at) (type (unsigned-byte 32) a b))
  (nw32 at a)
  (nw32 (+ at 4) b)
  nil)

(defun nvn-pair-get (at x y)
  "the two 32-bit values at AT to X and Y"
  (declare (type (unsigned-byte 64) at x y))
  (nw32 x (nr32 at))
  (nw32 y (nr32 (+ at 4)))
  nil)

;;; ---- the render sizes -------------------------------------------------------------------------------------------

(defun nvn-dlss-scale (method)
  "the IEEE single bits of METHOD's scale: 1/3, 1 or 0.58"
  (declare (type (signed-byte 32) method))
  (case method (1 #x3EAAAAAB) (2 #x3F800000) (otherwise #x3F147AE1)))

(defun nvn-dlss-scaled (size scale)
  "SIZE times the single SCALE (bits), as the driver computes it: rounded to nearest, halves away from zero"
  (declare (type (signed-byte 32) size) (type (unsigned-byte 32) scale))
  (fcvt-to-int :f32 :rna (f32-bits (* (bits-f32 scale) (float size 1.0))) -2147483648 2147483647))

(defun nvn-dlss-size (size method which)
  "the render size for an output SIZE: WHICH 0 the optimal, 1 the largest, 2 the smallest; 1 or more"
  (declare (type (signed-byte 32) size method) (type (unsigned-byte 32) which))
  (let* ((scale (nvn-dlss-scale method))
         (optimal (nvn-dlss-scaled size scale))
         (v (cond ((= which 0) optimal)
                  ((< (bits-f32 scale) 0.5) optimal)
                  ((= which 1) size)
                  ((= scale #x3F800000) (nvn-dlss-scaled size #x3F7D70A4)) ; 0.99
                  (t (nvn-dlss-scaled size #x3F000000)))))                 ; 0.5
    (declare (type (unsigned-byte 32) scale) (type (signed-byte 32) optimal v))
    (wrap 32 (max v 1))))

(defun nvn-dlss-network-sizes (n)
  "the network's render sizes from its output size and method"
  (declare (type (unsigned-byte 64) n))
  (let ((w (sext 32 (nr32 (+ n +dn-output+))))
        (h (sext 32 (nr32 (+ n +dn-output+ 4))))
        (m (sext 32 (nr32 (+ n +dn-method+)))))
    (declare (type (signed-byte 32) w h m))
    (nvn-pair-set (+ n +dn-render+) (nvn-dlss-size w m 0) (nvn-dlss-size h m 0))
    (nvn-pair-set (+ n +dn-render-max+) (nvn-dlss-size w m 1) (nvn-dlss-size h m 1))
    (nvn-pair-set (+ n +dn-render-min+) (nvn-dlss-size w m 2) (nvn-dlss-size h m 2)))
  nil)

;;; ---- the network builder ----------------------------------------------------------------------------------------

(defun nvn-dlss-network-builder-set-defaults (b)
  "the driver keeps the device, clears the rest and takes one evaluation entry"
  (declare (type (unsigned-byte 64) b))
  (nvn-keep-device b +dnb-bytes+ +dnb-device+)
  (nw32 (+ b +dnb-max-entries+) 1)
  nil)

(defun nvn-dlss-network-builder-set-texture-ids (b pool ids)
  "the pool and the 128 bytes of texture IDs that the network's own textures take"
  (declare (type (unsigned-byte 64) b pool ids))
  (dotimes (i 16) (nw64 (+ b +dnb-ids+ (* 8 i)) (nr64 (+ ids (* 8 i)))))
  (nw64 (+ b +dnb-pool+) pool)
  nil)

(defun nvn-dlss-network-builder-get-texture-ids (b ids)
  (declare (type (unsigned-byte 64) b ids))
  (dotimes (i 16) (nw64 (+ ids (* 8 i)) (nr64 (+ b +dnb-ids+ (* 8 i)))))
  nil)

(defun nvn-dlss-network-builder-get-optimal-settings (b width height min-width min-height max-width max-height)
  "the optimal render size, the smallest and the largest, each to an address that is not 0"
  (declare (type (unsigned-byte 64) b width height min-width min-height max-width max-height))
  (let ((w (sext 32 (nr32 (+ b +dnb-width+))))
        (h (sext 32 (nr32 (+ b +dnb-height+))))
        (m (sext 32 (nr32 (+ b +dnb-method+)))))
    (declare (type (signed-byte 32) w h m))
    (when (/= width 0) (nw32 width (nvn-dlss-size w m 0)))
    (when (/= height 0) (nw32 height (nvn-dlss-size h m 0)))
    (when (/= min-width 0) (nw32 min-width (nvn-dlss-size w m 2)))
    (when (/= min-height 0) (nw32 min-height (nvn-dlss-size h m 2)))
    (when (/= max-width 0) (nw32 max-width (nvn-dlss-size w m 1)))
    (when (/= max-height 0) (nw32 max-height (nvn-dlss-size h m 1))))
  1)

(defun nvn-dlss-network-builder-get-storage-size (b)
  "1 MiB, and the 64 KiB that the driver adds for each evaluation entry: no network uses it"
  (declare (type (unsigned-byte 64) b))
  (let ((n (sext 32 (nr32 (+ b +dnb-max-entries+)))))
    (declare (type (signed-byte 32) n))
    (+ #x100000 (ash (if (> n 0) n 1) 16))))

;;; ---- the network ------------------------------------------------------------------------------------------------

(defun nvn-dlss-network-initialize (n b)
  "the driver's Initialize: the network cleared, the builder's device, method, preset, flags and output size (the
   largest that Resize may ask for), and the render sizes"
  (declare (type (unsigned-byte 64) n b))
  (let ((flags (nr32 (+ b +dnb-flags+)))
        (w (nr32 (+ b +dnb-width+)))
        (h (nr32 (+ b +dnb-height+))))
    (declare (type (unsigned-byte 32) flags w h))
    (nvn-zero n +dn-bytes+)
    (nw64 (+ n +dn-device+) (nr64 (+ b +dnb-device+)))
    (nw32 (+ n +dn-method+) (nr32 (+ b +dnb-method+)))
    (nw32 (+ n +dn-method2+) (nr32 (+ b +dnb-method+)))
    (nw32 (+ n +dn-preset+) (nr32 (+ b +dnb-preset+)))
    (nw32 (+ n +dn-builder-flags+) flags)
    (nw32 (+ n +dn-flags+) (logand flags #x4E))
    (nvn-pair-set (+ n +dn-output+) w h)
    (nvn-pair-set (+ n +dn-output-max+) w h)
    (nvn-pair-set (+ n +dn-size+) w h)
    (nvn-dlss-network-sizes n))
  (when (nvn-say-once 66)
    (say 0 "nvn: a DLSS network is made, and no network runs: its render sizes follow the driver's rule"))
  1)

(defun nvn-dlss-network-resize (n width height)
  "a new output size, no larger than the builder's: the driver gives false and changes nothing then"
  (declare (type (unsigned-byte 64) n) (type (signed-byte 32) width height))
  (if (or (> width (sext 32 (nr32 (+ n +dn-output-max+)))) (> height (sext 32 (nr32 (+ n +dn-output-max+ 4)))))
      0
      (progn
        (nvn-pair-set (+ n +dn-output+) (wrap 32 width) (wrap 32 height))
        (nvn-pair-set (+ n +dn-size+) (wrap 32 width) (wrap 32 height))
        (nvn-dlss-network-sizes n)
        1)))

;;; ---- the parameters ---------------------------------------------------------------------------------------------

(defun nvn-dlss-parameters-set-defaults (p)
  "the driver's defaults: all 0, but the motion vector scale (1, 1), the pre-exposure (1) and the four overlays (-1)"
  (declare (type (unsigned-byte 64) p))
  (nvn-zero p +dp-bytes+)
  (nvn-pair-set (+ p +dp-motion-scale+) #x3F800000 #x3F800000)
  (nw32 (+ p +dp-pre-exposure+) #x3F800000)
  (dotimes (i 4) (nw32 (+ p +dp-overlay+ (* 4 i)) #xFFFFFFFF))
  nil)

(defun nvn-dlss-parameters-set-texture (p at tex view)
  "a {texture, view} pair at AT in P"
  (declare (type (unsigned-byte 64) p at tex view))
  (nw64 (+ p at) tex)
  (nw64 (+ p at 8) view)
  nil)

;;; ---- the hooks ------------------------------------------------------------------------------------------------

(defhook nvn-dlss-network-builder-set-defaults (b) (nvn-dlss-network-builder-set-defaults b))
(defhook nvn-dlss-network-builder-set-device (b d) (nw64 (+ b +dnb-device+) d))
(defhook nvn-dlss-network-builder-get-device (b) (nr64 (+ b +dnb-device+)))
(defhook nvn-dlss-network-builder-set-flags (b flags) (nw32 (+ b +dnb-flags+) (wrap 32 flags)))
(defhook nvn-dlss-network-builder-get-flags (b) (nr32 (+ b +dnb-flags+)))
(defhook nvn-dlss-network-builder-set-method (b method) (nw32 (+ b +dnb-method+) (wrap 32 method)))
(defhook nvn-dlss-network-builder-get-method (b) (nr32 (+ b +dnb-method+)))
(defhook nvn-dlss-network-builder-set-preset (b preset) (nw32 (+ b +dnb-preset+) (wrap 32 preset)))
(defhook nvn-dlss-network-builder-get-preset (b) (nr32 (+ b +dnb-preset+)))
(defhook nvn-dlss-network-builder-set-output-resolution (b width height)
  (nvn-pair-set (+ b +dnb-width+) (wrap 32 width) (wrap 32 height)))
(defhook nvn-dlss-network-builder-get-output-resolution (b width height) (nvn-pair-get (+ b +dnb-width+) width height))
(defhook nvn-dlss-network-builder-set-max-evaluation-entries (b n) (nw32 (+ b +dnb-max-entries+) (wrap 32 n)))
(defhook nvn-dlss-network-builder-get-max-evaluation-entries (b) (nr32 (+ b +dnb-max-entries+)))
(defhook nvn-dlss-network-builder-set-storage (b memory size)
  (nw64 (+ b +dnb-memory+) memory)
  (nw64 (+ b +dnb-memory-size+) size))
(defhook nvn-dlss-network-builder-get-memory (b) (nr64 (+ b +dnb-memory+)))
(defhook nvn-dlss-network-builder-get-memory-size (b) (nr64 (+ b +dnb-memory-size+)))
(defhook nvn-dlss-network-builder-set-texture-ids (b pool ids) (nvn-dlss-network-builder-set-texture-ids b pool ids))
(defhook nvn-dlss-network-builder-get-texture-pool (b) (nr64 (+ b +dnb-pool+)))
(defhook nvn-dlss-network-builder-get-texture-ids (b ids) (nvn-dlss-network-builder-get-texture-ids b ids))
(defhook nvn-dlss-network-builder-get-optimal-settings (b width height min-width min-height max-width max-height)
  (nvn-dlss-network-builder-get-optimal-settings b width height min-width min-height max-width max-height))
(defhook nvn-dlss-network-builder-get-storage-size (b) (nvn-dlss-network-builder-get-storage-size b))

(defhook nvn-dlss-network-initialize (n b) (nvn-dlss-network-initialize n b))
(defhook nvn-dlss-network-finalize (n) (nvn-zero n +dn-bytes+))
(defhook nvn-dlss-network-resize (n width height) (nvn-dlss-network-resize n width height))

(defhook nvn-dlss-parameters-set-defaults (p) (nvn-dlss-parameters-set-defaults p))
(defhook nvn-dlss-parameters-set-input-color (p tex v) (nvn-dlss-parameters-set-texture p +dp-input+ tex v))
(defhook nvn-dlss-parameters-set-output-color (p tex v) (nvn-dlss-parameters-set-texture p +dp-output+ tex v))
(defhook nvn-dlss-parameters-set-motion-vectors (p tex v) (nvn-dlss-parameters-set-texture p +dp-motion+ tex v))
(defhook nvn-dlss-parameters-set-depth (p tex v) (nvn-dlss-parameters-set-texture p +dp-depth+ tex v))
(defhook nvn-dlss-parameters-set-bias-current-color-mask (p tex v) (nvn-dlss-parameters-set-texture p +dp-bias+ tex v))
(defhook nvn-dlss-parameters-set-exposure-texture (p tex v) (nvn-dlss-parameters-set-texture p +dp-exposure+ tex v))
(defhook nvn-dlss-parameters-set-jitter-offset (p x y) (nvn-pair-set (+ p +dp-jitter+) x y))
(defhook nvn-dlss-parameters-get-jitter-offset (p x y) (nvn-pair-get (+ p +dp-jitter+) x y))
(defhook nvn-dlss-parameters-set-motion-vector-scale (p x y) (nvn-pair-set (+ p +dp-motion-scale+) x y))
(defhook nvn-dlss-parameters-get-motion-vector-scale (p x y) (nvn-pair-get (+ p +dp-motion-scale+) x y))
(defhook nvn-dlss-parameters-set-pre-exposure (p v) (nw32 (+ p +dp-pre-exposure+) v))
(defhook nvn-dlss-parameters-get-pre-exposure (p) (nr32 (+ p +dp-pre-exposure+)))
(defhook nvn-dlss-parameters-set-history-reset (p reset) (nw8 (+ p +dp-history-reset+) reset))
(defhook nvn-dlss-parameters-get-history-reset (p) (nr8 (+ p +dp-history-reset+)))
(defhook nvn-dlss-parameters-set-evaluation-index (p index) (nw32 (+ p +dp-evaluation-index+) (wrap 32 index)))
(defhook nvn-dlss-parameters-get-evaluation-index (p) (nr32 (+ p +dp-evaluation-index+)))
(defhook nvn-dlss-parameters-set-input-subrectangle-size (p width height)
  (nvn-pair-set (+ p +dp-input-size+) (wrap 32 width) (wrap 32 height)))
(defhook nvn-dlss-parameters-get-input-subrectangle-size (p width height)
  (nvn-pair-get (+ p +dp-input-size+) width height))
(defhook nvn-dlss-parameters-set-input-color-subrectangle-base (p x y)
  (nvn-pair-set (+ p +dp-base+) (wrap 32 x) (wrap 32 y)))
(defhook nvn-dlss-parameters-get-input-color-subrectangle-base (p x y) (nvn-pair-get (+ p +dp-base+) x y))
(defhook nvn-dlss-parameters-set-depth-subrectangle-base (p x y)
  (nvn-pair-set (+ p +dp-base+ 8) (wrap 32 x) (wrap 32 y)))
(defhook nvn-dlss-parameters-get-depth-subrectangle-base (p x y) (nvn-pair-get (+ p +dp-base+ 8) x y))
(defhook nvn-dlss-parameters-set-motion-vector-subrectangle-base (p x y)
  (nvn-pair-set (+ p +dp-base+ 16) (wrap 32 x) (wrap 32 y)))
(defhook nvn-dlss-parameters-get-motion-vector-subrectangle-base (p x y) (nvn-pair-get (+ p +dp-base+ 16) x y))
(defhook nvn-dlss-parameters-set-bias-current-color-subrectangle-base (p x y)
  (nvn-pair-set (+ p +dp-base+ 24) (wrap 32 x) (wrap 32 y)))
(defhook nvn-dlss-parameters-get-bias-current-color-subrectangle-base (p x y) (nvn-pair-get (+ p +dp-base+ 24) x y))
(defhook nvn-dlss-parameters-set-output-subrectangle-base (p x y)
  (nvn-pair-set (+ p +dp-base+ 32) (wrap 32 x) (wrap 32 y)))
(defhook nvn-dlss-parameters-get-output-subrectangle-base (p x y) (nvn-pair-get (+ p +dp-base+ 32) x y))
(defhook nvn-dlss-parameters-set-overlay-debug-layer (p on) (nw32 (+ p +dp-overlay+) (wrap 32 on)))
(defhook nvn-dlss-parameters-set-overlay-full-screen (p on) (nw32 (+ p +dp-overlay+ 4) (wrap 32 on)))
(defhook nvn-dlss-parameters-set-overlay-show-nans (p on) (nw32 (+ p +dp-overlay+ 8) (wrap 32 on)))
(defhook nvn-dlss-parameters-set-overlay-jitter-debug (p on) (nw32 (+ p +dp-overlay+ 12) (wrap 32 on)))
