;;;; copy.lisp - the EFB's copies to the XFB and to textures, its clear, and the CPU's reads and writes of it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A copy is BP 52h's write ([LIBOGC] GX_CopyDisp, GX_CopyTex): the source
;;;; rectangle (49h: x bits 0-9, y 10-19; 4Ah: width - 1, height - 1), the
;;;; destination (4Bh: its address / 32; 4Dh: its line, or its row of tiles,
;;;; in 32-byte units), and the word itself: clamp the top and the bottom
;;;; (bits 0, 1), the texture format (((c >> 4) & 7) | (c & 8)), the gamma (7-8),
;;;; halving by a box filter (9), the clear (11), frame to field (12-13), to the
;;;; XFB (14), the intensity formats (15).
;;;;
;;;; Every pixel copied goes through the vertical filter (BP 53h, 54h: seven
;;;; 6-bit coefficients). Without antialiasing it weighs three lines, the one
;;;; above by c0 + c1, its own by c2 + c3 + c4, the one below by c5 + c6, in
;;;; 64ths ([DOLPHIN] VideoCommon's copy filter, measured on consoles; libogc's
;;;; default, 0 0 21 22 21 0 0, is its own line alone, as its documentation
;;;; says); a clamped top or bottom reads its own line for the one outside.
;;;;
;;;; The XFB takes Y'CbCr 4:2:2, each pair of pixels Y0 Cb Y1 Cr, Cb and Cr
;;;; the pair's mean: Y' = (66 R + 129 G + 25 B + 128) / 256 + 16, Cb = (-38 R
;;;; - 74 G + 112 B + 128) / 256 + 128, Cr = (112 R - 94 G - 18 B + 128) / 256 +
;;;; 128 (ITU-R BT.601's studio swing, in [DOLPHIN]'s integers). A texture
;;;; copy writes the format's tiles (tex.lisp's layouts): RGBA8, RGB565,
;;;; RGB5A3 (opaque when the alpha is 255), R4, R8, G8, B8, A8, RA4, RA8, the
;;;; intensity formats I4, I8, IA4, IA8 (Y' above), and with the pixel format
;;;; Z24 (BP 43h 3, as libogc sets it for a depth copy) Z24X8 as RGBA8's
;;;; layout, 255 as alpha and the depth's bytes as red, green, blue. The rest
;;;; are a gap (+gap-format+). The clear then fills the source rectangle with
;;;; BP 4Fh-51h's colour (red 0-7 and alpha 8-15, blue 0-7 and green 8-15) and
;;;; depth, as the colour, alpha and depth updates allow.
;;;;
;;;; With a GPU host the EFB is the host's: a copy and the CPU's reads first
;;;; bring this side up to date (GX-HOST-SYNC; GX-HOST-SYNC-DEPTH for a depth
;;;; copy or read), and a CPU write tells the host what changed here
;;;; (GX-HOST-POKED), so that its next draw starts from it.

(in-package :isa.gx)

(defun efb-rgba (g x y)
  "the EFB's pixel (X, Y) as a copy reads it: no alpha in RGB8 reads 255"
  (declare (type flipper g) (type u32 x y))
  (let ((c (aref (fl-color g) (+ (* (min y (- +efb-height+ 1)) +efb-width+) (min x (- +efb-width+ 1))))))
    (declare (type u32 c))
    (if (= (bpf g #x43 0 3) 1) c (logior (logand c #xFFFFFF00) #xFF))))

(defun filtered (g x y top bottom)
  "pixel (X, Y) through the vertical filter, lines TOP and BOTTOM the copy's first and last"
  (declare (type flipper g) (type u32 x y top bottom))
  (let* ((ctl (bp g #x52)) (k0 (bp g #x53)) (k1 (bp g #x54))
         (w0 (+ (ldb (byte 6 0) k0) (ldb (byte 6 6) k0)))
         (w1 (+ (ldb (byte 6 12) k0) (ldb (byte 6 18) k0) (ldb (byte 6 0) k1)))
         (w2 (+ (ldb (byte 6 6) k1) (ldb (byte 6 12) k1)))
         (ya (if (or (= y 0) (and (= y top) (logbitp 0 ctl))) y (- y 1)))
         (yb (if (and (= y bottom) (logbitp 1 ctl)) y (+ y 1)))
         (pa (efb-rgba g x ya)) (p (efb-rgba g x y)) (pb (efb-rgba g x yb))
         (out 0))
    (declare (type u32 ctl k0 k1 ya yb pa p pb out) (type (unsigned-byte 8) w0 w1 w2))
    (dotimes (i 4)
      (setq out (wrap 32 (logior (ash out 8) (min 255 (ash (+ (* w0 (ch pa i)) (* w1 (ch p i)) (* w2 (ch pb i))) -6))))))
    out))

(defun luma (c) (declare (type u32 c)) (+ (ash (+ (* 66 (ch c 0)) (* 129 (ch c 1)) (* 25 (ch c 2)) 128) -8) 16))
(defun chroma-b (c) (declare (type u32 c)) (+ (ash (+ (* -38 (ch c 0)) (* -74 (ch c 1)) (* 112 (ch c 2)) 128) -8) 128))
(defun chroma-r (c) (declare (type u32 c)) (+ (ash (+ (* 112 (ch c 0)) (* -94 (ch c 1)) (* -18 (ch c 2)) 128) -8) 128))

(defun copy-xfb (g x0 y0 w h dest stride)
  (declare (type flipper g) (type u32 x0 y0 w h dest stride))
  (let ((ctl (bp g #x52)))
    (declare (type u32 ctl))
    (unless (= (ldb (byte 2 7) ctl) 0) (gx-gap g +gap-format+))
    (unless (and (= (ldb (byte 2 12) ctl) 0) (= (bpf g #x4E 0 9) 256)) (gx-gap g +gap-copy+))
    (dotimes (y h)
      (dotimes (pair (ash w -1))
        (let* ((x (* 2 pair))
               (c0 (filtered g (+ x0 x) (+ y0 y) y0 (+ y0 h -1)))
               (c1 (filtered g (+ x0 x 1) (+ y0 y) y0 (+ y0 h -1)))
               (a (+ dest (* y stride 32) (* 2 x))))
          (declare (type u32 x c0 c1 a))
          (gx-write8 g a (clamp8 (luma c0)))
          (gx-write8 g (+ a 1) (clamp8 (ash (+ (chroma-b c0) (chroma-b c1)) -1)))
          (gx-write8 g (+ a 2) (clamp8 (luma c1)))
          (gx-write8 g (+ a 3) (clamp8 (ash (+ (chroma-r c0) (chroma-r c1)) -1)))))))
  nil)

(defun copy-texel (g fmt intensity depth c z)
  "texel bits of copy format FMT for the pixel C (#xRRGGBBAA, Z its depth): 4, 8, 16 or 32 of them
   in the low bits"
  (declare (type flipper g) (type (unsigned-byte 4) fmt) (type (unsigned-byte 1) intensity depth) (type u32 c z))
  (let ((r (ch c 0)) (gg (ch c 1)) (b (ch c 2)) (a (ch c 3)) (y (clamp8 (luma c))))
    (declare (type u8 r gg b a y))
    (cond ((= depth 1)
           (if (= fmt 6) (logior #xFF000000 (logand z #xFFFFFF)) (progn (gx-gap g +gap-format+) 0)))
          ((= intensity 1)
           (case fmt (0 (ash y -4)) (1 y) (2 (logior (ash (ash a -4) 4) (ash y -4))) (3 (logior (ash a 8) y))
             (t (gx-gap g +gap-format+) 0)))
          (t (case fmt
               (0 (ash r -4)) ((1 8) r) (2 (logior (ash (ash a -4) 4) (ash r -4))) (3 (logior (ash a 8) r))
               (4 (logior (ash (ash r -3) 11) (ash (ash gg -2) 5) (ash b -3)))
               (5 (if (= a 255)
                      (logior #x8000 (ash (ash r -3) 10) (ash (ash gg -3) 5) (ash b -3))
                      (logior (ash (ash a -5) 12) (ash (ash r -4) 8) (ash (ash gg -4) 4) (ash b -4))))
               (6 (logior (ash a 24) (ash r 16) (ash gg 8) b))
               (7 a) (9 gg) (10 b)
               (t (gx-gap g +gap-format+) 0))))))

(defun copy-texture (g x0 y0 w h dest stride)
  (declare (type flipper g) (type u32 x0 y0 w h dest stride))
  (let* ((ctl (bp g #x52))
         (fmt (logior (ldb (byte 3 4) ctl) (logand ctl 8)))
         (intensity (ldb (byte 1 15) ctl))
         (depth (if (= (bpf g #x43 0 3) 3) 1 0))
         (half (ldb (byte 1 9) ctl))
         (ow (if (= half 1) (ash w -1) w)) (oh (if (= half 1) (ash h -1) h))
         ;; the texel's size: 4, 8, 16 or 32 bits
         (bits (if (= depth 1) 32 (case fmt (0 4) ((1 2 7 8 9 10) 8) ((3 4 5 11 12) 16) (t 32)))))
    (declare (type u32 ctl ow oh) (type (unsigned-byte 4) fmt) (type (unsigned-byte 1) intensity depth half)
             (type (unsigned-byte 6) bits))
    (dotimes (ty oh)
      (dotimes (tx ow)
        (let* ((c (if (= half 0)
                      (filtered g (+ x0 tx) (+ y0 ty) y0 (+ y0 h -1))
                      (let ((sum0 0) (sum1 0) (sum2 0) (sum3 0))
                        (declare (type u32 sum0 sum1 sum2 sum3))
                        (dotimes (k 4)
                          (let ((p (filtered g (+ x0 (* 2 tx) (logand k 1)) (+ y0 (* 2 ty) (ash k -1)) y0 (+ y0 h -1))))
                            (declare (type u32 p))
                            (setq sum0 (+ sum0 (ch p 0)) sum1 (+ sum1 (ch p 1)) sum2 (+ sum2 (ch p 2)) sum3 (+ sum3 (ch p 3)))))
                        (rgba (ash sum0 -2) (ash sum1 -2) (ash sum2 -2) (ash sum3 -2)))))
               (z (aref (fl-depth g) (+ (* (min (+ y0 ty) (- +efb-height+ 1)) +efb-width+) (min (+ x0 tx) (- +efb-width+ 1)))))
               (v (copy-texel g fmt intensity depth c z)))
          (declare (type u32 c z v))
          (case bits
            (4 (let* ((a (+ dest (* 32 (+ (* (ash ty -3) stride) (ash tx -3)))
                            (* 4 (logand ty 7)) (ash (logand tx 7) -1)))
                      (old (gx-read8 g a)))
                 (declare (type u32 a) (type u8 old))
                 (gx-write8 g a (if (= (logand tx 1) 0)
                                    (logior (logand old 15) (ash (logand v 15) 4))
                                    (logior (logand old #xF0) (logand v 15))))))
            (8 (gx-write8 g (+ dest (* 32 (+ (* (ash ty -2) stride) (ash tx -3))) (* 8 (logand ty 3)) (logand tx 7))
                          (logand v 255)))
            (16 (let ((a (+ dest (* 32 (+ (* (ash ty -2) stride) (ash tx -2))) (* 2 (+ (* 4 (logand ty 3)) (logand tx 3))))))
                  (declare (type u32 a))
                  (gx-write8 g a (ldb (byte 8 8) v))
                  (gx-write8 g (+ a 1) (ldb (byte 8 0) v))))
            (t (let ((a (+ dest (* 32 (+ (* (ash ty -2) stride) (* 2 (ash tx -2))))
                           (* 2 (+ (* 4 (logand ty 3)) (logand tx 3))))))
                 (declare (type u32 a))
                 ;; V is #xAARRGGBB: alpha and red, then green and blue 32 bytes on
                 (gx-write8 g a (ch v 0))
                 (gx-write8 g (+ a 1) (ch v 1))
                 (gx-write8 g (+ a 32) (ch v 2))
                 (gx-write8 g (+ a 33) (ch v 3)))))))))
  nil)

(defun efb-clear (g x0 y0 w h)
  "the rectangle filled with BP 4Fh-51h's colour and depth, as the updates allow"
  (declare (type flipper g) (type u32 x0 y0 w h))
  (let* ((cm (bp g #x41)) (color-on (logbitp 3 cm)) (alpha-on (logbitp 4 cm))
         (z-on (logbitp 4 (bp g #x40)))
         (c (rgba (bpf g #x4F 0 8) (bpf g #x50 8 8) (bpf g #x50 0 8) (bpf g #x4F 8 8)))
         (z (bpf g #x51 0 24)))
    (declare (type u32 cm c z))
    (dotimes (y h)
      (dotimes (x w)
        (when (and (< (+ x0 x) +efb-width+) (< (+ y0 y) +efb-height+))
          (let ((i (+ (* (+ y0 y) +efb-width+) x0 x)))
            (declare (type u32 i))
            (setf (aref (fl-color g) i)
                  (logior (if color-on (logand c #xFFFFFF00) (logand (aref (fl-color g) i) #xFFFFFF00))
                          (if alpha-on (logand c #xFF) (logand (aref (fl-color g) i) #xFF))))
            (when z-on (setf (aref (fl-depth g) i) z)))))))
  nil)

(defun gx-copy (g)
  "the copy BP 52h asks for"
  (declare (type flipper g))
  (let* ((ctl (bp g #x52))
         (x0 (bpf g #x49 0 10)) (y0 (bpf g #x49 10 10))
         (w (+ (bpf g #x4A 0 10) 1)) (h (+ (bpf g #x4A 10 10) 1))
         (dest (ash (bpf g #x4B 0 24) 5)) (stride (bpf g #x4D 0 10)))
    (declare (type u32 ctl x0 y0 w h dest stride))
    (setf (fl-copies g) (wrap 64 (+ (fl-copies g) 1)))
    (gx-host-sync g)
    (when (and (not (logbitp 14 ctl)) (= (bpf g #x43 0 3) 3)) (gx-host-sync-depth g))
    (if (logbitp 14 ctl) (copy-xfb g x0 y0 w h dest stride) (copy-texture g x0 y0 w h dest stride))
    (when (logbitp 11 ctl) (efb-clear g x0 y0 w h) (gx-host-clear g x0 y0 w h)))
  nil)

;;; ---- the CPU's reads and writes ([LIBOGC] GX_PeekARGB, GX_PokeARGB, GX_PeekZ, GX_PokeZ) --------

(defun gx-peek-color (g x y alpha-read)
  "pixel (X, Y) as the CPU reads it, #xAARRGGBB; ALPHA-READ the pixel engine's mode (0 reads 00,
   1 reads FF, 2 the pixel's)"
  (declare (type flipper g) (type u32 x y) (type (unsigned-byte 2) alpha-read))
  (gx-host-sync g)
  (if (or (>= x +efb-width+) (>= y +efb-height+))
      0
      (let ((c (efb-rgba g x y)))
        (declare (type u32 c))
        (logior (ash (case alpha-read (0 0) (1 255) (t (ch c 3))) 24) (ash c -8)))))

(defun gx-peek-depth (g x y)
  (declare (type flipper g) (type u32 x y))
  (gx-host-sync-depth g)
  (if (or (>= x +efb-width+) (>= y +efb-height+)) 0 (aref (fl-depth g) (+ (* y +efb-width+) x))))

(defun gx-poke-color (g x y argb)
  (declare (type flipper g) (type u32 x y argb))
  (when (and (< x +efb-width+) (< y +efb-height+))
    (gx-host-sync g)
    (setf (aref (fl-color g) (+ (* y +efb-width+) x)) (logior (wrap 32 (ash argb 8)) (ldb (byte 8 24) argb)))
    (gx-host-poked g 0))
  nil)

(defun gx-poke-depth (g x y z)
  (declare (type flipper g) (type u32 x y z))
  (when (and (< x +efb-width+) (< y +efb-height+))
    (gx-host-sync-depth g)
    (setf (aref (fl-depth g) (+ (* y +efb-width+) x)) (logand z #xFFFFFF))
    (gx-host-poked g 1))
  nil)
