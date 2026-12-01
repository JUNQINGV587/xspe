;;;; tile.lisp - Liverpool's memory layouts: where texel (x, y) of a tiled surface is.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A surface (a render target, a texture, a display buffer) names one of
;;;; the GPU's 32 tile modes (CB_COLOR0_ATTRIB.TILE_MODE_INDEX, a T#'s
;;;; TILING_INDEX, VideoOut's "tile" = Display2DThin). The mode is a row of
;;;; the chip's GB_TILE_MODEn registers: an array mode (linear, 1D tiled:
;;;; 8 x 8 micro tiles in rows; 2D tiled: micro tiles spread over pipes and
;;;; banks in macro tiles), a micro tile mode (the order of the 64 texels
;;;; in a micro tile: display, thin, depth, thick), a pipe configuration,
;;;; a sample split and a depth tile split. A 2D mode's macro tile mode
;;;; (GB_MACROTILE_MODEn: bank width and height, banks, aspect) follows
;;;; from the texel size. The PS4's values of those registers are fixed
;;;; (the base model's, not the Pro's "alt" ones); they are the tables below.
;;;;
;;;;   (tile-offset mode bits x y pitch height) -> byte offset of texel (x, y)
;;;;
;;;; for a texel of BITS bits (8 16 32 64 128), one sample, slice 0, bank
;;;; swizzle 0; PITCH and HEIGHT in texels, already aligned
;;;; (tile-pitch-align, tile-height-align). Thick modes (3D textures):
;;;; their first slice (TODO: z).
;;;;
;;;; Sources: the address computation is AMD's addrlib
;;;; (EgBasedLib::ComputeSurfaceAddrFromCoordMicroTiled/MacroTiled,
;;;; ComputePixelIndexWithinMicroTile, ComputePipeFromCoord,
;;;; ComputeBankFromCoord; Mesa src/amd/addrlib/src/r800/egbaddrlib.cpp,
;;;; MIT), as shadPS4's src/video_core/host_shaders/tiling.comp restates it,
;;;; and the PS4's tile mode table as shadPS4's
;;;; src/video_core/amdgpu/tiling.{h,cpp} gives it [SHADPS4] (facts only).

(in-package :isa.pm4)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; mode -> (array-mode micro-tile-mode pipe-config sample-split tile-split-bytes)
  ;; array modes: 0 linear general, 1 linear aligned, 2 1D thin, 3 1D thick,
  ;; 4 2D thin, 5 PRT thin, 6 PRT 2D thin, 7 2D thick, 8 2D xthick, 9 PRT thick,
  ;; 10 PRT 2D thick, 11 PRT 3D thin, 12 3D thin, 13 3D thick, 14 3D xthick, 15 PRT 3D thick
  ;; micro: 0 display, 1 thin, 2 depth, 3 rotated, 4 thick; pipes: 0 P2, 10 P8_32x32_8x16, 12 P8_32x32_16x16
  (defparameter *tile-modes*
    '((0 4 2 12 1 64) (1 4 2 12 1 128) (2 4 2 12 1 256) (3 4 2 12 1 512) (4 4 2 12 1 1024)
      (5 2 2 12 1 64) (6 6 2 12 1 256) (7 6 2 12 1 1024)
      (8 1 0 12 1 64) (9 2 0 12 1 64) (10 4 0 12 2 64) (11 5 0 10 2 64) (12 6 0 12 2 64)
      (13 2 1 12 1 64) (14 4 1 12 2 64) (15 12 1 10 2 64) (16 5 1 10 2 64) (17 6 1 12 2 64)
      (18 11 1 12 2 64)
      (19 3 4 12 1 64) (20 7 4 12 1 64) (21 13 4 10 1 64) (22 9 4 10 1 64) (23 10 4 12 1 64)
      (24 15 4 10 1 64) (25 8 4 12 1 64) (26 14 4 10 1 64)
      (31 0 0 0 1 64)))
  ;; macro tile mode -> (bank-width bank-height banks aspect)
  (defparameter *macro-tile-modes*
    '((0 1 4 16 4) (1 1 2 16 2) (2 1 1 16 2) (3 1 1 16 2) (4 1 1 8 1) (5 1 1 4 1) (6 1 1 2 1) (7 1 1 2 1)
      (8 1 8 16 4) (9 1 4 16 4) (10 1 2 16 2) (11 1 1 16 2) (12 1 1 8 1) (13 1 1 4 1) (14 1 1 2 1)
      (15 1 1 2 1))))

(defmacro define-tile-field (name pos default)
  `(defun ,name (mode)
     (declare (type u32 mode))
     (case mode
       ,@(mapcar (lambda (r) `(,(first r) ,(nth pos r))) *tile-modes*)
       (otherwise ,default))))
(define-tile-field tile-mode-array-mode 1 1)
(define-tile-field tile-mode-micro 2 0)
(define-tile-field tile-mode-pipe-config 3 12)
(define-tile-field tile-mode-sample-split 4 1)
(define-tile-field tile-mode-split-bytes 5 64)

