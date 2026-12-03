;;;; texture.lisp - a texture's four control words (SceGxmTexture), as the GPU's texture unit reads them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SceGxmTexture is 16 bytes, the words W0..W3 [SCARLETNX src/vita/gpu/texture.h,
;;;; after Vita3K's gxm/include/gxm/types.h and textures.cpp]:
;;;;
;;;;   W0  3..5 the V address mode, 6..8 the U one (SceGxmTextureAddrMode), 9 the mip filter,
;;;;       10..11 the min filter, 12..13 the mag filter, 17..20 the levels less one (15:
;;;;       one level), 21..26 the LOD bias, 27..28 the gamma mode (SceGxmTextureGammaMode
;;;;       >> 27, this machine's place: unverified), 31 the format's bit 31; a linear
;;;;       strided texture keeps its stride (in words, less one) in bits 9, 10..11,
;;;;       17..20 and 21..26, from its low bits
;;;;   W1  0..11 the height less one and 12..23 the width less one, or (swizzled and cube
;;;;       textures) 0..3 and 16..19 their log2; 24..28 the base format's bits 24..28;
;;;;       29..31 the type (SceGxmTextureType >> 29)
;;;;   W2  the data's address (bits 2..31)
;;;;   W3  0..25 the palette's address >> 6, 28..30 the format's swizzle (bits 12..14),
;;;;       31 normalised coordinates
;;;;
;;;; The SceGxm functions that make and change a texture (src/sys/vita/hle/gxm.lisp)
;;;; write these words; the GPU reads them (derive.lisp).

(in-package :isa.gxm)

(defconstant +tex-swizzled+ 0)
(defconstant +tex-cube+ 2)
(defconstant +tex-linear+ 3)
(defconstant +tex-tiled+ 4)
(defconstant +tex-swizzled-arbitrary+ 5)
(defconstant +tex-linear-strided+ 6)
(defconstant +tex-cube-arbitrary+ 7)

(defun gxm-tex-type (w1) (declare (type u32 w1)) (ldb (byte 3 29) w1))
(defun gxm-tex-pow2-p (w1)
  "1 when the texture's size is kept as powers of two (swizzled and cube)"
  (declare (type u32 w1))
  (if (or (= (gxm-tex-type w1) +tex-swizzled+) (= (gxm-tex-type w1) +tex-cube+)) 1 0))
(defun gxm-tex-width (w1)
  (declare (type u32 w1))
  (if (= (gxm-tex-pow2-p w1) 1) (ash 1 (ldb (byte 4 16) w1)) (+ 1 (ldb (byte 12 12) w1))))
(defun gxm-tex-height (w1)
  (declare (type u32 w1))
  (if (= (gxm-tex-pow2-p w1) 1) (ash 1 (ldb (byte 4 0) w1)) (+ 1 (ldb (byte 12 0) w1))))
(defun gxm-tex-format (w0 w1 w3)
  "the SceGxmTextureFormat: the base format and its swizzle"
  (declare (type u32 w0 w1 w3))
  (logior (ash (ldb (byte 5 24) w1) 24) (ash (ldb (byte 1 31) w0) 31) (ash (ldb (byte 3 28) w3) 12)))
(defun gxm-tex-data (w2) (declare (type u32 w2)) (logand w2 #xFFFFFFFC))
(defun gxm-tex-palette (w3) (declare (type u32 w3)) (wrap 32 (ash (ldb (byte 26 0) w3) 6)))
(defun gxm-tex-levels (w0 w1)
  "the texture's level count (a strided texture has one)"
  (declare (type u32 w0 w1))
  (if (= (gxm-tex-type w1) +tex-linear-strided+)
      1
      (let ((n (logand (+ (ldb (byte 4 17) w0) 1) 15))) (if (= n 0) 1 n))))
(defun gxm-tex-min-filter (w0) (declare (type u32 w0)) (ldb (byte 2 10) w0))
(defun gxm-tex-mag-filter (w0) (declare (type u32 w0)) (ldb (byte 2 12) w0))
(defun gxm-tex-mip-filter (w0) (declare (type u32 w0)) (ldb (byte 1 9) w0))
(defun gxm-tex-uaddr (w0) (declare (type u32 w0)) (ldb (byte 3 6) w0))
(defun gxm-tex-vaddr (w0) (declare (type u32 w0)) (ldb (byte 3 3) w0))
(defun gxm-tex-lod-bias (w0) (declare (type u32 w0)) (ldb (byte 6 21) w0))
(defun gxm-tex-gamma (w0) (declare (type u32 w0)) (ldb (byte 2 27) w0))
(defun gxm-tex-stride (w0)
  "a linear strided texture's stride in bytes"
  (declare (type u32 w0))
  (* 4 (+ 1 (logior (ldb (byte 1 9) w0) (ash (ldb (byte 2 10) w0) 1) (ash (ldb (byte 4 17) w0) 3)
                    (ash (ldb (byte 6 21) w0) 7)))))
