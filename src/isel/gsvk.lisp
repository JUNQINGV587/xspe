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
  (:export #:gsvk-open #:gsvk-open-p #:gsvk-upload-pages #:gsvk-xfer-begin #:gsvk-xfer-word #:gsvk-xfer-flush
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

;;; ---- the pair's state ------------------------------------------------------------------------------

(defconstant +xfer-buffer-words+ 524288)  ; 4 MiB of a transfer's words held before they go to the device

(defstruct (gsvk (:conc-name gv-))
  (open 0 :type u8)
  (xfer 0 :type u64) (picture 0 :type u64)                          ; pipelines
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

(defun gsvk-open ()
  "the local memory on the device and the shaders -> 0, or -1 without a device with shaderInt64, -2
   when the memory is not made, -3 when a shader is not"
  (let ((v *gv*))
    (cond ((= (gv-open v) 1) 0)
          ((= (host-vkp-shader-int64) 0) -1)
          ((/= (present-raster-memory 1024 1024 32) 0) -2)
          (t
           (gsvk-xfer-shader)
           (setf (gv-xfer v) (present-raster-module-pipeline))
           (gsvk-picture-shader)
           (setf (gv-picture v) (present-raster-module-pipeline))
           (if (or (= (gv-xfer v) 0) (= (gv-picture v) 0))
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