(defmacro define-macro-field (name pos)
  `(defun ,name (m)
     (declare (type u32 m))
     (case m
       ,@(mapcar (lambda (r) `(,(first r) ,(nth pos r))) *macro-tile-modes*)
       (otherwise 1))))
(define-macro-field macro-bank-width 1)
(define-macro-field macro-bank-height 2)
(define-macro-field macro-banks 3)
(define-macro-field macro-aspect 4)

(defun array-mode-2d-p (am)
  "macro tiled: 2D, 3D and the PRT modes"
  (declare (type u32 am))
  (>= am 4))

(defun array-mode-thickness (am)
  (declare (type u32 am))
  (case am ((3 7 9 10 13 15) 4) ((8 14) 8) (otherwise 1)))

(defun array-mode-prt-p (am)
  (declare (type u32 am))
  (or (= am 5) (= am 6) (= am 9) (= am 10) (= am 11) (= am 15)))

(defun macro-tile-mode (mode bits)
  "the macro tile mode of a 2D MODE for texels of BITS bits, one sample"
  (declare (type u32 mode bits))
  (let* ((am (tile-mode-array-mode mode))
         (bytes-1x (* bits 8 (array-mode-thickness am)))   ; 64 texels a slice
         (split (if (= (tile-mode-micro mode) 2)
                    (tile-mode-split-bytes mode)
                    (max 256 (* (tile-mode-sample-split mode) bytes-1x))))
         (tile-bytes (min (min split 1024) bytes-1x))
         (idx (- (integer-length (floor tile-bytes 64)) 1)))
    (declare (type u32 am bytes-1x split tile-bytes idx))
    (if (array-mode-prt-p am) (+ idx 8) idx)))

(defun pipes (config) (declare (type u32 config)) (if (= config 0) 2 8))

(defun tile-pitch-align (mode bits)
  "the pitch, in texels, a surface of MODE is a multiple of"
  (declare (type u32 mode bits))
  (let ((am (tile-mode-array-mode mode)))
    (cond ((= am 0) 1)
          ((= am 1) (max 8 (floor 512 (max 1 bits))))     ; 64 bytes, at least 8 texels
          ((array-mode-2d-p am)
           (let ((m (macro-tile-mode mode bits)))
             (* 8 (macro-bank-width m) (pipes (tile-mode-pipe-config mode)) (macro-aspect m))))
          (t 8))))

(defun tile-height-align (mode bits)
  (declare (type u32 mode bits))
  (let ((am (tile-mode-array-mode mode)))
    (cond ((<= am 1) 1)
          ((array-mode-2d-p am)
           (let ((m (macro-tile-mode mode bits)))
             (floor (* 8 (macro-bank-height m) (macro-banks m)) (macro-aspect m))))
          (t 8))))

