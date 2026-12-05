;;;; gsvk.lisp - the pair GS -> Vulkan: the PS2's local memory on the GPU, its transfers and its picture made there.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GS's 4 MiB local memory (src/isa/gs) is kept on the device as the
;;;; presenter's raster memory opened 32 bits wide (src/present/raster.lisp):
;;;; an R32_UINT image of 1024 x 1024 words, word i at (i mod 1024, i div
;;;; 1024), so a page of 8 KiB is two rows. What the GS does to it is done
;;;; there by compute shaders written with SX (src/present/sx.lisp), integer
;;;; for integer as the reference does it, through the same gs-swizzle
;;;; layouts (src/core/texfmt.lisp, TEXFMT-GS-ADDR32 ...: the same bit
;;;; interleavings, as SX forms):
;;;;
;;;;   - a host to local transfer: its 64-bit words as they came through
;;;;     HWREG, appended to bulk data (binding 3); a dispatch unpacks the
;;;;     pixels they hold (32, 24, 16, 8 or 4 bits, packed from the low bits
;;;;     up across words) into the destination buffer, one invocation a pixel.
;;;;     A word shared by several pixels (16, 8, 4 bits, and the H formats'
;;;;     top bits) is changed by atomic AND and OR of each pixel's bits;
;;;;   - the picture: the display circuits' read of DISPFB1/2 and their merge
;;;;     by PMODE (src/isa/gs/priv.lisp, GS-DISPLAY-PIXEL), into the
;;;;     presenter's output image, shown without a read back.
;;;;
;;;; What the reference writes otherwise reaches the device as whole pages
;;;; from the machine's copy (GSVK-UPLOAD-PAGE); the machine decides when
;;;; (src/sys/ps2/show.lisp). Package GSVK.

(defpackage :gsvk
  (:use :cl :core :isa.gs :present)
  (:export #:gsvk-open #:gsvk-open-p #:gsvk-upload-pages #:gsvk-draw #:gsvk-pages-of #:gsvk-drawn #:gsvk-declined
           #:gsvk-declined-sampling #:gsvk-declined-targets #:gsvk-declined-psm #:gsvk-pages-needed #:gsvk-bands
           #:gsvk-near-p #:gsvk-near-kind-p #:gsvk-page-kind
           #:gsvk-drawn-x0 #:gsvk-drawn-y0 #:gsvk-drawn-x1 #:gsvk-drawn-y1 #:gsvk-drawn-fbp #:gsvk-drawn-fbw
           #:gsvk-drawn-fpsm #:gsvk-drawn-zbp #:gsvk-drawn-zpsm #:gsvk-drawn-z #:gsvk-xfer-begin #:gsvk-xfer-word #:gsvk-xfer-flush
           #:gsvk-xfer-active-p #:gsvk-picture #:gsvk-picture-hash #:gsvk-read #:gsvk-word
           #:gsvk-dispatches #:gsvk-uploaded-pages #:gsvk-xfer-pixels #:gsvk-xfer-declined))

(in-package :gsvk)

;;; ---- the shaders' parameters (words of a block; :W and :H are raster.lisp's, set by its dispatch) ----

;; the transfer shader
(define-sx-params (96 :gx-kind) :gx-z :gx-s :gx-shift :gx-mask :gx-bits :gx-bp :gx-bw :gx-dx :gx-dy :gx-tw
                  :gx-p0 :gx-sbit :gx-base :gx-n)
;; the picture shader: each circuit's DISPFB (base, width, format, the display's corner) and what it reads
(define-sx-params (96 :gp-en1) :gp-en2 :gp-alpha :gp-mmod
                  :gp-bp1 :gp-bw1 :gp-kind1 :gp-z1 :gp-s1 :gp-shift1 :gp-mask1 :gp-c1 :gp-x1 :gp-y1
                  :gp-bp2 :gp-bw2 :gp-kind2 :gp-z2 :gp-s2 :gp-shift2 :gp-mask2 :gp-c2 :gp-x2 :gp-y2)

;;; ---- gs-swizzle in SX: the bit interleavings of texfmt.lisp, on ids ------------------------------

(defun sxb (v lo n)
  "(ldb (byte N LO) V) of the i32 id V"
  (declare (type u32 v lo n))
  (sx (logand (lsr v (sx-const lo)) (sx-const (- (ash 1 n) 1)))))

(defun gs-blk32 (bx by)
  (declare (type u32 bx by))
  (sx (logior (sxb bx 0 1) (ash (sxb by 0 1) 1) (ash (sxb bx 1 1) 2) (ash (sxb by 1 1) 3) (ash (sxb bx 2 1) 4))))

(defun gs-blk16 (bx by)
  (declare (type u32 bx by))
  (sx (logior (sxb by 0 1) (ash (sxb bx 0 1) 1) (ash (sxb by 1 1) 2) (ash (sxb bx 1 1) 3) (ash (sxb by 2 1) 4))))

(defun gs-blk16s (bx by)
  (declare (type u32 bx by))
  (sx (logior (sxb by 0 1) (ash (sxb bx 0 1) 1) (ash (sxb by 2 1) 2) (ash (sxb by 1 1) 3) (ash (sxb bx 1 1) 4))))

(defun gs-col32 (x y)
  (declare (type u32 x y))
  (sx (logior (sxb x 0 1) (ash (sxb y 0 1) 1) (ash (sxb x 1 1) 2) (ash (sxb x 2 1) 3) (ash (sxb y 1 1) 4)
              (ash (sxb y 2 1) 5))))

(defun gs-col16 (x y)
  (declare (type u32 x y))
  (sx (logior (sxb x 3 1) (ash (sxb x 0 1) 1) (ash (sxb y 0 1) 2) (ash (sxb x 1 1) 3) (ash (sxb x 2 1) 4)
              (ash (sxb y 1 1) 5) (ash (sxb y 2 1) 6))))

(defun gs-col8 (x y)
  "x 0..15, y 0..15: 4 columns of 16 x 4"
  (declare (type u32 x y))
  (let ((c (sxb y 2 2)) (r (sxb y 0 2)))
    (sx (logior (ash c 6) (ash (sxb x 0 1) 2) (ash (sxb x 1 1) 4)
                (ash (logxor (sxb x 2 1) (ash r -1) (logand c 1)) 5)
                (ash (sxb x 3 1) 1) (ash (logand r 1) 3) (ash r -1)))))

(defun gs-col4 (x y)
  "x 0..31, y 0..15: 4 columns of 32 x 4"
  (declare (type u32 x y))
  (let ((c (sxb y 2 2)) (r (sxb y 0 2)))
    (sx (logior (ash c 7) (ash (sxb x 0 1) 3) (ash (sxb x 1 1) 5)
                (ash (logxor (sxb x 2 1) (ash r -1) (logand c 1)) 6)
                (ash (sxb x 3 1) 1) (ash (sxb x 4 1) 2) (ash (logand r 1) 4) (ash r -1)))))

