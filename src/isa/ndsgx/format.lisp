;;;; format.lisp - the 3D engine's seven texture formats as core formats, and a texel's value.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; TEXIMAGE_PARAM bits 26-28 ([GBATEK] "DS 3D Texture Formats"
;;;; *(unverified)*; [SCARLETNX-NDSGPU] src/nds/gpu/vk/shaders/texture.glsl
;;;; decodes the same seven):
;;;;
;;;;   1 A3I5     8 bits: a 5-bit palette index, a 3-bit alpha
;;;;   2 4-colour 2 bits a texel, the first in the low bits; the palette base in 8-byte steps
;;;;   3 16-colour, 4 256-colour: 4 and 8 bits a texel (core's index4 and index8)
;;;;   5 4x4      blocks of 4 x 4 texels, 2 bits each (a 32-bit word a block), and for each block a
;;;;              16-bit word in texture slot 1 (its palette offset in 4-byte steps, its mode)
;;;;   6 A5I3     8 bits: a 3-bit palette index, a 5-bit alpha
;;;;   7 direct   16 bits: 5 bits R G B, bit 15 alpha (core's a1b5g5r5)
;;;;
;;;; Palette colours are 15-bit (B G R, 5 bits each). Codes #x16000 + the format number where core
;;;; has no format with the same bits; the packed formats are codecs (their texels are not whole
;;;; bytes), as core's index4 is. The rasterizer reads them through GX-TEXEL (usage :raster).

(in-package :isa.ndsgx)

(defconstant +gx-format-base+ #x16000)

(deftexfmt nds-a3i5 (:code #x16001 :usage (:raster) :channels (i 0 0 a)) (8 (a 3 unorm) (i 5 uint)))
(deftexfmt nds-index2 (:code #x16002 :usage (:raster) :codec "INDEX2" :block (4 1 1)))
(deftexfmt nds-4x4 (:code #x16005 :usage (:raster) :codec "NDS4X4" :block (4 4 4)))
(deftexfmt nds-a5i3 (:code #x16006 :usage (:raster) :channels (i 0 0 a)) (8 (a 5 unorm) (i 3 uint)))

(defun gx-format-code (fmt)
  "the core format code of TEXIMAGE_PARAM's format FMT (0 none)"
  (declare (type u8 fmt))
  (case fmt
    (1 (texfmt-code nds-a3i5)) (2 (texfmt-code nds-index2)) (3 (texfmt-code index4))
    (4 (texfmt-code index8)) (5 (texfmt-code nds-4x4)) (6 (texfmt-code nds-a5i3))
    (7 (texfmt-code a1b5g5r5)) (t 0)))

(defmacro rgb15 (c) `(logand ,c #x7FFF))

(defun mix15 (c0 c1 w0 w1 sh)
  "each 5-bit channel of C0 times W0 plus C1's times W1, >> SH"
  (declare (type u32 c0 c1 w0 w1) (type u8 sh))
  (let ((out 0))
    (declare (type u32 out))
    (dotimes (k 3)
      (let ((a (bit-field c0 (* 5 k) 5)) (b (bit-field c1 (* 5 k) 5)))
        (setq out (logior out (ash (logand (ash (+ (* a w0) (* b w1)) (- sh)) 31) (* 5 k))))))
    out))

(defun gx-texel (gx fmt addr pal width s u zero-clear)
  "the texel (S, U) of a texture of format FMT (TEXIMAGE_PARAM's) at ADDR in texture memory,
   WIDTH texels a row, its palette at byte PAL of palette memory (PLTT_BASE x 16, x 8
   for format 2: the abstract state's clut-address): its colour (15 bits) and alpha (5 bits, bits
   16-20). ZERO-CLEAR 1: palette entry 0 of formats 2-4 is transparent (TEXIMAGE_PARAM bit 29)"
  (declare (type gx gx) (type u8 fmt zero-clear) (type u32 addr pal width s u))
  (let ((i (+ (* u width) s)))
    (declare (type u32 i))
    (macrolet ((pal16 (off) `(rgb15 (gx-texpal-read gx 16 (wrap 32 ,off))))
               (opaque (c) `(logior ,c (ash 31 16))))
      (case fmt
        (1 (let ((b (gx-tex-read gx 8 (wrap 32 (+ addr i)))))
             (logior (pal16 (+ pal (* 2 (logand b 31))))
                     (ash (+ (* 4 (ash b -5)) (ash (ash b -5) -1)) 16))))
        (2 (let ((x (bit-field (gx-tex-read gx 8 (wrap 32 (+ addr (ash i -2)))) (* 2 (logand i 3)) 2)))
             (if (and (= x 0) (= zero-clear 1)) 0 (opaque (pal16 (+ pal (* 2 x)))))))
        (3 (let ((x (bit-field (gx-tex-read gx 8 (wrap 32 (+ addr (ash i -1)))) (* 4 (logand i 1)) 4)))
             (if (and (= x 0) (= zero-clear 1)) 0 (opaque (pal16 (+ pal (* 2 x)))))))
        (4 (let ((x (gx-tex-read gx 8 (wrap 32 (+ addr i)))))
             (if (and (= x 0) (= zero-clear 1)) 0 (opaque (pal16 (+ pal (* 2 x)))))))
        (5 (let* ((blk (wrap 32 (+ addr (* 4 (+ (* (ash u -2) (ash width -2)) (ash s -2))))))
                  (x (bit-field (gx-tex-read gx 32 blk) (* 2 (+ (* 4 (logand u 3)) (logand s 3))) 2))
                  ;; the block's palette word: slot 1, at half the block's place in slot 0 or 2
                  (e (gx-tex-read gx 16 (+ #x20000 (ash (logand blk #x1FFFF) -1)
                                           (if (>= (logand blk #x7FFFF) #x40000) #x10000 0))))
                  (base (+ pal (* 4 (logand e #x3FFF))))
                  (mode (ash e -14))
                  (c0 (pal16 base)) (c1 (pal16 (+ base 2))))
             (declare (type u32 blk x e base mode c0 c1))
             (case x
               (0 (opaque c0))
               (1 (opaque c1))
               (2 (case mode
                    (1 (opaque (mix15 c0 c1 1 1 1)))
                    (3 (opaque (mix15 c0 c1 5 3 3)))
                    (t (opaque (pal16 (+ base 4))))))
               (t (case mode
                    (2 (opaque (pal16 (+ base 6))))
                    (3 (opaque (mix15 c0 c1 3 5 3)))
                    (t 0))))))
        (6 (let ((b (gx-tex-read gx 8 (wrap 32 (+ addr i)))))
             (logior (pal16 (+ pal (* 2 (logand b 7)))) (ash (ash b -3) 16))))
        (7 (let ((h (gx-tex-read gx 16 (wrap 32 (+ addr (* 2 i))))))
             (logior (rgb15 h) (if (logbitp 15 h) (ash 31 16) 0))))
        (t 0)))))