(defun micro-pixel-index (micro bits x y)
  "the place of texel (x, y) in its 8 x 8 micro tile (ComputePixelIndexWithinMicroTile, z = 0)"
  (declare (type u32 micro bits x y))
  (let ((x0 (ldb (byte 1 0) x)) (x1 (ldb (byte 1 1) x)) (x2 (ldb (byte 1 2) x))
        (y0 (ldb (byte 1 0) y)) (y1 (ldb (byte 1 1) y)) (y2 (ldb (byte 1 2) y)))
    (macrolet ((bits6 (p0 p1 p2 p3 p4 p5)
                 `(logior ,p0 (ash ,p1 1) (ash ,p2 2) (ash ,p3 3) (ash ,p4 4) (ash ,p5 5))))
      (cond ((= micro 0)                                       ; display
             (case bits
               (8 (bits6 x0 x1 x2 y1 y0 y2))
               (16 (bits6 x0 x1 x2 y0 y1 y2))
               (32 (bits6 x0 x1 y0 x2 y1 y2))
               (64 (bits6 x0 y0 x1 x2 y1 y2))
               (otherwise (bits6 x0 y0 x1 y1 x2 y2))))
            ((= micro 4)                                       ; thick, slice 0
             (logior (case bits
                       ((8 16) (bits6 x0 y0 x1 y1 0 0))
                       (32 (bits6 x0 y0 x1 0 y1 0))
                       (otherwise (bits6 x0 y0 0 x1 y1 0)))
                     (ash x2 6) (ash y2 7)))
            (t (bits6 x0 y0 x1 y1 x2 y2))))))                  ; thin, depth

(defun pipe-of (config x y)
  (declare (type u32 config x y))
  (let* ((tx (floor x 8)) (ty (floor y 8))
         (x3 (ldb (byte 1 0) tx)) (x4 (ldb (byte 1 1) tx)) (x5 (ldb (byte 1 2) tx))
         (y3 (ldb (byte 1 0) ty)) (y4 (ldb (byte 1 1) ty)) (y5 (ldb (byte 1 2) ty)))
    (cond ((= config 0) (logxor x3 y3))
          ((= config 10) (logior (logxor x4 y3 x5) (ash (logxor x3 y4) 1) (ash (logxor x5 y5) 2)))
          (t (logior (logxor x3 y3 x4) (ash (logxor x4 y4) 1) (ash (logxor x5 y5) 2))))))

(defun bank-of (banks bank-width bank-height npipes x y split-slice am)
  (declare (type u32 banks bank-width bank-height npipes x y split-slice am))
  (let* ((tx (floor (floor x 8) (* bank-width npipes))) (ty (floor (floor y 8) bank-height))
         (x3 (ldb (byte 1 0) tx)) (x4 (ldb (byte 1 1) tx)) (x5 (ldb (byte 1 2) tx)) (x6 (ldb (byte 1 3) tx))
         (y3 (ldb (byte 1 0) ty)) (y4 (ldb (byte 1 1) ty)) (y5 (ldb (byte 1 2) ty)) (y6 (ldb (byte 1 3) ty))
         (bank (case banks
                 (16 (logior (logxor x3 y6) (ash (logxor x4 y5 y6) 1) (ash (logxor x5 y4) 2) (ash (logxor x6 y3) 3)))
                 (8 (logior (logxor x3 y5) (ash (logxor x4 y4 y5) 1) (ash (logxor x5 y3) 2)))
                 (4 (logior (logxor x3 y4) (ash (logxor x4 y3) 1)))
                 (otherwise (logxor x3 y3)))))
    (declare (type u32 bank))
    (when (or (= am 4) (= am 12) (= am 6) (= am 11))           ; thin 2D/3D/PRT: tile split rotation
      (setq bank (logxor bank (* (+ (floor banks 2) 1) split-slice))))
    (logand bank (- banks 1))))

(defun tile-offset (mode bits x y pitch height)
  "the byte offset of texel (X, Y) of a surface of tile MODE, texels of BITS bits, PITCH x HEIGHT texels"
  (declare (type u32 mode bits x y pitch height) (ignorable height))
  (let ((am (tile-mode-array-mode mode)) (micro (tile-mode-micro mode)) (bytes (floor bits 8)))
    (declare (type u32 am micro bytes))
    (cond
      ((<= am 1) (* bytes (+ x (* y pitch))))
      ((not (array-mode-2d-p am))                              ; 1D: micro tiles in rows
       (+ (* (+ (* (floor y 8) (floor pitch 8)) (floor x 8)) 64 bytes (array-mode-thickness am))
          (* bytes (micro-pixel-index micro bits (logand x 7) (logand y 7)))))
      (t
       (let* ((config (tile-mode-pipe-config mode)) (np (pipes config)) (pipe-bits (if (= np 2) 1 3))
              (m (macro-tile-mode mode bits))
              (bw (macro-bank-width m)) (bh (macro-bank-height m)) (nb (macro-banks m)) (asp (macro-aspect m))
              (bank-bits (- (integer-length nb) 1))
              (element (* bytes (micro-pixel-index micro bits (logand x 7) (logand y 7))))
              (thick (array-mode-thickness am))
              (micro-bytes (* 64 bytes thick))
              (split (if (= micro 2) (tile-mode-split-bytes mode)
                         (min 1024 (max 256 (* (tile-mode-sample-split mode) micro-bytes)))))
              (split-slice 0))
         (declare (type u32 config np pipe-bits m bw bh nb asp bank-bits element thick micro-bytes split split-slice))
         (when (and (> micro-bytes split) (= thick 1))
           (setq split-slice (floor element split) element (mod element split) micro-bytes split))
         (let* ((mt-pitch (* 8 bw np asp)) (mt-height (floor (* 8 bh nb) asp))
                (mt-bytes (floor (* micro-bytes (floor mt-pitch 8) (floor mt-height 8)) (* np nb)))
                (per-row (floor pitch mt-pitch))
                (mt-offset (* (+ (* (floor y mt-height) per-row) (floor x mt-pitch)) mt-bytes))
                (slice-bytes (* per-row (floor (max height mt-height) mt-height) mt-bytes))
                (tile-index (+ (* (mod (floor y 8) bh) bw) (mod (floor (floor x 8) np) bw)))
                (total (+ (* slice-bytes split-slice) mt-offset element (* tile-index micro-bytes)))
                (px (if (array-mode-prt-p am) (mod x mt-pitch) x))
                (py (if (array-mode-prt-p am) (mod y mt-height) y))
                (pipe (pipe-of config px py))
                (bank (bank-of nb bw bh np px py split-slice am)))
           (declare (type u32 mt-pitch mt-height mt-bytes per-row px py pipe bank) (type u64 mt-offset slice-bytes total tile-index))
           (wrap 32 (logior (logand total #xFF) (ash pipe 8) (ash bank (+ 8 pipe-bits))
                            (ash (ash total -8) (+ 8 pipe-bits bank-bits))))))))))