(defun gs-addr32 (bp bw x y z)
  "the word of pixel (X, Y) of a 32-bit buffer (Z an id, 0 or 1: a Z format) -> an i32 id"
  (declare (type u32 bp bw x y z))
  (let* ((page (sx (+ (* (sxb y 5 6) bw) (sxb x 6 6))))
         (block (sx (logand (logxor (+ bp (* 32 page) (gs-blk32 (sxb x 3 3) (sxb y 3 2))) (* z #x18)) #x3FFF))))
    (sx (+ (* block 64) (gs-col32 (sxb x 0 3) (sxb y 0 3))))))

(defun gs-addr16 (bp bw x y s z)
  "the halfword of pixel (X, Y) of a 16-bit buffer (S: PSMCT16S's block order, Z: a Z format; ids)"
  (declare (type u32 bp bw x y s z))
  (let* ((page (sx (+ (* (sxb y 6 6) bw) (sxb x 6 6))))
         (bx (sxb x 4 2)) (by (sxb y 3 3))
         (blk (sx (if (= s 1) (gs-blk16s bx by) (gs-blk16 bx by))))
         (block (sx (logand (logxor (+ bp (* 32 page) blk) (* z #x18)) #x3FFF))))
    (sx (+ (* block 128) (gs-col16 (sxb x 0 4) (sxb y 0 3))))))

(defun gs-addr8 (bp bw x y)
  "the byte of pixel (X, Y) of an 8-bit buffer"
  (declare (type u32 bp bw x y))
  (let* ((page (sx (+ (* (sxb y 6 6) (ash bw -1)) (sxb x 7 6))))
         (block (sx (logand (+ bp (* 32 page) (gs-blk32 (sxb x 4 3) (sxb y 4 2))) #x3FFF))))
    (sx (+ (* block 256) (gs-col8 (sxb x 0 4) (sxb y 0 4))))))

(defun gs-addr4 (bp bw x y)
  "the nibble of pixel (X, Y) of a 4-bit buffer"
  (declare (type u32 bp bw x y))
  (let* ((page (sx (+ (* (sxb y 7 6) (ash bw -1)) (sxb x 7 6))))
         (block (sx (logand (+ bp (* 32 page) (gs-blk16 (sxb x 5 2) (sxb y 4 3))) #x3FFF))))
    (sx (+ (* block 512) (gs-col4 (sxb x 0 5) (sxb y 0 4))))))

;; A pixel of a buffer is a field of a word: KIND says which layout finds the word (0 the 32-bit one,
;; 1 the 16-bit one, 2 the 8-bit one, 3 the 4-bit one), SHIFT and MASK the field in it for kind 0
;; (PSMCT24's low 24 bits, PSMT8H's and PSMT4HL/HH's top bits); the other kinds take the bit it starts at
;; from the address. GS-PSM-KIND ... give a format's on the CPU side.
(declaim (type u32 *gs-bit*))
(defparameter *gs-bit* 0)    ; GS-PIXEL-WORD's second result: the id of the bit the field starts at

(defun gs-pixel-word (kind z s bp bw x y)
  "the word index of pixel (X, Y) (an id); *GS-BIT* is set to the id of the bit its field starts at"
  (declare (type u32 kind z s bp bw x y))
  (let* ((a32 (gs-addr32 bp bw x y z)) (a16 (gs-addr16 bp bw x y s z))
         (a8 (gs-addr8 bp bw x y)) (a4 (gs-addr4 bp bw x y)))
    (setq *gs-bit* (sx (if (= kind 0) 0 (if (= kind 1) (shl (logand a16 1) 4) (if (= kind 2) (shl (logand a8 3) 3)
                                                                                 (shl (logand a4 7) 2))))))
    (sx (if (= kind 0) a32 (if (= kind 1) (lsr a16 1) (if (= kind 2) (lsr a8 2) (lsr a4 3)))))))

(defun gs-psm-kind (psm)
  "the layout format PSM's word is found by: 0 32-bit, 1 16-bit, 2 8-bit, 3 4-bit"
  (declare (type u8 psm))
  (case psm ((#x02 #x0A #x32 #x3A) 1) (#x13 2) (#x14 3) (t 0)))

(defun gs-psm-z (psm) (declare (type u8 psm)) (if (>= psm #x30) 1 0))
(defun gs-psm-s (psm) (declare (type u8 psm)) (if (or (= psm #x0A) (= psm #x3A)) 1 0))

(defun gs-psm-shift (psm)
  "where a pixel of PSM starts in its word, for the 32-bit layout's formats"
  (declare (type u8 psm))
  (case psm ((#x1B #x24) 24) (#x2C 28) (t 0)))

(defun gs-psm-mask (psm)
  "the mask of a pixel of PSM, at bit 0"
  (declare (type u8 psm))
  (case psm ((#x01 #x31) #xFFFFFF) ((#x02 #x0A #x32 #x3A) #xFFFF) ((#x13 #x1B) #xFF) ((#x14 #x24 #x2C) #xF)
    (t #xFFFFFFFF)))

(defun gs-word-at (w)
  "the memory's word W (an id): (mem (w mod 1024) (w div 1024))"
  (declare (type u32 w))
  (sx (mem (logand w 1023) (lsr w 10))))

;;; ---- the shaders ---------------------------------------------------------------------------------

(defun gsvk-xfer-shader ()
  "a host to local transfer: invocation k (rows of :W invocations, :GX-N of them) stores pixel P0 + K of
   the transfer, whose bits start at bit SBIT + K * BITS of the bulk words from BASE"
  (sx-begin)
  (let* ((gx (sx-gid 0)) (gy (sx-gid 1))
         (k (sx (+ (* gy (param :w)) gx)))
         (bits (sx (param :gx-bits)))
         (pos (sx (+ (param :gx-sbit) (* k bits))))
         (wi (sx (+ (param :gx-base) (lsr pos 5))))
         (sh (sx (logand pos 31)))
         (w0 (sx (up wi))) (w1 (sx (up (+ wi 1))))
         ;; a pixel across two words (24 bits); a shift by 32 is not defined: the second word only when needed
         (v (sx (logand (logior (lsr w0 sh) (if (= sh 0) 0 (shl w1 (- 32 sh)))) (param :gx-mask))))
         (i (sx (+ (param :gx-p0) k)))
         (tw (sx (param :gx-tw)))
         (x (sx (logand (+ (param :gx-dx) (rem i tw)) 2047)))
         (y (sx (logand (+ (param :gx-dy) (truncate i tw)) 2047))))
    (let* ((word (gs-pixel-word (sx (param :gx-kind)) (sx (param :gx-z)) (sx (param :gx-s)) (sx (param :gx-bp))
                                (sx (param :gx-bw)) x y))
           (bit *gs-bit*))
      (let* ((at (sx (+ bit (param :gx-shift))))
             (field (sx (shl (param :gx-mask) at)))
             (merge (sx-when-begin (sx (and (< gx (param :w)) (< k (param :gx-n)))))))
        (sx-mem-and (sx (logand word 1023)) (sx (lsr word 10)) (sx (lognot field)))
        (sx-mem-or (sx (logand word 1023)) (sx (lsr word 10)) (sx (shl v at)))
        (sx-when-end merge))))
  (sx-end))

(defmacro cparam (one k1 k2)
  "the parameter K1 of circuit 1 (ONE true) or K2 of circuit 2, as an id"
  `(sx-param (sx-const (if ,one (sx-param-index ,k1) (sx-param-index ,k2)))))

(defun gs-circuit-color (n x y)
  "circuit N's (1 or 2) pixel (X, Y) as A8B8G8R8 (src/isa/gs/priv.lisp GS-CIRCUIT-PIXEL, GS-COLOR32)"
  (declare (type u8 n) (type u32 x y))
  (let* ((one (= n 1))
         (px (sx (logand (+ (cparam one :gp-x1 :gp-x2) x) 2047)))
         (py (sx (logand (+ (cparam one :gp-y1 :gp-y2) y) 2047))))
    (let* ((word (gs-pixel-word (cparam one :gp-kind1 :gp-kind2) (cparam one :gp-z1 :gp-z2) (cparam one :gp-s1 :gp-s2)
                                (cparam one :gp-bp1 :gp-bp2) (cparam one :gp-bw1 :gp-bw2) px py))
           (bit *gs-bit*))
      (let* ((v (sx (logand (lsr (gs-word-at word) (+ bit (cparam one :gp-shift1 :gp-shift2)))
                            (cparam one :gp-mask1 :gp-mask2))))
             ;; GS-COLOR32: C 1 a 16-bit colour widened, 2 a 24-bit one, 0 as it is
             (c (cparam one :gp-c1 :gp-c2))
             (c16 (sx (logior (shl (logand v 31) 3) (shl (logand (lsr v 5) 31) 11) (shl (logand (lsr v 10) 31) 19)
                              (if (= (logand v #x8000) 0) 0 #x80000000)))))
        (sx (if (= c 1) c16 (if (= c 2) (logand v #xFFFFFF) v)))))))

(defun gsvk-picture-shader ()
  "the picture: pixel (X, Y) of what the display circuits show (GS-DISPLAY-PIXEL), into the output image"
  (sx-begin)
  (let* ((x (sx-gid 0)) (y (sx-gid 1))
         (c1 (gs-circuit-color 1 x y)) (c2 (gs-circuit-color 2 x y))
         (en1 (sx (/= (param :gp-en1) 0))) (en2 (sx (/= (param :gp-en2) 0)))
         ;; both on: the merge by ALP (MMOD 1) or circuit 1's alpha, doubled and saturated
         (a (sx (min (* 2 (if (/= (param :gp-mmod) 0) (param :gp-alpha) (lsr c1 24))) 255)))
         (mr (sx (truncate (+ (* a (logand c1 255)) (* (- 255 a) (logand c2 255))) 255)))
         (mg (sx (truncate (+ (* a (logand (lsr c1 8) 255)) (* (- 255 a) (logand (lsr c2 8) 255))) 255)))
         (mb (sx (truncate (+ (* a (logand (lsr c1 16) 255)) (* (- 255 a) (logand (lsr c2 16) 255))) 255)))
         (one (sx (if en2 c2 (if en1 c1 0))))
         (both (sx (and en1 en2)))
         (r (sx (if both mr (logand one 255))))
         (g (sx (if both mg (logand (lsr one 8) 255))))
         (b (sx (if both mb (logand (lsr one 16) 255))))
         (merge (sx-when-begin (sx (and (< x (param :w)) (< y (param :h)))))))
    (sx-out-write x y r g b)
    (sx-when-end merge))
  (sx-end))

;;; ---- drawing: the reference's primitives and pixel pipeline (draw.lisp), with the GPU's floats ----------
;;; HLE semantics (docs/gfx.md, "Exactness"; the maintainer's answer of 2026-12-05): every integer step as
;;; the reference's, its single and double float steps in the GPU's own floats, OpFDiv's 2.5 ULP included,
;;; so a value the reference floors may land one apart. Coverage, texels, tests and blending are integers.
;;; A dispatch draws one primitive; its parameters are the context's decoded registers (*GD*'s) and the
;;; primitive's set-up the CPU made as the reference makes it (the sprite's sorted corners and coordinates,
;;; the triangle's vertex order, area and top-left edges); the CLUT is bulk data.

(define-sx-params (8 :gd-fbp) :gd-fbw :gd-fkind :gd-fs :gd-fpsm :gd-fbmsk :gd-zbp :gd-zkind :gd-zs :gd-zpsm
                  :gd-zwrite :gd-zte :gd-ztst :gd-ate :gd-atst :gd-aref :gd-afail :gd-date :gd-datm :gd-abe
                  :gd-ba :gd-bb :gd-bc :gd-bd :gd-bfix :gd-pabe :gd-fba :gd-clamp :gd-dthe :gd-dimx-lo :gd-dimx-hi
                  :gd-fge :gd-fogcol :gd-tme :gd-tfx :gd-tcc :gd-tbp :gd-tbw :gd-tkind :gd-tz :gd-ts :gd-tshift
                  :gd-tmask :gd-tpsm :gd-tw :gd-th :gd-cpsm :gd-csa :gd-wms :gd-wmt :gd-minu :gd-maxu :gd-minv
                  :gd-maxv :gd-ta0 :gd-ta1 :gd-aem :gd-fst :gd-iip :gd-mmag :gd-scx0 :gd-scx1 :gd-scy0 :gd-scy1
                  :gd-scanmsk :gd-clut :gd-ox :gd-oy
                  ;; the primitive: integers, and floats as their bits
                  :pv-x0 :pv-y0 :pv-x1 :pv-y1 :pv-x2 :pv-y2 :pv-z0 :pv-z1 :pv-z2 :pv-c0 :pv-c1 :pv-c2
                  :pv-f0 :pv-f1 :pv-f2 :pv-u0 :pv-u1 :pv-u2 :pv-v0 :pv-v1 :pv-v2
                  :pv-s0 :pv-s1 :pv-s2 :pv-t0 :pv-t1 :pv-t2 :pv-q0 :pv-q1 :pv-q2
                  :pv-tl0 :pv-tl1 :pv-tl2 :pv-area-lo :pv-area-hi :pv-n :pv-cf
                  :pv-fu0 :pv-fu1 :pv-fv0 :pv-fv1 :pv-fdx :pv-fdy :pv-tw16 :pv-th16)

(defmacro pf (name) `(sx-param (sx-const (sx-param-index ,name))))

(defun gs-field-read (kind z s shift mask bp bw x y)
  "the stored bits of pixel (X, Y) of a buffer read through its layout (all ids)"
  (declare (type u32 kind z s shift mask bp bw x y))
  (let* ((word (gs-pixel-word kind z s bp bw x y)) (bit *gs-bit*))
    (sx (logand (lsr (gs-word-at word) (+ bit shift)) mask))))

(defun gs-field-write (kind z s shift mask bp bw x y v)
  "store V's bits as pixel (X, Y) of a buffer, the word's other bits kept (atomic AND then OR)"
  (declare (type u32 kind z s shift mask bp bw x y v))
  (let* ((word (gs-pixel-word kind z s bp bw x y)) (bit *gs-bit*) (at (sx (+ bit shift)))
         (wx (sx (logand word 1023))) (wy (sx (lsr word 10))))
    (sx-mem-and wx wy (sx (lognot (shl mask at))))
    (sx-mem-or wx wy (sx (shl (logand v mask) at))))
  nil)

(defun gs-expand16 (v)
  "a 16-bit texel or CLUT entry as A8B8G8R8, alpha from TEXA (GS-EXPAND16)"
  (declare (type u32 v))
  (sx (logior (shl (logand v 31) 3) (shl (logand (lsr v 5) 31) 11) (shl (logand (lsr v 10) 31) 19)
              (shl (if (/= (logand v #x8000) 0) (pf :gd-ta1)
                       (if (and (= (pf :gd-aem) 1) (= (logand v #x7FFF) 0)) 0 (pf :gd-ta0)))
                   24))))

(defun gs-clut-color (i)
  "CLUT entry I as A8B8G8R8"
  (declare (type u32 i))
  (let ((e (sx (up (+ (pf :gd-clut) (logand i 255))))))
    (sx (if (= (pf :gd-cpsm) 0) e (gs-expand16 (sx (logand e #xFFFF)))))))

(defun gs-wrap (c size mode lo hi)
  "texel coordinate C wrapped by CLAMP's mode (GS-WRAP)"
  (declare (type u32 c size mode lo hi))
  (sx (if (= mode 0) (logand c (- size 1))
          (if (= mode 1) (max 0 (min c (- size 1)))
              (if (= mode 2) (max lo (min c hi)) (logior (logand c lo) hi))))))

(defun gs-texel-at (u v)
  "the texel at whole texels (U, V), unwrapped, as A8B8G8R8 (GS-TEXEL-AT, GS-TEXEL)"
  (declare (type u32 u v))
  (let* ((wu (gs-wrap u (pf :gd-tw) (pf :gd-wms) (pf :gd-minu) (pf :gd-maxu)))
         (wv (gs-wrap v (pf :gd-th) (pf :gd-wmt) (pf :gd-minv) (pf :gd-maxv)))
         (raw (gs-field-read (pf :gd-tkind) (pf :gd-tz) (pf :gd-ts) (pf :gd-tshift) (pf :gd-tmask) (pf :gd-tbp)
                             (pf :gd-tbw) wu wv))
         (psm (pf :gd-tpsm)))
    (sx (if (or (= psm #x00) (= psm #x30)) raw
            (if (or (= psm #x01) (= psm #x31))
                (logior raw (shl (if (and (= (pf :gd-aem) 1) (= raw 0)) 0 (pf :gd-ta0)) 24))
                (if (or (= psm #x02) (= psm #x0A) (= psm #x32) (= psm #x3A)) (gs-expand16 raw)
                    (if (or (= psm #x13) (= psm #x1B)) (gs-clut-color raw)
                        (if (or (= psm #x14) (= psm #x24) (= psm #x2C)) (gs-clut-color (sx (+ (* 16 (pf :gd-csa)) raw)))
                            raw))))))))

(defun gs-bilinear (u v)
  "the texel at (U, V) in sixteenths, filtered as TEX1's LINEAR (GS-BILINEAR)"
  (declare (type u32 u v))
  (let* ((u8 (sx (- u 8))) (v8 (sx (- v 8))) (u0 (sx (ash u8 -4))) (v0 (sx (ash v8 -4)))
         (fu (sx (logand u8 15))) (fv (sx (logand v8 15)))
         (t00 (gs-texel-at u0 v0)) (t10 (gs-texel-at (sx (+ u0 1)) v0))
         (t01 (gs-texel-at u0 (sx (+ v0 1)))) (t11 (gs-texel-at (sx (+ u0 1)) (sx (+ v0 1))))
         (out (sx 0)))
    (dotimes (k 4)
      (let ((sh (sx-const (* 8 k))))
        (setq out (sx (logior out (shl (ash (+ (* (- 16 fu) (- 16 fv) (logand (lsr t00 sh) 255))
                                                (* fu (- 16 fv) (logand (lsr t10 sh) 255))
                                                (* (- 16 fu) fv (logand (lsr t01 sh) 255))
                                                (* fu fv (logand (lsr t11 sh) 255)))
                                             -8)
                                        sh))))))
    out))

(defun gs-shade (color u v)
  "COLOR through the texture at (U, V) in sixteenths and TFX (GS-SHADE)"
  (declare (type u32 color u v))
  (let* ((t32 (sx (if (= (pf :gd-mmag) 1) (gs-bilinear u v) (gs-texel-at (sx (ash u -4)) (sx (ash v -4))))))
         (fr (sx (logand color 255))) (fg (sx (logand (lsr color 8) 255))) (fb (sx (logand (lsr color 16) 255)))
         (fa (sx (lsr color 24)))
         (tr (sx (logand t32 255))) (tg (sx (logand (lsr t32 8) 255))) (tb (sx (logand (lsr t32 16) 255)))
         (ta (sx (lsr t32 24))) (tcc (sx (= (pf :gd-tcc) 1))) (tfx (pf :gd-tfx))
         (m0 (sx (logior (clamp (ash (* fr tr) -7) 0 255) (shl (clamp (ash (* fg tg) -7) 0 255) 8) (shl (clamp (ash (* fb tb) -7) 0 255) 16)
                         (shl (if tcc (clamp (ash (* fa ta) -7) 0 255) fa) 24))))
         (m1 (sx (logior (logand t32 #xFFFFFF) (shl (if tcc ta fa) 24))))
         (h (sx (logior (clamp (+ (ash (* fr tr) -7) fa) 0 255) (shl (clamp (+ (ash (* fg tg) -7) fa) 0 255) 8)
                        (shl (clamp (+ (ash (* fb tb) -7) fa) 0 255) 16))))
         (m2 (sx (logior h (shl (if tcc (clamp (+ ta fa) 0 255) fa) 24))))
         (m3 (sx (logior h (shl (if tcc ta fa) 24)))))
    (sx (if (= (pf :gd-tme) 0) color (if (= tfx 0) m0 (if (= tfx 1) m1 (if (= tfx 2) m2 m3)))))))

(defun gs-blend-chan (src dc sh blend cf dv)
  "one channel (at bit SH of the destination colour DC) of the blend ((A - B) * C >> 7) + D where BLEND (a bool
   id) holds, with the dither value DV added, then clamped or wrapped by COLCLAMP"
  (declare (type u32 src dc sh blend cf dv))
  (let* ((d (sx (logand (lsr dc (sx-const sh)) 255)))
         (sa (sx (if (= (pf :gd-ba) 0) src (if (= (pf :gd-ba) 1) d 0))))
         (sb (sx (if (= (pf :gd-bb) 0) src (if (= (pf :gd-bb) 1) d 0))))
         (sd (sx (if (= (pf :gd-bd) 0) src (if (= (pf :gd-bd) 1) d 0))))
         (v (sx (+ (if blend (+ (ash (* (- sa sb) cf) -7) sd) src) dv))))
    (sx (if (= (pf :gd-clamp) 1) (clamp v 0 255) (logand v 255)))))

(defun gs-pixel-pipeline (x y z color fog cover)
  "the pixel pipeline at pixel (X, Y): depth Z, COLOR after the texture function, FOG; nothing written where
   COVER (a bool id) is false (GS-PIXEL)"
  (declare (type u32 x y z color fog cover))
  (let* ((fpsm (pf :gd-fpsm)) (sixteen (sx (or (= fpsm #x02) (= fpsm #x0A))))
         (inside (sx (and cover (>= x (pf :gd-scx0)) (<= x (pf :gd-scx1)) (>= y (pf :gd-scy0)) (<= y (pf :gd-scy1))
                          (not (and (= (pf :gd-scanmsk) 2) (= (logand y 1) 0)))
                          (not (and (= (pf :gd-scanmsk) 3) (= (logand y 1) 1))))))
         (ux (sx (logand x 2047))) (uy (sx (logand y 2047)))
         (r0 (sx (logand color 255))) (g0 (sx (logand (lsr color 8) 255))) (b0 (sx (logand (lsr color 16) 255)))
         (a (sx (lsr color 24)))
         (fc (pf :gd-fogcol)) (fge (sx (= (pf :gd-fge) 1)))
         (r (sx (if fge (ash (+ (* fog r0) (* (- 255 fog) (logand fc 255))) -8) r0)))
         (g (sx (if fge (ash (+ (* fog g0) (* (- 255 fog) (logand (lsr fc 8) 255))) -8) g0)))
         (b (sx (if fge (ash (+ (* fog b0) (* (- 255 fog) (logand (lsr fc 16) 255))) -8) b0)))
         ;; the alpha test and AFAIL (0 nothing, 1 FB only, 2 Z only, 3 RGB only)
         (ar (pf :gd-aref)) (atst (pf :gd-atst))
         (apass (sx (or (= (pf :gd-ate) 0)
                        (if (= atst 0) (= 1 0) (if (= atst 1) (= 1 1) (if (= atst 2) (< a ar) (if (= atst 3) (<= a ar)
                         (if (= atst 4) (= a ar) (if (= atst 5) (>= a ar) (if (= atst 6) (> a ar) (/= a ar)))))))))))
         (afail (pf :gd-afail))
         (killed (sx (and (not apass) (= afail 0))))
         (no-z (sx (and (not apass) (or (= afail 1) (= afail 3)))))
         (no-fb (sx (and (not apass) (= afail 2))))
         (rgb-only (sx (and (not apass) (= afail 3))))
         (dst (gs-field-read (pf :gd-fkind) (sx 0) (pf :gd-fs) (sx 0)
                             (sx (if sixteen #xFFFF (if (= fpsm #x01) #xFFFFFF #xFFFFFFFF))) (pf :gd-fbp) (pf :gd-fbw) ux uy))
         ;; the destination alpha test
         (dbit (sx (if sixteen (logand (lsr dst 15) 1) (lsr dst 31))))
         (date-fail (sx (and (= (pf :gd-date) 1) (/= fpsm #x01) (/= dbit (pf :gd-datm)))))
         ;; the depth test: unsigned values, compared as 64-bit ones
         (zpsm (pf :gd-zpsm))
         (zv (sx (if (= zpsm #x30) z (if (= zpsm #x31) (i32 (min (u64 z) (i64 #xFFFFFF))) (i32 (min (u64 z) (i64 #xFFFF)))))))
         (zd (gs-field-read (pf :gd-zkind) (sx 1) (pf :gd-zs) (sx 0)
                            (sx (if (= zpsm #x30) #xFFFFFFFF (if (= zpsm #x31) #xFFFFFF #xFFFF))) (pf :gd-zbp) (pf :gd-fbw)
                            ux uy))
         (ztst (pf :gd-ztst)) (zte (sx (= (pf :gd-zte) 1)))
         (zfail (sx (and zte (or (= ztst 0) (and (= ztst 2) (< (u64 zv) (u64 zd))) (and (= ztst 3) (<= (u64 zv) (u64 zd)))))))
         (alive (sx (and inside (not killed) (not date-fail) (not zfail))))
         (write-z (sx (and alive zte (= (pf :gd-zwrite) 1) (not no-z))))
         (write-fb (sx (and alive (not no-fb))))
         ;; blending: Cv = ((A - B) * C >> 7) + D, with PABE
         (dc (sx (if sixteen (logior (shl (logand dst 31) 3) (shl (logand (lsr dst 5) 31) 11) (shl (logand (lsr dst 10) 31) 19)
                                     (if (/= (logand dst #x8000) 0) #x80000000 0))
                     (if (= fpsm #x01) (logand dst #xFFFFFF) dst))))
         (ad (sx (if (= fpsm #x01) #x80 (lsr dc 24))))
         (blend (sx (and (= (pf :gd-abe) 1) (or (= (pf :gd-pabe) 0) (/= (logand a #x80) 0)))))
         (bc (pf :gd-bc)) (cf (sx (if (= bc 0) a (if (= bc 1) ad (pf :gd-bfix)))))
         (dimx (sx (if (< (logand uy 3) 2) (pf :gd-dimx-lo) (pf :gd-dimx-hi))))
         (dv0 (sx (logand (lsr dimx (+ (* 16 (logand uy 1)) (* 4 (logand ux 3)))) 7)))
         (dv (sx (if (and (= (pf :gd-dthe) 1) sixteen) (if (>= dv0 4) (- dv0 8) dv0) 0))))
    (progn
      (let* ((cr (gs-blend-chan r dc 0 blend cf dv)) (cg (gs-blend-chan g dc 8 blend cf dv))
             (cb (gs-blend-chan b dc 16 blend cf dv))
             (oa (sx (if (= (pf :gd-fba) 1) (logior a #x80) a)))
             (out (sx (logior cr (shl cg 8) (shl cb 16) (shl oa 24))))
             (mask (sx (if rgb-only (logior (pf :gd-fbmsk) #xFF000000) (pf :gd-fbmsk))))
             (v16 (sx (logior (lsr cr 3) (shl (lsr cg 3) 5) (shl (lsr cb 3) 10) (shl (lsr oa 7) 15))))
             (m16 (sx (logior (logand (lsr mask 3) 31) (shl (logand (lsr mask 11) 31) 5) (shl (logand (lsr mask 19) 31) 10)
                              (shl (lsr mask 31) 15))))
             (fbv (sx (if sixteen (logior (logand dst m16) (logand v16 (logand (lognot m16) #xFFFF)))
                          (logior (logand dst mask) (logand out (lognot mask))))))
             (zm (sx-when-begin write-z)))
        (gs-field-write (pf :gd-zkind) (sx 1) (pf :gd-zs) (sx 0)
                        (sx (if (= zpsm #x30) #xFFFFFFFF (if (= zpsm #x31) #xFFFFFF #xFFFF))) (pf :gd-zbp) (pf :gd-fbw)
                        ux uy zv)
        (sx-when-end zm)
        (let ((fm (sx-when-begin write-fb)))
          (gs-field-write (pf :gd-fkind) (sx 0) (pf :gd-fs) (sx 0)
                          (sx (if sixteen #xFFFF (if (= fpsm #x01) #xFFFFFF #xFFFFFFFF))) (pf :gd-fbp) (pf :gd-fbw)
                          ux uy fbv)
          (sx-when-end fm)))))
  nil)

(defun gs-lerp-color (c0 c1 c2 w1 w2)
  "C0 + W1 (C1 - C0) + W2 (C2 - C0) by channel, floored, saturated (GS-LERP-COLOR); W1 W2 f32 ids"
  (declare (type u32 c0 c1 c2 w1 w2))
  (let ((out (sx 0)))
    (dotimes (k 4)
      (let* ((sh (sx-const (* 8 k)))
             (b0 (sx (f32 (logand (lsr c0 sh) 255))))
             (v (sx (f+ (f+ b0 (f* w1 (f- (f32 (logand (lsr c1 sh) 255)) b0))) (f* w2 (f- (f32 (logand (lsr c2 sh) 255)) b0))))))
        (setq out (sx (logior out (shl (clamp (floor-i32 v) 0 255) sh))))))
    out))

(defun gs-texel-floor (tc)
  "a texel coordinate TC (sixteenths, an f32 id) rounded down, held at 2^30 either way past it, 0 when
   unordered (GS-TEXEL-FLOOR)"
  (declare (type u32 tc))
  (sx (if (f< (fabs tc) (f32 1073741824.0)) (floor-i32 tc)
          (if (f> tc (f32 0)) #x40000000 (if (f< tc (f32 0)) (- #x40000000) 0)))))

(defun gs-texcoord (s q size16)
  "an ST coordinate S / Q as sixteenths of a texel, SIZE16 the texture's size times 16 as a float (GS-TEXCOORD)"
  (declare (type u32 s q size16))
  (gs-texel-floor (sx (if (f= q (f32 0)) (f32 0) (f* (f/ s q) size16)))))

(defun gs-sprite-shader ()
  "a sprite over its pixels from :GD-OX, :GD-OY: corners and coordinates sorted by the CPU (GS-SPRITE)"
  (sx-begin)
  (let* ((px (sx (+ (pf :gd-ox) (sx-gid 0)))) (py (sx (+ (pf :gd-oy) (sx-gid 1))))
         (inv (sx (and (< (sx-gid 0) (param :w)) (< (sx-gid 1) (param :h)))))
         (fy (sx (f/ (f32 (- (* py 16) (pf :pv-y0))) (bits-f32 (pf :pv-fdy)))))
         (fv0 (sx (bits-f32 (pf :pv-fv0)))) (tv (sx (f+ fv0 (f* (f- (bits-f32 (pf :pv-fv1)) fv0) fy))))
         (fx (sx (f/ (f32 (- (* px 16) (pf :pv-x0))) (bits-f32 (pf :pv-fdx)))))
         (fu0 (sx (bits-f32 (pf :pv-fu0)))) (tu (sx (f+ fu0 (f* (f- (bits-f32 (pf :pv-fu1)) fu0) fx))))
         (fst (sx (= (pf :gd-fst) 1)))
         (iu (sx (if fst (floor-i32 tu) (sx (gs-texel-floor (sx (f* tu (bits-f32 (pf :pv-tw16)))))))))
         (iv (sx (if fst (floor-i32 tv) (sx (gs-texel-floor (sx (f* tv (bits-f32 (pf :pv-th16)))))))))
         (color (gs-shade (pf :pv-c1) iu iv)))
    (gs-pixel-pipeline px py (pf :pv-z1) color (pf :pv-f1) inv))
  (sx-end))

(defun gs-edge (ax ay bx by px py)
  "twice the signed area of (A, B, P) as an i64 (GS-EDGE)"
  (declare (type u32 ax ay bx by px py))
  (sx (- (* (i64 (- bx ax)) (i64 (- py ay))) (* (i64 (- by ay)) (i64 (- px ax))))))

(defun gs-triangle-shader ()
  "a triangle over its bounding box from :GD-OX, :GD-OY: vertices 0, 1, 2 in the reference's order, its
   area and top-left edges from the CPU (GS-TRIANGLE)"
  (sx-begin)
  (let* ((px (sx (+ (pf :gd-ox) (sx-gid 0)))) (py (sx (+ (pf :gd-oy) (sx-gid 1))))
         (inv (sx (and (< (sx-gid 0) (param :w)) (< (sx-gid 1) (param :h)))))
         (sxp (sx (* px 16))) (syp (sx (* py 16)))
         (x0 (pf :pv-x0)) (y0 (pf :pv-y0)) (x1 (pf :pv-x1)) (y1 (pf :pv-y1)) (x2 (pf :pv-x2)) (y2 (pf :pv-y2))
         (e0 (gs-edge x1 y1 x2 y2 sxp syp)) (e1 (gs-edge x2 y2 x0 y0 sxp syp)) (e2 (gs-edge x0 y0 x1 y1 sxp syp))
         (cover (sx (and inv (or (> e0 (i64 0)) (and (= e0 (i64 0)) (= (pf :pv-tl0) 1)))
                         (or (> e1 (i64 0)) (and (= e1 (i64 0)) (= (pf :pv-tl1) 1)))
                         (or (> e2 (i64 0)) (and (= e2 (i64 0)) (= (pf :pv-tl2) 1))))))
         (area (sx (logior (u64 (pf :pv-area-lo)) (shl (i64 (pf :pv-area-hi)) (i64 32)))))
         (fa (sx (f32 area)))
         (w0 (sx (f/ (f32 e0) fa))) (w1 (sx (f/ (f32 e1) fa))) (w2 (sx (f/ (f32 e2) fa)))
         ;; the depth in doubles, from vertex 0's by the other two's differences
         (z0 (sx (f64 (u64 (pf :pv-z0)))))
         (zf (sx (f+ z0 (f/ (f+ (f* (f64 e1) (f- (f64 (u64 (pf :pv-z1))) z0)) (f* (f64 e2) (f- (f64 (u64 (pf :pv-z2))) z0)))
                           (f64 area)))))
         (z (sx (i32 (max (i64 0) (min (i64 #xFFFFFFFF) (floor-i64 zf))))))
         (color (sx (if (= (pf :gd-iip) 1) (gs-lerp-color (pf :pv-c0) (pf :pv-c1) (pf :pv-c2) w1 w2) (pf :pv-cf))))
         (fog (sx (clamp (floor-i32 (f+ (f+ (f* w0 (f32 (pf :pv-f0))) (f* w1 (f32 (pf :pv-f1)))) (f* w2 (f32 (pf :pv-f2)))))
                         0 255)))
         (u (sx (f+ (f+ (f* w0 (f32 (pf :pv-u0))) (f* w1 (f32 (pf :pv-u1)))) (f* w2 (f32 (pf :pv-u2))))))
         (v (sx (f+ (f+ (f* w0 (f32 (pf :pv-v0))) (f* w1 (f32 (pf :pv-v1)))) (f* w2 (f32 (pf :pv-v2))))))
         (s (sx (f+ (f+ (f* w0 (bits-f32 (pf :pv-s0))) (f* w1 (bits-f32 (pf :pv-s1)))) (f* w2 (bits-f32 (pf :pv-s2))))))
         (tt (sx (f+ (f+ (f* w0 (bits-f32 (pf :pv-t0))) (f* w1 (bits-f32 (pf :pv-t1)))) (f* w2 (bits-f32 (pf :pv-t2))))))
         (q (sx (f+ (f+ (f* w0 (bits-f32 (pf :pv-q0))) (f* w1 (bits-f32 (pf :pv-q1)))) (f* w2 (bits-f32 (pf :pv-q2))))))
         (fst (sx (= (pf :gd-fst) 1)))
         (tw16 (sx (bits-f32 (pf :pv-tw16)))) (th16 (sx (bits-f32 (pf :pv-th16))))
         (iu (sx (if fst (floor-i32 u) (gs-texcoord s q tw16))))
         (iv (sx (if fst (floor-i32 v) (gs-texcoord tt q th16))))
         (shaded (gs-shade color iu iv)))
    (gs-pixel-pipeline px py z shaded fog cover))
  (sx-end))

(defun gs-line-shader ()
  "a line: invocation i its step i of :PV-N (GS-LINE); a point: one step of N 0 (vertex 0 alone)"
  (sx-begin)
  (let* ((i (sx-gid 0))
         (inv (sx (and (< i (param :w)) (= (sx-gid 1) 0))))
         (point (sx (= (pf :pv-n) 0)))
         (n (sx (max (pf :pv-n) 1)))
         (x0 (pf :pv-x0)) (y0 (pf :pv-y0)) (x1 (pf :pv-x1)) (y1 (pf :pv-y1))
         (w1 (sx (f/ (f32 i) (f32 n)))) (w0 (sx (f- (f32 1) w1)))
         (px (sx (if point (ash (+ x0 8) -4) (ash (+ x0 (floor-i32 (f* w1 (f32 (- x1 x0)))) 8) -4))))
         (py (sx (if point (ash (+ y0 8) -4) (ash (+ y0 (floor-i32 (f* w1 (f32 (- y1 y0)))) 8) -4))))
         (z0 (sx (f64 (u64 (pf :pv-z0)))))
         (zl (sx (floor-i64 (f+ z0 (f/ (f* (f64 i) (f- (f64 (u64 (pf :pv-z1))) z0)) (f64 n))))))
         (z (sx (if point (pf :pv-z0) (i32 (max (i64 0) (min (i64 #xFFFFFFFF) zl))))))
         (zero (sx (f32 0)))
         (lc (sx (if (= (pf :gd-iip) 1) (gs-lerp-color (pf :pv-c0) (pf :pv-c1) (pf :pv-c1) w1 zero) (pf :pv-c1))))
         (q (sx (f+ (f* w0 (bits-f32 (pf :pv-q0))) (f* w1 (bits-f32 (pf :pv-q1))))))
         (ls (sx (f+ (f* w0 (bits-f32 (pf :pv-s0))) (f* w1 (bits-f32 (pf :pv-s1))))))
         (lt (sx (f+ (f* w0 (bits-f32 (pf :pv-t0))) (f* w1 (bits-f32 (pf :pv-t1))))))
         (tw16 (sx (bits-f32 (pf :pv-tw16)))) (th16 (sx (bits-f32 (pf :pv-th16))))
         (fst (sx (= (pf :gd-fst) 1)))
         (iu (sx (if fst (floor-i32 (f+ (f* w0 (f32 (pf :pv-u0))) (f* w1 (f32 (pf :pv-u1))))) (gs-texcoord ls q tw16))))
         (iv (sx (if fst (floor-i32 (f+ (f* w0 (f32 (pf :pv-v0))) (f* w1 (f32 (pf :pv-v1))))) (gs-texcoord lt q th16))))
         ;; a point shades with vertex 0's U V as they are, whatever FST says
         (color (gs-shade (sx (if point (pf :pv-c0) lc)) (sx (if point (pf :pv-u0) iu)) (sx (if point (pf :pv-v0) iv)))))
    (gs-pixel-pipeline px py z color (sx (if point (pf :pv-f0) (pf :pv-f1))) inv))
  (sx-end))

;;; ---- the pair's state ------------------------------------------------------------------------------

(defconstant +xfer-buffer-words+ 524288)  ; 4 MiB of a transfer's words held before they go to the device

(defstruct (gsvk (:conc-name gv-))
  (open 0 :type u8)
  (xfer 0 :type u64) (picture 0 :type u64)                          ; pipelines
  (sprite 0 :type u64) (triangle 0 :type u64) (line 0 :type u64)
  ;; the last primitive drawn (GSVK-DRAW): the pixels it may have written, its buffers; counts
  (dx0 0 :type u32) (dy0 0 :type u32) (dx1 0 :type u32) (dy1 0 :type u32)
  (fbp 0 :type u32) (fbw 0 :type u32) (fpsm 0 :type u8) (zbp 0 :type u32) (zpsm 0 :type u8) (zw 0 :type u8)
  (drawn 0 :type u64) (declined-draws 0 :type u64)
  (decl-tex 0 :type u64) (decl-fz 0 :type u64) (decl-psm 0 :type u64)  ; declined: by sampling, FRAME/ZBUF, PSM
  (tu0 0 :type u32) (tv0 0 :type u32) (tu1 0 :type u32) (tv1 0 :type u32)  ; the texels it may sample
  (ru0 0 :type s32) (rv0 0 :type s32) (ru1 0 :type s32) (rv1 0 :type s32)  ; their coordinates' range, gathered
  ;; the primitive's parameters and CLUT, written here and copied into a block a dispatch (a primitive drawn
  ;; in bands of rows is several dispatches of one set of them); banded 1: draw it so
  (sh (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (256)))
  (shc (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (256)))
  (clut-on 0 :type u8) (banded 0 :type u8) (bands 0 :type u64)
  ;; what the device last drew on each page: 0 32- or 24-bit colours, 1 16-bit colours, 2 32- or 24-bit depths,
  ;; 3 16-bit depths (a check's near words are counted by it)
  (page-kind (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (512)))
  (bp (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (512)))
  (bz (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (512)))
  (bt (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (512)))
  ;; the pages of the primitive's FRAME, ZBUF and texture, to find where they meet
  (pages (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (512)))
  (zpages (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (512)))
  (tpages (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (512)))
  ;; the transfer being sent: on (0 none), its registers, its pixel count and bits, the pixels already
  ;; dispatched, the bits received after the first word held (BUF), and the bit of BUF its next pixel
  ;; starts at; the words are held here and copied to the upload space when they are dispatched, so no
  ;; space is kept between two of the presenter's other uses of it (a frame's end resets it)
  (on 0 :type u8) (bb 0 :type u64) (pos 0 :type u64) (reg 0 :type u64)
  (total 0 :type u32) (bits 32 :type u32) (p0 0 :type u32) (got 0 :type u64) (sbit 0 :type u32)
  (buf (make-array 524288 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (524288)))
  (words 0 :type u32)
  ;; counters
  (dispatches 0 :type u64) (uploaded 0 :type u64) (xfer-pixels 0 :type u64) (declined 0 :type u64))

(declaim (type gsvk *gv*))
(defvar *gv* (make-gsvk))

(defmacro built (name)
  "the pipeline of the module just built, or 0 after saying which shader it is and its module's size"
  `(let ((m present::*present-spv*) (pipe (present-raster-module-pipeline)))
     (when (= pipe 0)
       (host-write-string ,(format nil "gsvk: the ~A shader was not built: its module has " name))
       (host-write-udec (isa.spirv::spvm-code-n m)) (host-write-string " words of code, ")
       (host-write-udec (isa.spirv::spvm-types-n m)) (host-write-string " of types, ")
       (host-write-udec (isa.spirv::spvm-annot-n m)) (host-write-string " of decorations, overflow ")
       (host-write-udec (isa.spirv::spvm-overflow m)) (host-newline))
     pipe))

(defun gsvk-open ()
  "the local memory on the device and the shaders -> 0, or -1 without a device with shaderInt64, -2
   when the memory is not made, -3 when a shader is not"
  (let ((v *gv*))
    (cond ((= (gv-open v) 1) 0)
          ((= (host-vkp-shader-int64) 0) -1)
          ((/= (present-raster-memory 1024 1024 32) 0) -2)
          (t
           (gsvk-xfer-shader)
           (setf (gv-xfer v) (built "transfer"))
           (gsvk-picture-shader)
           (setf (gv-picture v) (built "picture"))
           (gs-sprite-shader)
           (setf (gv-sprite v) (built "sprite"))
           (gs-triangle-shader)
           (setf (gv-triangle v) (built "triangle"))
           (gs-line-shader)
           (setf (gv-line v) (built "line"))
           (if (or (= (gv-xfer v) 0) (= (gv-picture v) 0) (= (gv-sprite v) 0) (= (gv-triangle v) 0) (= (gv-line v) 0))
               -3
               (progn (setf (gv-open v) 1) 0))))))

(defun gsvk-open-p () (= (gv-open *gv*) 1))
(defun gsvk-dispatches () (gv-dispatches *gv*))
(defun gsvk-uploaded-pages () (gv-uploaded *gv*))
(defun gsvk-xfer-pixels () (gv-xfer-pixels *gv*))
(defun gsvk-xfer-declined () (gv-declined *gv*))

(defmacro bp! (at name value)
  "parameter NAME of the block at AT"
  `(host-vkp-put32 (+ ,at (* 4 (sx-param-index ,name))) (wrap 32 ,value)))

;;; ---- pages from the machine's copy ---------------------------------------------------------------

(defun gsvk-upload-pages (g first n)
  "pages FIRST .. FIRST + N - 1 of G's memory (the machine's copy) onto the device, after the transfer's
   pixels held so far (the copy has those already: the device must have them first, or they would land
   over what was written after them)"
  (declare (type gsm g) (type u32 first n))
  (when (and (= (gv-open *gv*) 1) (> n 0))
    (gsvk-xfer-flush)
    (let* ((m (gsm-mem g)) (at (present-raster-upload-begin 1024 (* 2 n))) (w0 (* first 2048)))
      (dotimes (i (* n 2048))
        (host-vkp-put32 (+ at (* 4 i)) (aref m (+ w0 i))))
      (present-raster-upload 0 (* 2 first) 1024 (* 2 n) at)
      (setf (gv-uploaded *gv*) (+ (gv-uploaded *gv*) n))))
  nil)

;;; ---- host to local transfers -----------------------------------------------------------------------

(defun gsvk-xfer-active-p () (= (gv-on *gv*) 1))

(defun xfer-alone-p (bb pos reg)
  "does every pixel of the transfer land on bits no other of its pixels lands on: its rectangle within its
   buffer's width, within the 2048 x 2048 coordinates, on fewer pages than local memory has. Else two of its
   pixels may share a word's bits, and the reference's later one wins, an order the device's parallel
   invocations do not keep"
  (declare (type u64 bb pos reg))
  (let* ((psm (gsf bb 56 6)) (bw (gsf bb 48 6)) (dx (gsf pos 32 11)) (dy (gsf pos 48 11))
         (w (gsf reg 0 12)) (h (gsf reg 32 12))
         (pw (case psm ((#x13 #x14) 128) (t 64)))
         (ph (case psm ((#x02 #x0A #x32 #x3A #x13) 64) (#x14 128) (t 32)))
         (across (if (= pw 128) (ash bw -1) bw)))
    (and (> across 0) (<= (+ dx w) (* pw across)) (<= (+ dx w) 2048) (<= (+ dy h) 2048)
         (< (* across (+ 1 (- (floor (+ dy h -1) ph) (floor dy ph)))) 512))))

(defun gsvk-xfer-begin (bb pos reg)
  "a host to local transfer begins with registers BITBLTBUF, TRXPOS and TRXREG (the one before is
   dispatched first) -> 0, or 1 when the device does not take it (XFER-ALONE-P): the machine's copy is then
   the one to upload its pages from"
  (declare (type u64 bb pos reg))
  (let ((v *gv*) (n (* (gsf reg 0 12) (gsf reg 32 12))))
    (gsvk-xfer-flush)
    (setf (gv-on v) 0 (gv-bb v) bb (gv-pos v) pos (gv-reg v) reg (gv-total v) n
          (gv-bits v) (gs-psm-bits (gsf bb 56 6)) (gv-p0 v) 0 (gv-got v) 0 (gv-sbit v) 0 (gv-words v) 0)
    (cond ((= n 0) 0)
          ((xfer-alone-p bb pos reg) (setf (gv-on v) 1) 0)
          (t (setf (gv-declined v) (+ (gv-declined v) 1)) 1))))

(defun gsvk-xfer-word (value)
  "the next 64-bit word of the transfer -> 0, or 1 when no transfer is on"
  (declare (type u64 value))
  (let ((v *gv*))
    (when (= (gv-on v) 0)
      (return-from gsvk-xfer-word 1))
    (when (= (gv-words v) +xfer-buffer-words+)
      (gsvk-xfer-flush))
    (setf (aref (gv-buf v) (gv-words v)) value
          (gv-words v) (+ (gv-words v) 1) (gv-got v) (+ (gv-got v) 64))
    0))

(defun gsvk-xfer-flush ()
  "dispatch the pixels the held words complete; the word a pixel not complete begins in stays held"
  (let* ((v *gv*) (n-words (gv-words v)))
    (when (and (= (gv-on v) 1) (> n-words 0))
      (let* ((bits (gv-bits v)) (have (min (gv-total v) (+ (gv-p0 v) (floor (- (gv-got v) (gv-sbit v)) bits))))
             (n (- have (gv-p0 v))))
        (when (> n 0)
          (let ((at (present-raster-block-data (* 8 (+ n-words 1)))) (bb (gv-bb v)) (pos (gv-pos v)))
            (if (= at #xFFFFFFFF)
                (setf (gv-on v) 0)          ; said by PRESENT-RASTER-BLOCK-DATA; the machine's copy has them
                (let* ((psm (gsf bb 56 6)) (kind (gs-psm-kind psm)) (z (gs-psm-z psm)) (s (gs-psm-s psm))
                       (shift (gs-psm-shift psm)) (mask (gs-psm-mask psm)))
                  (dotimes (i n-words)
                    (let ((o (+ at 1024 (* 8 i))) (w (aref (gv-buf v) i)))
                      (host-vkp-put32 o (ldb (byte 32 0) w))
                      (host-vkp-put32 (+ o 4) (ldb (byte 32 32) w))))
                  (bp! at :gx-kind kind) (bp! at :gx-z z) (bp! at :gx-s s) (bp! at :gx-shift shift)
                  (bp! at :gx-mask mask) (bp! at :gx-bits bits) (bp! at :gx-bp (gsf bb 32 14))
                  (bp! at :gx-bw (gsf bb 48 6)) (bp! at :gx-dx (gsf pos 32 11)) (bp! at :gx-dy (gsf pos 48 11))
                  (bp! at :gx-tw (gsf (gv-reg v) 0 12)) (bp! at :gx-p0 (gv-p0 v)) (bp! at :gx-sbit (gv-sbit v))
                  (bp! at :gx-base (present-raster-data-word at)) (bp! at :gx-n n)
                  (present-raster-dispatch (gv-xfer v) at (min n 1024) (floor (+ n 1023) 1024))
                  (setf (gv-dispatches v) (+ (gv-dispatches v) 1) (gv-xfer-pixels v) (+ (gv-xfer-pixels v) n))))))
        (if (or (= (gv-on v) 0) (>= have (gv-total v)))
            (setf (gv-on v) 0 (gv-words v) 0)
            ;; the bits after pixel HAVE: fewer than a pixel's, all in the last word held; it stays, as the
            ;; first word of what comes next
            (let ((left (- (gv-got v) (gv-sbit v) (* (- have (gv-p0 v)) bits))))
              (setf (gv-p0 v) have)
              (if (= left 0)
                  (setf (gv-words v) 0 (gv-got v) 0 (gv-sbit v) 0)
                  (setf (aref (gv-buf v) 0) (aref (gv-buf v) (- n-words 1))
                        (gv-words v) 1 (gv-got v) 64 (gv-sbit v) (- 64 left))))))))
  nil)

;;; ---- the picture -----------------------------------------------------------------------------------

(defun circuit-params (at dispfb n)
  "circuit N's parameters from its DISPFB, into the block at AT"
  (declare (type u32 at) (type u64 dispfb) (type u8 n))
  (let ((psm (gsf dispfb 15 5)))
    (let ((kind (gs-psm-kind psm)) (z (gs-psm-z psm)) (s (gs-psm-s psm)) (shift (gs-psm-shift psm))
          (mask (gs-psm-mask psm)))
      (let ((c (case psm ((#x02 #x0A #x32 #x3A) 1) ((#x01 #x31) 2) (t 0))))
        (if (= n 1)
            (progn (bp! at :gp-bp1 (* 32 (gsf dispfb 0 9))) (bp! at :gp-bw1 (gsf dispfb 9 6))
                   (bp! at :gp-kind1 kind) (bp! at :gp-z1 z) (bp! at :gp-s1 s) (bp! at :gp-shift1 shift)
                   (bp! at :gp-mask1 mask) (bp! at :gp-c1 c)
                   (bp! at :gp-x1 (gsf dispfb 32 11)) (bp! at :gp-y1 (gsf dispfb 43 11)))
            (progn (bp! at :gp-bp2 (* 32 (gsf dispfb 0 9))) (bp! at :gp-bw2 (gsf dispfb 9 6))
                   (bp! at :gp-kind2 kind) (bp! at :gp-z2 z) (bp! at :gp-s2 s) (bp! at :gp-shift2 shift)
                   (bp! at :gp-mask2 mask) (bp! at :gp-c2 c)
                   (bp! at :gp-x2 (gsf dispfb 32 11)) (bp! at :gp-y2 (gsf dispfb 43 11)))))))
  nil)

(defun gsvk-picture (g w h)
  "G's picture, W x H, made on the device into the output image -> its image number, 0 on failure (the
   frame is not ended: the caller shows it, or reads it first)"
  (declare (type gsm g) (type u32 w h))
  (let ((v *gv*))
    (if (or (= (gv-open v) 0) (= w 0) (= h 0))
        0
        (let ((image (present-raster-output w h)))
          (unless (= image 0)
            (gsvk-xfer-flush)
            (let ((at (present-raster-block)) (pmode (aref (gsm-priv g) 0)))
              (bp! at :gp-en1 (ldb (byte 1 0) pmode)) (bp! at :gp-en2 (ldb (byte 1 1) pmode))
              (bp! at :gp-mmod (ldb (byte 1 5) pmode)) (bp! at :gp-alpha (gsf pmode 8 8))
              (circuit-params at (aref (gsm-priv g) 7) 1)
              (circuit-params at (aref (gsm-priv g) 9) 2)
              (present-raster-dispatch (gv-picture v) at w h)
              (setf (gv-dispatches v) (+ (gv-dispatches v) 1))))
          image))))

(defun gsvk-picture-hash (image w h)
  "the 64-bit FNV-1a of the picture IMAGE (W x H) as src/sys/ps2/present.lisp makes it of the CPU's (each
   pixel's R G B bytes), read back: the frame is submitted and waited for"
  (declare (type u32 image w h))
  (present-frame *present*)
  (if (/= (host-vkp-read-image image w h 0 4) 0)
      0
      (progn
        (present-flush *present*)
        (host-vkp-wait)
        (let ((hash #xCBF29CE484222325))
          (declare (type u64 hash))
          (dotimes (i (* w h))
            ;; the image's bytes R G B A: hashed as the CPU's word R << 24 | G << 16 | B << 8 | FF, its top 24 bits
            (let* ((p (host-vkp-get (* 4 i) 4))
                   (rgb (logior (ash (ldb (byte 8 0) p) 16) (ash (ldb (byte 8 8) p) 8) (ldb (byte 8 16) p))))
              (setq hash (wrap 64 (* (logxor hash rgb) #x100000001B3)))))
          hash))))

;;; ---- reading the device's memory back (checks, readbacks) --------------------------------------------

(defun gsvk-read (first n)
  "pages FIRST .. FIRST + N - 1 of the device's memory into the write-back buffer, waited for -> 0, or -1;
   then (gsvk-word i) is word FIRST * 2048 + I"
  (declare (type u32 first n))
  (if (= (gv-open *gv*) 0)
      -1
      (progn (gsvk-xfer-flush)
             (present-raster-read 0 (* 2 first) 1024 (* 2 n)))))

(defun gsvk-word (i)
  "word I of the last GSVK-READ"
  (declare (type u32 i))
  (host-vkp-get (* 4 i) 4))

;;; ---- pages a rectangle of a buffer lies on ----------------------------------------------------------

(defun gsvk-pages-of (pages bp bw psm x0 y0 x1 y1 value)
  "set PAGES' entries (512, one a page) of the pages pixels X0..X1, Y0..Y1 of a buffer lie on to VALUE"
  (declare (type (simple-array (unsigned-byte 8) (512)) pages) (type u32 bp bw x0 y0 x1 y1 value) (type u8 psm))
  (let* ((pw (if (or (= psm #x13) (= psm #x14)) 128 64))
         (ph (case psm ((#x02 #x0A #x32 #x3A #x13) 64) (#x14 128) (t 32)))
         (across (if (= pw 128) (ash bw -1) bw)) (base (ash bp -5)) (two (/= (logand bp 31) 0)))
    (loop for py from (floor y0 ph) to (floor y1 ph) do
      (loop for px from (floor x0 pw) to (floor x1 pw) do
        (let ((p (logand (+ base (* py across) px) 511)))
          (setf (aref pages p) value)
          ;; a buffer that starts within a page reaches into the next one
          (when two (setf (aref pages (logand (+ p 1) 511)) value))))))
  nil)

;;; ---- drawing a primitive the abstract state holds ----------------------------------------------------

(defun gsvk-drawn () (gv-drawn *gv*))

(defun gsvk-page-kind (p)
  "what the device last drew on page P: 0 32- or 24-bit colours, 1 16-bit colours, 2 and 3 depths (32/24, 16)"
  (declare (type u32 p))
  (aref (gv-page-kind *gv*) (logand p 511)))

(defun absdiff (a b)
  (declare (type u32 a b))
  (if (> a b) (- a b) (- b a)))

(defun gsvk-near-kind-p (kind dev ref)
  "are the words DEV and REF of a page last drawn as KIND (GSVK-PAGE-KIND) a float step apart: 32- and 24-bit
   colours each byte within 2, 16-bit colours each 5-bit channel within 1 (the alpha bit either way: an alpha at
   128 may round over), depths within 1 (16-bit ones each half)"
  (declare (type u32 kind dev ref))
  (let ((ok 1))
    (case kind
      (1 (dotimes (h 2)
           (let ((a (ldb (byte 16 (* 16 h)) dev)) (b (ldb (byte 16 (* 16 h)) ref)))
             (dotimes (c 3)
               (when (> (absdiff (ldb (byte 5 (* 5 c)) a) (ldb (byte 5 (* 5 c)) b)) 1) (setq ok 0))))))
      (2 (when (> (absdiff dev ref) 1) (setq ok 0)))
      (3 (dotimes (h 2)
           (when (> (absdiff (ldb (byte 16 (* 16 h)) dev) (ldb (byte 16 (* 16 h)) ref)) 1) (setq ok 0))))
      (t (dotimes (k 4)
           (when (> (absdiff (ldb (byte 8 (* 8 k)) dev) (ldb (byte 8 (* 8 k)) ref)) 2) (setq ok 0)))))
    (= ok 1)))

(defun gsvk-near-p (word dev ref)
  "are the device's word DEV and the reference's REF of local memory word WORD a float step apart (HLE's
   expected difference), by what the device last drew on its page (GSVK-NEAR-KIND-P)"
  (declare (type u32 word dev ref))
  (gsvk-near-kind-p (gsvk-page-kind (ash word -11)) dev ref))
(defun gsvk-bands () (gv-bands *gv*))
(defun gsvk-declined-sampling () (gv-decl-tex *gv*))
(defun gsvk-declined-targets () (gv-decl-fz *gv*))
(defun gsvk-declined-psm () (gv-decl-psm *gv*))

(defun gsvk-pages-needed (want)
  "mark in WANT (512) the pages the last primitive GSVK-DRAW looked at reads or writes: FRAME's, ZBUF's, its
   texels'"
  (declare (type (simple-array (unsigned-byte 8) (512)) want))
  (let ((v *gv*))
    (dotimes (p 512)
      (when (or (= (aref (gv-pages v) p) 1) (= (aref (gv-zpages v) p) 1) (= (aref (gv-tpages v) p) 1))
        (setf (aref want p) 1))))
  nil)

(defun clamp-texel (c size mode lo hi)
  "a texel coordinate range's end C (whole texels) as CLAMP's MODE leaves it: -1 when it may wrap anywhere"
  (declare (type s32 c) (type u32 size mode lo hi))
  (case mode
    (1 (max 0 (min c (- size 1))))
    (2 (max lo (min c hi)))
    (t (if (and (>= c 0) (< c size)) c -1))))

(defun texel-span-begin (v)
  "an empty range of texel coordinates, for TEXEL-SPAN-NOTE"
  (declare (type gsvk v))
  (setf (gv-ru0 v) #x7FFFFFFF (gv-ru1 v) (- #x7FFFFFFF) (gv-rv0 v) #x7FFFFFFF (gv-rv1 v) (- #x7FFFFFFF))
  nil)

(defun texel-span-note (v fst s tt q tw th)
  "a point of the primitive into the range: S TT its U V (12.4) when FST is 1, else its S T, divided by Q"
  (declare (type gsvk v) (type u32 fst tw th) (type single-float s tt q))
  (let* ((qq (if (= q 0.0) 1.0e-30 q))
         (su (if (= fst 1) (ash (floor s) -4)
                 (let ((f (* (/ s qq) (float tw 1.0))))
                   (if (< (abs f) 1.0e6) (floor f) (if (> f 0) 1000000 -1000000)))))
         (sv (if (= fst 1) (ash (floor tt) -4)
                 (let ((f (* (/ tt qq) (float th 1.0))))
                   (if (< (abs f) 1.0e6) (floor f) (if (> f 0) 1000000 -1000000))))))
    (declare (type s32 su sv))
    (setf (gv-ru0 v) (min (gv-ru0 v) su) (gv-ru1 v) (max (gv-ru1 v) su)
          (gv-rv0 v) (min (gv-rv0 v) sv) (gv-rv1 v) (max (gv-rv1 v) sv))
    ;; a Q of no positive value: S / Q is not bounded by the points' values, so any texel may be read
    (when (and (= fst 0) (<= q 0.0))
      (setf (gv-ru0 v) -1000000 (gv-ru1 v) 1000000 (gv-rv0 v) -1000000 (gv-rv1 v) 1000000)))
  nil)

(defun texel-span-end (g v tw th)
  "the range gathered a texel wider, kept within the texture by the wrap modes, or all of the texture when a
   repeat may take it anywhere (or nothing was gathered), into (TU0 TV0 TU1 TV1)"
  (declare (type gfx g) (type gsvk v) (type u32 tw th))
  (let* ((none (> (gv-ru0 v) (gv-ru1 v)))
         (a (clamp-texel (- (gv-ru0 v) 1) tw (wrap-code (gfx-ref g sampler 0 address-u)) (gfx-ref g sampler 0 region-u0)
                         (gfx-ref g sampler 0 region-u1)))
         (b (clamp-texel (+ (gv-ru1 v) 1) tw (wrap-code (gfx-ref g sampler 0 address-u)) (gfx-ref g sampler 0 region-u0)
                         (gfx-ref g sampler 0 region-u1)))
         (c (clamp-texel (- (gv-rv0 v) 1) th (wrap-code (gfx-ref g sampler 0 address-v)) (gfx-ref g sampler 0 region-v0)
                         (gfx-ref g sampler 0 region-v1)))
         (d (clamp-texel (+ (gv-rv1 v) 1) th (wrap-code (gfx-ref g sampler 0 address-v)) (gfx-ref g sampler 0 region-v0)
                         (gfx-ref g sampler 0 region-v1))))
    ;; region repeat maps any coordinate inside the texture's region: all of it
    (if (or none (< a 0) (< b 0) (= (wrap-code (gfx-ref g sampler 0 address-u)) 3))
        (setf (gv-tu0 v) 0 (gv-tu1 v) (- tw 1))
        (setf (gv-tu0 v) (min a b) (gv-tu1 v) (max a b)))
    (if (or none (< c 0) (< d 0) (= (wrap-code (gfx-ref g sampler 0 address-v)) 3))
        (setf (gv-tv0 v) 0 (gv-tv1 v) (- th 1))
        (setf (gv-tv0 v) (min c d) (gv-tv1 v) (max c d))))
  nil)

(defun texel-note-vertex (g v i fst tw th)
  "immediate vertex I into the range (a sprite's coordinates divided by its second vertex's Q)"
  (declare (type gfx g) (type gsvk v) (type u32 i fst tw th))
  (if (= fst 1)
      (texel-span-note v 1 (float (gfx-ref g immediate i u) 1.0) (float (gfx-ref g immediate i v) 1.0) 1.0 tw th)
      (texel-span-note v 0 (gfx-ref g immediate i s) (gfx-ref g immediate i tt) (gfx-ref g immediate i q) tw th))
  nil)

(defun texel-rect (g n tw th)
  "the texels the primitive of N immediate vertices may sample, into (TU0 TV0 TU1 TV1): its vertices'
   coordinates' range a texel wider (a perspective coordinate's extremes are at the vertices), kept within
   the texture by the wrap modes, or all of the texture when a repeat may take it anywhere"
  (declare (type gfx g) (type u32 n tw th))
  (let ((v *gv*) (fst (- 1 (gfx-ref g coordinates perspective))))
    (texel-span-begin v)
    (dotimes (i n)
      (if (and (= n 2) (= fst 0))
          (texel-span-note v 0 (gfx-ref g immediate i s) (gfx-ref g immediate i tt) (gfx-ref g immediate 1 q) tw th)
          (texel-note-vertex g v i fst tw th)))
    (texel-span-end g v tw th))
  nil)
(defun gsvk-declined () (gv-declined-draws *gv*))
(defun gsvk-drawn-x0 () (gv-dx0 *gv*)) (defun gsvk-drawn-y0 () (gv-dy0 *gv*))
(defun gsvk-drawn-x1 () (gv-dx1 *gv*)) (defun gsvk-drawn-y1 () (gv-dy1 *gv*))
(defun gsvk-drawn-fbp () (gv-fbp *gv*)) (defun gsvk-drawn-fbw () (gv-fbw *gv*)) (defun gsvk-drawn-fpsm () (gv-fpsm *gv*))
(defun gsvk-drawn-zbp () (gv-zbp *gv*)) (defun gsvk-drawn-zpsm () (gv-zpsm *gv*)) (defun gsvk-drawn-z () (gv-zw *gv*))

(defun psm-of (format layout)
  "the GS's PSM of a buffer of texel FORMAT and LAYOUT (the inverse of draw.lisp's GS-PSM-FORMAT and -LAYOUT)"
  (declare (type u32 format layout))
  (cond ((= format (texfmt-code a8b8g8r8)) #x00) ((= format (texfmt-code x8b8g8r8)) #x01)
        ((= format (texfmt-code a1b5g5r5)) (if (= layout (gfx-code texture-layout gs-swizzle-s)) #x0A #x02))
        ((= format (texfmt-code index8)) #x13) ((= format (texfmt-code index4)) #x14)
        ((= format (texfmt-code index8h)) #x1B) ((= format (texfmt-code index4hl)) #x24)
        ((= format (texfmt-code index4hh)) #x2C) ((= format (texfmt-code d32)) #x30)
        ((= format (texfmt-code x8d24)) #x31)
        (t (if (= layout (gfx-code texture-layout gs-swizzle-zs)) #x3A #x32))))

(defun compare-code (op table)
  "TABLE 0: ATST's number of a compare op (0 never .. 7 not-equal); 1: ZTST's (0 never, 1 always, 2 gequal, 3 greater)"
  (declare (type u32 op) (type u8 table))
  (if (= table 1)
      (cond ((= op (gfx-code compare-op never)) 0) ((= op (gfx-code compare-op always)) 1)
            ((= op (gfx-code compare-op greater-or-equal)) 2) (t 3))
      (cond ((= op (gfx-code compare-op never)) 0) ((= op (gfx-code compare-op always)) 1)
            ((= op (gfx-code compare-op less)) 2) ((= op (gfx-code compare-op less-or-equal)) 3)
            ((= op (gfx-code compare-op equal)) 4) ((= op (gfx-code compare-op greater-or-equal)) 5)
            ((= op (gfx-code compare-op greater)) 6) (t 7))))

(defun wrap-code (m)
  (declare (type u32 m))
  (cond ((= m (gfx-code address-mode repeat)) 0) ((= m (gfx-code address-mode clamp-to-edge)) 1)
        ((= m (gfx-code address-mode region-clamp)) 2) (t 3)))

(defmacro pv! (at name value)
  "parameter NAME of the primitive's parameters (AT names the block they go to, at its dispatch)"
  (declare (ignorable at))
  `(setf (aref (gv-sh *gv*) (sx-param-index ,name)) (wrap 32 ,value)))

(defun gsvk-draw (gs)
  "draw the primitive GS's abstract state holds (GS-STATE), as the reference would -> 1 drawn (or nothing
   to draw), 0 declined: a primitive that samples pages it writes, or writes FRAME and ZBUF on a page they
   share (the reference's pixel order decides those, which parallel invocations do not keep), but a sprite
   or a triangle where that happens only between bands of FRAME's page rows, drawn band after band"
  (declare (type gsm gs))
  (let* ((v *gv*) (g (gsm-gfx gs)) (n (gfx-ref g immediate count)) (top (gfx-ref g primitive topology))
         (fpsm (psm-of (gfx-ref g color-target 0 format) (gfx-ref g attachment 0 layout)))
         (zpsm (psm-of (gfx-ref g depth-target format) (gfx-ref g depth-attachment layout)))
         (fbp (floor (gfx-ref g attachment 0 address) 256)) (fbw (floor (gfx-ref g attachment 0 pitch) 64))
         (zbp (floor (gfx-ref g depth-attachment address) 256))
         (zte (gfx-ref g depth test)) (zw (if (and (= zte 1) (= (gfx-ref g depth write) 1)) 1 0))
         (tme (gfx-ref g texture 0 enable))
         (tpsm (psm-of (gfx-ref g texture 0 format) (gfx-ref g texture 0 layout)))
         (tbp (floor (gfx-ref g texture 0 address) 256)) (tbw (floor (gfx-ref g texture 0 pitch) 64))
         (tw (gfx-ref g texture 0 width)) (th (gfx-ref g texture 0 height))
         (scx0 (gfx-ref g scissor 0 x)) (scy0 (gfx-ref g scissor 0 y))
         (scx1 (- (+ scx0 (gfx-ref g scissor 0 width)) 1)) (scy1 (- (+ scy0 (gfx-ref g scissor 0 height)) 1))
         (x0 #x7FFFFFFF) (y0 #x7FFFFFFF) (x1 (- #x7FFFFFFF)) (y1 (- #x7FFFFFFF)) (pages (gv-pages v)))
    (declare (type s32 x0 y0 x1 y1 scx0 scy0 scx1 scy1))
    (when (= (gv-open v) 0) (return-from gsvk-draw 0))
    ;; the pixels it may write: its vertices' box a pixel wider each way, within the scissor
    (dotimes (i n)
      (setq x0 (min x0 (gfx-ref g immediate i x)) x1 (max x1 (gfx-ref g immediate i x))
            y0 (min y0 (gfx-ref g immediate i y)) y1 (max y1 (gfx-ref g immediate i y))))
    (let ((px0 (max scx0 (- (ash x0 -4) 1))) (px1 (min scx1 (+ (ash x1 -4) 1)))
          (py0 (max scy0 (- (ash y0 -4) 1))) (py1 (min scy1 (+ (ash y1 -4) 1))))
      (when (or (> px0 px1) (> py0 py1) (= n 0))
        (setf (gv-dx0 v) 1 (gv-dx1 v) 0)
        (return-from gsvk-draw 1))
      (setf (gv-dx0 v) px0 (gv-dy0 v) py0 (gv-dx1 v) px1 (gv-dy1 v) py1 (gv-fbp v) fbp (gv-fbw v) fbw
            (gv-fpsm v) fpsm (gv-zbp v) zbp (gv-zpsm v) zpsm (gv-zw v) zw)
      ;; what the reference's order decides: its texture's pages among those it writes, FRAME's among ZBUF's
      (let ((zp (gv-zpages v)) (tp (gv-tpages v)) (clash 0))
        (dotimes (p 512) (setf (aref pages p) 0 (aref zp p) 0 (aref tp p) 0))
        (gsvk-pages-of pages fbp fbw fpsm px0 py0 px1 py1 1)
        (when (= zw 1) (gsvk-pages-of zp zbp fbw zpsm px0 py0 px1 py1 1))
        (when (= tme 1)
          (texel-rect g n tw th)
          (gsvk-pages-of tp tbp tbw tpsm (gv-tu0 v) (gv-tv0 v) (gv-tu1 v) (gv-tv1 v) 1))
        (dotimes (p 512)
          (when (and (= (aref tp p) 1) (or (= (aref pages p) 1) (= (aref zp p) 1)))
            (setq clash 1))
          (when (and (= clash 0) (= (aref pages p) 1) (= (aref zp p) 1))
            (setq clash 2)))
        ;; a PSM the GS has no such format for: GS-STATE says it as d16 in the plain layout, which no Z
        ;; format has; the reference reads it as words, which the device does not know to do
        (when (or (and (= (gfx-ref g color-target 0 format) (texfmt-code d16))
                       (= (gfx-ref g attachment 0 layout) (gfx-code texture-layout gs-swizzle)))
                  (and (= zte 1) (= (gfx-ref g depth-target format) (texfmt-code d16))
                       (= (gfx-ref g depth-attachment layout) (gfx-code texture-layout gs-swizzle))))
          (setq clash 3))
        (setf (gv-banded v) 0)
        ;; a sprite or a triangle whose pages meet only between its rows' bands: drawn band after band, as the
        ;; reference walks its rows, the order between them kept
        (when (and (or (= clash 1) (= clash 2))
                   (or (and (= top (gfx-code topology rectangle-list))
                            (= (sprite-bands-safe-p g v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm th px0 py0 px1 py1) 1))
                       (and (= top (gfx-code topology triangle-list))
                            (= (triangle-bands-safe-p g v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm tw th
                                                      px0 py0 px1 py1)
                               1))))
          (setf (gv-banded v) 1)
          (setq clash 0))
        (unless (= clash 0)
          ;; the bands' test left a band's texels: the message names the primitive's
          (when (= tme 1) (texel-rect g n tw th))
          (setf (gv-declined-draws v) (+ (gv-declined-draws v) 1))
          (case clash
            (1 (setf (gv-decl-tex v) (+ (gv-decl-tex v) 1)))
            (2 (setf (gv-decl-fz v) (+ (gv-decl-fz v) 1)))
            (t (setf (gv-decl-psm v) (+ (gv-decl-psm v) 1))))
          ;; the first of each reason said once, with what it named
          (when (or (and (= clash 1) (= (gv-decl-tex v) 1)) (and (= clash 2) (= (gv-decl-fz v) 1))
                    (and (= clash 3) (= (gv-decl-psm v) 1)))
            (host-write-string (case clash (1 "gsvk: a primitive samples pages it writes")
                                 (2 "gsvk: a primitive writes FRAME and ZBUF on a shared page")
                                 (t "gsvk: a primitive names a PSM with no format")))
            (host-write-string " (the reference draws such ones; this one said once): pixels ")
            (host-write-udec px0) (host-write-string ",") (host-write-udec py0) (host-write-string " to ")
            (host-write-udec px1) (host-write-string ",") (host-write-udec py1)
            (host-write-string ", FRAME block ") (host-write-udec fbp) (host-write-string " width ") (host-write-udec fbw)
            (host-write-string " psm ") (host-write-hex fpsm 2)
            (host-write-string ", ZBUF block ") (host-write-udec zbp) (host-write-string " psm ") (host-write-hex zpsm 2)
            (host-write-string " written ") (host-write-udec zw)
            (host-write-string ", texture block ") (host-write-udec tbp) (host-write-string " width ") (host-write-udec tbw)
            (host-write-string " psm ") (host-write-hex tpsm 2) (host-write-string " texels ")
            (host-write-udec (gv-tu0 v)) (host-write-string ",") (host-write-udec (gv-tv0 v)) (host-write-string " to ")
            (host-write-udec (gv-tu1 v)) (host-write-string ",") (host-write-udec (gv-tv1 v))
            (host-write-string (if (= tme 1) "" " (not textured)")) (host-newline))
          (return-from gsvk-draw 0)))
      (gsvk-pages-of (gv-page-kind v) fbp fbw fpsm px0 py0 px1 py1
                     (case fpsm ((#x02 #x0A) 1) ((#x32 #x3A) 3) ((#x30 #x31) 2) (t 0)))
      (when (= zw 1)
        (gsvk-pages-of (gv-page-kind v) zbp fbw zpsm px0 py0 px1 py1 (if (or (= zpsm #x32) (= zpsm #x3A)) 3 2)))
      (gsvk-xfer-flush)
      (let* ((at 0) (indexed (if (= (gfx-ref g texture 0 clut-format) 0) 0 1))
             (dimx-lo 0) (dimx-hi 0))
        (declare (type u32 dimx-lo dimx-hi))
        (dotimes (k 8)
          (setq dimx-lo (logior dimx-lo (ash (logand (gfx-ref g dither-matrix k value) 7) (* 4 k)))
                dimx-hi (logior dimx-hi (ash (logand (gfx-ref g dither-matrix (+ k 8) value) 7) (* 4 k)))))
        (setf (gv-clut-on v) (if (and (= tme 1) (= indexed 1)) 1 0))
        (when (= (gv-clut-on v) 1)
          (dotimes (i 256) (setf (aref (gv-shc v) i) (gfx-ref g clut i value))))
        (pv! at :gd-fbp fbp) (pv! at :gd-fbw fbw) (pv! at :gd-fkind (gs-psm-kind fpsm)) (pv! at :gd-fs (gs-psm-s fpsm))
        (pv! at :gd-fpsm fpsm) (pv! at :gd-fbmsk (lognot (gfx-ref g blend 0 write-bits)))
        (pv! at :gd-zbp zbp) (pv! at :gd-zkind (gs-psm-kind zpsm)) (pv! at :gd-zs (gs-psm-s zpsm)) (pv! at :gd-zpsm zpsm)
        (pv! at :gd-zwrite (gfx-ref g depth write)) (pv! at :gd-zte zte)
        (pv! at :gd-ztst (compare-code (gfx-ref g depth compare) 1))
        (pv! at :gd-ate (gfx-ref g alpha-test enable)) (pv! at :gd-atst (compare-code (gfx-ref g alpha-test compare) 0))
        (pv! at :gd-aref (floor (+ (* (gfx-ref g alpha-test reference) 255.0) 0.5))) (pv! at :gd-afail (gfx-ref g alpha-test fail))
        (pv! at :gd-date (gfx-ref g mask-bit test)) (pv! at :gd-datm (gfx-ref g mask-bit pass))
        (pv! at :gd-abe (gfx-ref g combine enable)) (pv! at :gd-ba (gfx-ref g combine a)) (pv! at :gd-bb (gfx-ref g combine b))
        (pv! at :gd-bc (gfx-ref g combine c)) (pv! at :gd-bd (gfx-ref g combine d)) (pv! at :gd-bfix (gfx-ref g combine fixed))
        (pv! at :gd-pabe (if (= (gfx-ref g combine select) (gfx-code combine-select all)) 0 1))
        (pv! at :gd-fba (gfx-ref g mask-bit force)) (pv! at :gd-clamp (gfx-ref g combine clamp))
        (pv! at :gd-dthe (gfx-ref g raster dither)) (pv! at :gd-dimx-lo dimx-lo) (pv! at :gd-dimx-hi dimx-hi)
        (pv! at :gd-fge (gfx-ref g fog enable))
        (pv! at :gd-fogcol (logior (gfx-ref g fog r) (ash (gfx-ref g fog g) 8) (ash (gfx-ref g fog b) 16)))
        (pv! at :gd-tme tme) (pv! at :gd-tfx (gfx-ref g texture 0 function)) (pv! at :gd-tcc (gfx-ref g texture 0 use-alpha))
        (pv! at :gd-tbp tbp) (pv! at :gd-tbw tbw) (pv! at :gd-tkind (gs-psm-kind tpsm)) (pv! at :gd-tz (gs-psm-z tpsm))
        (pv! at :gd-ts (gs-psm-s tpsm)) (pv! at :gd-tshift (gs-psm-shift tpsm)) (pv! at :gd-tmask (gs-psm-mask tpsm))
        (pv! at :gd-tpsm tpsm) (pv! at :gd-tw tw) (pv! at :gd-th th)
        (pv! at :gd-cpsm (if (= (gfx-ref g texture 0 clut-format) (texfmt-code a8b8g8r8)) 0 2))
        (pv! at :gd-csa (floor (gfx-ref g texture 0 clut-offset) 16))
        (pv! at :gd-wms (wrap-code (gfx-ref g sampler 0 address-u))) (pv! at :gd-wmt (wrap-code (gfx-ref g sampler 0 address-v)))
        (pv! at :gd-minu (gfx-ref g sampler 0 region-u0)) (pv! at :gd-maxu (gfx-ref g sampler 0 region-u1))
        (pv! at :gd-minv (gfx-ref g sampler 0 region-v0)) (pv! at :gd-maxv (gfx-ref g sampler 0 region-v1))
        (pv! at :gd-ta0 (gfx-ref g texture 0 alpha0)) (pv! at :gd-ta1 (gfx-ref g texture 0 alpha1))
        (pv! at :gd-aem (gfx-ref g texture 0 black-clear)) (pv! at :gd-fst (- 1 (gfx-ref g coordinates perspective)))
        (pv! at :gd-iip (if (= (gfx-ref g raster shade-model) (gfx-code shade-model smooth)) 1 0))
        (pv! at :gd-mmag (if (= (gfx-ref g sampler 0 mag-filter) (gfx-code filter linear)) 1 0))
        (pv! at :gd-scx0 scx0) (pv! at :gd-scx1 scx1) (pv! at :gd-scy0 scy0) (pv! at :gd-scy1 scy1)
        (pv! at :gd-scanmsk (gfx-ref g raster line-skip))
        (pv! at :pv-tw16 (f32-bits (float (* 16 tw) 1.0))) (pv! at :pv-th16 (f32-bits (float (* 16 th) 1.0)))
        (draw-primitive v g at top n scx0 scy0 scx1 scy1)))))

(defun put-vertex (at g dst src)
  "immediate vertex SRC of the state G as the primitive's vertex DST (0..2) (AT: as PV!)"
  (declare (type u32 at dst src) (type gfx g) (ignorable at))
  (let ((sh (gv-sh *gv*)))
    ;; the vertex words in DEFINE-SX-PARAMS's order: x0 y0 x1 y1 x2 y2, then z0 z1 z2, c0 c1 c2 ...
    (setf (aref sh (+ (sx-param-index :pv-x0) (* 2 dst))) (wrap 32 (gfx-ref g immediate src x))
          (aref sh (+ (sx-param-index :pv-y0) (* 2 dst))) (wrap 32 (gfx-ref g immediate src y))
          (aref sh (+ (sx-param-index :pv-z0) dst)) (gfx-ref g immediate src z)
          (aref sh (+ (sx-param-index :pv-c0) dst)) (gfx-ref g immediate src color)
          (aref sh (+ (sx-param-index :pv-f0) dst)) (gfx-ref g immediate src fog)
          (aref sh (+ (sx-param-index :pv-u0) dst)) (wrap 32 (gfx-ref g immediate src u))
          (aref sh (+ (sx-param-index :pv-v0) dst)) (wrap 32 (gfx-ref g immediate src v))
          (aref sh (+ (sx-param-index :pv-s0) dst)) (f32-bits (gfx-ref g immediate src s))
          (aref sh (+ (sx-param-index :pv-t0) dst)) (f32-bits (gfx-ref g immediate src tt))
          (aref sh (+ (sx-param-index :pv-q0) dst)) (f32-bits (gfx-ref g immediate src q))))
  nil)

(defun page-h (psm)
  "the height in pixels of a page of format PSM"
  (declare (type u8 psm))
  (case psm ((#x02 #x0A #x32 #x3A #x13) 64) (#x14 128) (t 32)))

(defun band-pages-meet-p (v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm px0 r px1 e)
  "1 when pixel rows R..E (columns PX0..PX1) write a page that they also sample (the texels TU0..TV1) or
   write as both FRAME and ZBUF, where the reference's order of pixels within the rows would decide"
  (declare (type gsvk v) (type u32 fbp fbw zbp zw tme tbp tbw) (type u8 fpsm zpsm tpsm) (type s32 px0 r px1 e))
  (let ((bp (gv-bp v)) (bz (gv-bz v)) (bt (gv-bt v)) (meet 0))
    (dotimes (p 512) (setf (aref bp p) 0 (aref bz p) 0 (aref bt p) 0))
    (gsvk-pages-of bp fbp fbw fpsm px0 r px1 e 1)
    (when (= zw 1) (gsvk-pages-of bz zbp fbw zpsm px0 r px1 e 1))
    (when (= tme 1) (gsvk-pages-of bt tbp tbw tpsm (gv-tu0 v) (gv-tv0 v) (gv-tu1 v) (gv-tv1 v) 1))
    (dotimes (p 512)
      (when (or (and (= (aref bt p) 1) (or (= (aref bp p) 1) (= (aref bz p) 1)))
                (and (= (aref bp p) 1) (= (aref bz p) 1)))
        (setq meet 1)))
    meet))

(defun sprite-bands-safe-p (g v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm th px0 py0 px1 py1)
  "1 when the sprite's FRAME, ZBUF and texel pages meet only between bands of FRAME's page rows (rows PY0..PY1,
   the texel rows each band samples from the sprite's V by its rows, as GS-SPRITE maps them, a texel wider), 0
   when they meet within a band, where the reference's order of pixels in a row would decide"
  (declare (type gfx g) (type gsvk v) (type u32 fbp fbw zbp zw tme tbp tbw th) (type u8 fpsm zpsm tpsm)
           (type s32 px0 py0 px1 py1))
  (let* ((fst (- 1 (gfx-ref g coordinates perspective)))
         (ya (gfx-ref g immediate 0 y)) (yb (gfx-ref g immediate 1 y)) (q1 (max 1.0e-30 (gfx-ref g immediate 1 q)))
         (va (if (= fst 1) (float (gfx-ref g immediate 0 v) 1.0) (/ (gfx-ref g immediate 0 tt) q1)))
         (vb (if (= fst 1) (float (gfx-ref g immediate 1 v) 1.0) (/ (gfx-ref g immediate 1 tt) q1)))
         (y0 (min ya yb)) (y1 (max ya yb)) (v0 (if (<= ya yb) va vb)) (v1 (if (<= ya yb) vb va))
         (dy (float (max 1 (- y1 y0)) 1.0)) (ph (page-h fpsm)) (r py0) (ok 1))
    (declare (type s32 ya yb y0 y1 r) (type single-float va vb v0 v1 dy q1))
    (loop while (and (= ok 1) (<= r py1)) do
      (let* ((e (min py1 (- (* ph (+ 1 (floor r ph))) 1))))
        (when (= tme 1) (sprite-band-texel-rows g v v0 v1 y0 dy fst th r e))
        (when (= (band-pages-meet-p v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm px0 r px1 e) 1)
          (setq ok 0))
        (setq r (+ e 1))))
    ok))

(defun triangle-point (g v fst a b y tw th)
  "the point of the triangle's edge from immediate vertex A to B at Y (12.4, strictly between their Ys) into
   the texel range: the coordinates are affine along the edge, a perspective one's S, T and Q each"
  (declare (type gfx g) (type gsvk v) (type u32 fst a b tw th) (type s32 y))
  (let* ((ya (gfx-ref g immediate a y)) (yb (gfx-ref g immediate b y))
         (k (/ (float (- y ya) 1.0) (float (- yb ya) 1.0))))
    (declare (type s32 ya yb) (type single-float k))
    (if (= fst 1)
        (let ((ua (float (gfx-ref g immediate a u) 1.0)) (va (float (gfx-ref g immediate a v) 1.0)))
          (texel-span-note v 1 (+ ua (* k (- (float (gfx-ref g immediate b u) 1.0) ua)))
                           (+ va (* k (- (float (gfx-ref g immediate b v) 1.0) va))) 1.0 tw th))
        (let ((sa (gfx-ref g immediate a s)) (ta (gfx-ref g immediate a tt)) (qa (gfx-ref g immediate a q)))
          (texel-span-note v 0 (+ sa (* k (- (gfx-ref g immediate b s) sa))) (+ ta (* k (- (gfx-ref g immediate b tt) ta)))
                           (+ qa (* k (- (gfx-ref g immediate b q) qa))) tw th))))
  nil)

(defun triangle-band-texels (g v r e tw th)
  "the texels pixel rows R..E of the triangle sample, into TU0..TV1: the coordinates' range over its part
   between rows R - 1 and E + 1 (its corners: the vertices within, the edges' crossings of the two rows; an
   affine coordinate's extremes, and a perspective one's where Q stays positive, are at the corners), a texel
   wider, kept by the wrap modes"
  (declare (type gfx g) (type gsvk v) (type s32 r e) (type u32 tw th))
  (let ((fst (- 1 (gfx-ref g coordinates perspective))) (lo (* 16 (- r 1))) (hi (* 16 (+ e 1))))
    (declare (type s32 lo hi))
    (texel-span-begin v)
    (dotimes (i 3)
      (let ((y (gfx-ref g immediate i y)))
        (when (and (>= y lo) (<= y hi)) (texel-note-vertex g v i fst tw th))))
    (dotimes (i 3)
      (let* ((a i) (b (if (= i 2) 0 (+ i 1))) (ya (gfx-ref g immediate a y)) (yb (gfx-ref g immediate b y)))
        (declare (type s32 ya yb))
        (when (or (and (< ya lo) (< lo yb)) (and (< yb lo) (< lo ya))) (triangle-point g v fst a b lo tw th))
        (when (or (and (< ya hi) (< hi yb)) (and (< yb hi) (< hi ya))) (triangle-point g v fst a b hi tw th))))
    (texel-span-end g v tw th))
  nil)

(defun triangle-bands-safe-p (g v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm tw th px0 py0 px1 py1)
  "1 when the triangle's FRAME, ZBUF and texel pages meet only between bands of FRAME's page rows (rows
   PY0..PY1, each band's texels from TRIANGLE-BAND-TEXELS), 0 when they meet within a band"
  (declare (type gfx g) (type gsvk v) (type u32 fbp fbw zbp zw tme tbp tbw tw th) (type u8 fpsm zpsm tpsm)
           (type s32 px0 py0 px1 py1))
  (let ((ph (page-h fpsm)) (r py0) (ok 1))
    (declare (type s32 r))
    (loop while (and (= ok 1) (<= r py1)) do
      (let ((e (min py1 (- (* ph (+ 1 (floor r ph))) 1))))
        (when (= tme 1) (triangle-band-texels g v r e tw th))
        (when (= (band-pages-meet-p v fbp fbw fpsm zbp zpsm zw tme tbp tbw tpsm px0 r px1 e) 1)
          (setq ok 0))
        (setq r (+ e 1))))
    ok))

(defun sprite-texel-row (pr v0 v1 y0 dy fst th)
  "the texel row GS-SPRITE samples at pixel row PR"
  (declare (type s32 pr y0) (type single-float v0 v1 dy) (type u32 fst th))
  (let ((tv (+ v0 (* (- v1 v0) (/ (float (- (* pr 16) y0) 1.0) dy)))))
    ;; past 2^30 sixteenths held there, unordered 0 (GS-TEXEL-FLOOR)
    (if (= fst 1)
        (ash (floor tv) -4)
        (let ((t16 (* tv (float (* 16 th) 1.0))))
          (cond ((< (abs t16) 1073741824.0) (floor (* tv (float th 1.0))))
                ((> t16 0.0) #x4000000)
                ((< t16 0.0) #x-4000000)
                (t 0))))))

(defun sprite-band-texel-rows (g v v0 v1 y0 dy fst th r e)
  "the texel rows pixel rows R..E of a sprite sample (V0 V1 its coordinates at rows Y0 and Y0 + DY, 12.4),
   a texel wider, kept by the wrap mode, into TV0 TV1 (all of the texture when a repeat may take it anywhere)"
  (declare (type gfx g) (type gsvk v) (type single-float v0 v1 dy) (type s32 y0 r e) (type u32 fst th))
  (progn
    (let* ((a (sprite-texel-row r v0 v1 y0 dy fst th)) (b (sprite-texel-row e v0 v1 y0 dy fst th))
           (mode (wrap-code (gfx-ref g sampler 0 address-v)))
           (lo (clamp-texel (- (min a b) 1) th mode (gfx-ref g sampler 0 region-v0) (gfx-ref g sampler 0 region-v1)))
           (hi (clamp-texel (+ (max a b) 1) th mode (gfx-ref g sampler 0 region-v0) (gfx-ref g sampler 0 region-v1))))
      (if (or (< lo 0) (< hi 0) (= mode 3))
          (setf (gv-tv0 v) 0 (gv-tv1 v) (- th 1))
          (setf (gv-tv0 v) (min lo hi) (gv-tv1 v) (max lo hi)))))
  nil)

(defun top-left-p (ax ay bx by)
  "draw.lisp's GS-TOP-LEFT-P"
  (declare (type s32 ax ay bx by))
  (or (and (= ay by) (> bx ax)) (> ay by)))

(defun draw-primitive (v g at top n scx0 scy0 scx1 scy1)
  "the set-up of the reference's GS-SPRITE, GS-TRIANGLE, GS-LINE or the point, and the dispatch -> 1"
  (declare (type gsvk v) (type gfx g) (type u32 at top n) (type s32 scx0 scy0 scx1 scy1))
  (dotimes (i n) (put-vertex at g i i))
  (cond
    ((= top (gfx-code topology rectangle-list))
     (let* ((fst (- 1 (gfx-ref g coordinates perspective)))
            (x0 (gfx-ref g immediate 0 x)) (y0 (gfx-ref g immediate 0 y)) (x1 (gfx-ref g immediate 1 x))
            (y1 (gfx-ref g immediate 1 y)) (q1 (max 1.0e-30 (gfx-ref g immediate 1 q)))
            (u0 (if (= fst 1) (float (gfx-ref g immediate 0 u) 1.0) (/ (gfx-ref g immediate 0 s) q1)))
            (v0 (if (= fst 1) (float (gfx-ref g immediate 0 v) 1.0) (/ (gfx-ref g immediate 0 tt) q1)))
            (u1 (if (= fst 1) (float (gfx-ref g immediate 1 u) 1.0) (/ (gfx-ref g immediate 1 s) q1)))
            (v1 (if (= fst 1) (float (gfx-ref g immediate 1 v) 1.0) (/ (gfx-ref g immediate 1 tt) q1))))
       (declare (type s32 x0 y0 x1 y1) (type single-float q1 u0 v0 u1 v1))
       (when (> x0 x1) (let ((tx x0) (tu u0)) (setq x0 x1 x1 tx u0 u1 u1 tu)))
       (when (> y0 y1) (let ((ty y0) (tv v0)) (setq y0 y1 y1 ty v0 v1 v1 tv)))
       (let ((px0 (max scx0 (ash (+ x0 15) -4))) (px1 (min (+ 1 scx1) (ash (+ x1 15) -4)))
             (py0 (max scy0 (ash (+ y0 15) -4))) (py1 (min (+ 1 scy1) (ash (+ y1 15) -4))))
         (when (and (< px0 px1) (< py0 py1))
           (pv! at :pv-x0 x0) (pv! at :pv-y0 y0) (pv! at :pv-x1 x1) (pv! at :pv-y1 y1)
           (pv! at :pv-fu0 (f32-bits u0)) (pv! at :pv-fu1 (f32-bits u1)) (pv! at :pv-fv0 (f32-bits v0))
           (pv! at :pv-fv1 (f32-bits v1)) (pv! at :pv-fdx (f32-bits (float (max 1 (- x1 x0)) 1.0)))
           (pv! at :pv-fdy (f32-bits (float (max 1 (- y1 y0)) 1.0)))
           (pv! at :gd-ox px0)
           (if (= (gv-banded v) 0)
               (progn (pv! at :gd-oy py0) (dispatch v (gv-sprite v) at (- px1 px0) (- py1 py0)))
               ;; in the bands of FRAME's page rows, top first: the reference's row order between them
               (let ((ph (page-h (gv-fpsm v))) (r py0))
                 (declare (type s32 r))
                 (loop while (< r py1) do
                   (let ((e (min py1 (* ph (+ 1 (floor r ph))))))
                     (pv! at :gd-oy r)
                     (dispatch v (gv-sprite v) at (- px1 px0) (- e r))
                     (setf (gv-bands v) (+ (gv-bands v) 1))
                     (setq r e)))))))))
    ((= top (gfx-code topology triangle-list))
     (let* ((ax (gfx-ref g immediate 0 x)) (ay (gfx-ref g immediate 0 y)) (i1 1) (i2 2)
            (area (- (* (- (gfx-ref g immediate 1 x) ax) (- (gfx-ref g immediate 2 y) ay))
                     (* (- (gfx-ref g immediate 1 y) ay) (- (gfx-ref g immediate 2 x) ax)))))
       (declare (type s64 area) (type u8 i1 i2))
       (unless (= area 0)
         (when (< area 0) (setq i1 2 i2 1 area (- area)))
         (put-vertex at g 1 i1) (put-vertex at g 2 i2)
         (let* ((x0 ax) (y0 ay) (x1 (gfx-ref g immediate i1 x)) (y1 (gfx-ref g immediate i1 y))
                (x2 (gfx-ref g immediate i2 x)) (y2 (gfx-ref g immediate i2 y))
                (bx0 (max scx0 (ash (+ (min x0 x1 x2) 15) -4))) (bx1 (min scx1 (ash (max x0 x1 x2) -4)))
                (by0 (max scy0 (ash (+ (min y0 y1 y2) 15) -4))) (by1 (min scy1 (ash (max y0 y1 y2) -4))))
           (declare (type s32 x0 y0 x1 y1 x2 y2))
           (when (and (<= bx0 bx1) (<= by0 by1))
             (pv! at :pv-tl0 (if (top-left-p x1 y1 x2 y2) 1 0)) (pv! at :pv-tl1 (if (top-left-p x2 y2 x0 y0) 1 0))
             (pv! at :pv-tl2 (if (top-left-p x0 y0 x1 y1) 1 0))
             (pv! at :pv-area-lo (ldb (byte 32 0) area)) (pv! at :pv-area-hi (ldb (byte 32 32) area))
             ;; flat: the kicking vertex's colour, the last queued, before the winding's swap (GS-TRIANGLE)
             (pv! at :pv-cf (gfx-ref g immediate 2 color))
             (pv! at :gd-ox bx0)
             (if (= (gv-banded v) 0)
                 (progn (pv! at :gd-oy by0) (dispatch v (gv-triangle v) at (+ 1 (- bx1 bx0)) (+ 1 (- by1 by0))))
                 ;; in the bands of FRAME's page rows, top first, as the sprite's
                 (let ((ph (page-h (gv-fpsm v))) (r by0))
                   (declare (type s32 r))
                   (loop while (<= r by1) do
                     (let ((e (min by1 (- (* ph (+ 1 (floor r ph))) 1))))
                       (pv! at :gd-oy r)
                       (dispatch v (gv-triangle v) at (+ 1 (- bx1 bx0)) (+ 1 (- e r)))
                       (setf (gv-bands v) (+ (gv-bands v) 1))
                       (setq r (+ e 1)))))))))))
    ((= top (gfx-code topology line-list))
     (let ((steps (max 1 (ash (max (abs (- (gfx-ref g immediate 1 x) (gfx-ref g immediate 0 x)))
                                   (abs (- (gfx-ref g immediate 1 y) (gfx-ref g immediate 0 y))))
                              -4))))
       (pv! at :pv-n steps)
       (dispatch v (gv-line v) at steps 1)))
    (t
     (pv! at :pv-n 0)
     (dispatch v (gv-line v) at 1 1)))
  (setf (gv-drawn v) (+ (gv-drawn v) 1))
  1)

(defun dispatch (v pipeline at w h)
  "PIPELINE over W x H invocations with a block of the primitive's parameters (and its CLUT) -> 1, or 0 when
   the upload space has no room (said by PRESENT-RASTER-BLOCK-DATA)"
  (declare (type gsvk v) (type u64 pipeline) (type u32 at w h) (ignorable at))
  (let ((b (present-raster-block-data 1024)) (sh (gv-sh v)))
    (when (= b #xFFFFFFFF) (return-from dispatch 0))
    (setf (aref sh (sx-param-index :gd-clut)) (present-raster-data-word b))
    (loop for i from 5 to (sx-param-index :pv-th16) do (host-vkp-put32 (+ b (* 4 i)) (aref sh i)))
    (when (= (gv-clut-on v) 1)
      (dotimes (i 256) (host-vkp-put32 (+ b 1024 (* 4 i)) (aref (gv-shc v) i))))
    (present-raster-dispatch pipeline b w h)
    (setf (gv-dispatches v) (+ (gv-dispatches v) 1)))
  1)
