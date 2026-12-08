;;;; line.lisp - a DS 2D engine's line: the backgrounds, windows, colour effects, display modes, master brightness.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; E2D-LINE makes the line LINE (0-191) of what the engine shows, in
;;;; e2d-out (6 bits a channel, #x00BBGGRR), with the registers as they are
;;;; now. The rules are [GBATEK]'s "DS Video" sections *(unverified)* as
;;;; [SCARLETNX-NDSGPU]'s compose.comp has them (from melonDS's
;;;; GPU2D_Soft.cpp and GPU_ColorOp.h): the BG modes, the text, affine,
;;;; extended (map, 256-colour and direct bitmaps) and large backgrounds,
;;;; the 3D picture as engine A's BG0, priorities, the windows, the blends
;;;; of semi-transparent objects, bitmap objects and 3D pixels, BLDCNT's
;;;; effects, mosaic, the display modes (off, graphics, VRAM, main memory)
;;;; and the master brightness.
;;;;
;;;; The GBA's display is this engine's ancestor (the agb-2d switch, AGB-OR):
;;;; 240 dots a line, BG modes 0-5 (3-5 BG2 a bitmap through its affine
;;;; transform, BG-AGB-BITMAP), its colour effects at 5 bits, none of the DS's
;;;; additions (the extended palettes, the 3D BG0, the display modes, the
;;;; capture, the master brightness).
;;;;
;;;; Not described: the vertical window's state machine (the window is the
;;;; lines Y1 <= y < Y2, wrapping, compared each line); the VRAM display
;;;; mode's and the capture's timing within the line, but for their order: a
;;;; line is shown, then captured, so a bank both shows what it held.

(in-package :isa.nds2d)

;; The GBA's display (the agb-2d switch, AGB-OR) works at 5 bits a channel: its colour effects take
;; no rounding and saturate at 31 ([NBA] Sources/HW/PPU/Merge.cc); the line goes out at 6 bits (each
;; channel doubled), as the DS's does. Its forced blank is white too.
(defun e2d-rgb6 (c)
  "a 15-bit colour at the engine's bits a channel (#x00BBGGRR): the DS's 6, green's low bit the colour's
   bit 15; the GBA's 5"
  (declare (type u32 c))
  (agb-or (logior (logand c #x1F) (ash (logand (ash c -5) #x1F) 8) (ash (logand (ash c -10) #x1F) 16))
          (logior (ash (logand c #x1F) 1)
                  (ash (logior (logand (ash c -4) #x3E) (bit-at c 15)) 8)
                  (ash (logand (ash c -9) #x3E) 16))))

(defmacro ch-max () (if (build-has :agb-2d) 31 63))

(defmacro ch (c i) `(bit-field ,c (* 8 ,i) 8))

(defun mix (a b ea eb sh rnd)
  "each channel min((a * ea + b * eb + rnd) >> sh, 63)"
  (declare (type u32 a b ea eb sh rnd))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i 3)
      (setq r (logior r (ash (min (ch-max) (ash (+ (* (ch a i) ea) (* (ch b i) eb) rnd) (- sh))) (* 8 i)))))
    r))

(defun brighter (a f rnd)
  (declare (type u32 a f rnd))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i 3)
      (setq r (logior r (ash (+ (ch a i) (ash (+ (* (- (ch-max) (ch a i)) f) rnd) -4)) (* 8 i)))))
    r))

(defun darker (a f rnd)
  (declare (type u32 a f rnd))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i 3)
      (setq r (logior r (ash (- (ch a i) (ash (+ (* (ch a i) f) rnd) -4)) (* 8 i)))))
    r))

;;; ---- the backgrounds' lines ----
;;; Each shown background's line goes into its 256 entries of *BGL*, with the registers read once for the
;;; line: 0 where the layer shows nothing, else its 15-bit colour with bit 16 set, or engine A's 3D pixel (its
;;; alpha in byte 3, not 0). The composition then takes each pixel's layers from these lines.

;; the line being drawn: each shown background's pixels, and each pixel's window mask (WINDOW-LINE). Made again
;; at each line, they are no part of an engine's state: a machine's DEFINE-STATE takes its own packages' globals.
(declaim (type (simple-array (unsigned-byte 32) (1024)) *bgl*) (type (simple-array (unsigned-byte 8) (256)) *wmask*))
(defvar *bgl* (make-array 1024 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *wmask* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))

(defmacro bgl (bg x) `(aref *bgl* (+ (* ,bg 256) ,x)))

(defun bg-pal (e index)
  (declare (type e2d e) (type u32 index))
  (logior #x10000 (e2d-pal e 16 (+ (* (e2d-id e) #x400) (* index 2)))))

(defun bg8 (e at) (declare (type e2d e) (type u32 at)) (e2d-vram e 8 +sp-bg+ at))
(defun bg16 (e at) (declare (type e2d e) (type u32 at)) (e2d-vram e 16 +sp-bg+ (logand at (lognot 1))))

(defun bg-tiles (e cnt)
  "a background's tiles' base (engine A adds DISPCNT bits 24-26 x 64 KiB; the GBA's BGxCNT has 2 bits)"
  (declare (type e2d e) (type u32 cnt))
  (agb-or (ash (bit-field cnt 2 2) 14)
          (+ (ash (bit-field cnt 2 4) 14) (if (= (e2d-id e) 0) (ash (bit-field (e2d-dispcnt e) 24 3) 16) 0))))

(defun bg-map (e cnt)
  "a background's map's base (engine A adds DISPCNT bits 27-29 x 64 KiB)"
  (declare (type e2d e) (type u32 cnt))
  (agb-or (ash (bit-field cnt 8 5) 11)
          (+ (ash (bit-field cnt 8 5) 11) (if (= (e2d-id e) 0) (ash (bit-field (e2d-dispcnt e) 27 3) 16) 0))))

(defun bg-text-line (e bg py)
  "a text background's line PY: its map's entry read once a tile"
  (declare (type e2d e) (type u32 bg py))
  (let* ((cnt (bgcnt e bg)) (mos (reg16 e #x4C)) (mosaic (bit-at cnt 6)) (mw (+ 1 (bit-field mos 0 4)))
         (y (if (= mosaic 1) (- py (mod py (+ 1 (bit-field mos 4 4)))) py))
         (hofs (reg16 e (+ #x10 (* 4 bg)))) (yo (logand (+ y (reg16 e (+ #x12 (* 4 bg)))) #x1FF))
         (tiles (bg-tiles e cnt)) (map (bg-map e cnt)) (wide (bit-at cnt 14))
         ;; the DS's extended palettes (DISPCNT bit 30) for 256 colours: BG0's and BG1's slot may be 2 and 3
         (ext (agb-or 0 (bit-at (e2d-dispcnt e) 30))) (slot (if (and (< bg 2) (= (bit-at cnt 13) 1)) (+ bg 2) bg))
         (tile #xFFFF) (entry 0))
    (declare (type u32 cnt mos mosaic mw y hofs yo tiles map wide ext slot tile entry))
    (if (= (bit-at cnt 15) 1)
        (progn (setq map (+ map (ash (logand yo #x1F8) 3)))
               (when (= wide 1) (setq map (+ map (ash (logand yo #x100) 3)))))
        (setq map (+ map (ash (logand yo #xF8) 3))))
    (dotimes (px (e2d-width))
      (let* ((x (if (= mosaic 1) (- px (mod px mw)) px)) (xo (logand (+ x hofs) #x1FF)) (tx 0) (ty 0) (index 0))
        (declare (type u32 x xo tx ty index))
        (unless (= (ash xo -3) tile)
          (setq tile (ash xo -3)
                entry (bg16 e (+ map (ash (logand xo #xF8) -2) (if (= wide 1) (ash (logand xo #x100) 3) 0)))))
        (setq tx (if (= (bit-at entry 10) 1) (- 7 (logand xo 7)) (logand xo 7))
              ty (if (= (bit-at entry 11) 1) (- 7 (logand yo 7)) (logand yo 7)))
        (setf (bgl bg px)
              (if (= (bit-at cnt 7) 1)
                  (progn
                    (setq index (bg8 e (+ tiles (* (logand entry #x3FF) 64) (* ty 8) tx)))
                    (cond ((= index 0) 0)
                          ((= ext 1)
                           (logior #x10000 (e2d-vram e 16 +sp-bgext+ (+ (* slot #x2000) (* (ash entry -12) 512) (* index 2)))))
                          (t (bg-pal e index))))
                  (progn
                    (setq index (logand (ash (bg8 e (+ tiles (* (logand entry #x3FF) 32) (* ty 4) (ash tx -1)))
                                             (- (* 4 (logand tx 1))))
                                        15))
                    (if (= index 0) 0 (bg-pal e (+ (* (ash entry -12) 16) index))))))))
    nil))

(defun affine-texel (e bg cnt extended tiles map ext x y)
  "BG2's or BG3's pixel at its texel X Y: an affine map of 8-bit entries (EXTENDED 0), or the DS's extended
   background: a map of 16-bit entries, or a bitmap (BGxCNT bit 7) of 128 x 128, 256 x 256, 512 x 256 or
   512 x 512; TILES, MAP and EXT (DISPCNT bit 30) as the line has them"
  (declare (type e2d e) (type u32 bg cnt extended tiles map ext) (type s32 x y))
  (let ((size (bit-field cnt 14 2)))
    (declare (type u32 size))
    (if (and (= extended 1) (= (bit-at cnt 7) 1))
        (let ((w (cond ((= size 0) 128) ((= size 1) 256) (t 512)))
              (h (cond ((= size 0) 128) ((= size 3) 512) (t 256)))
              (base (ash (bit-field cnt 8 5) 14)) (c 0))
          (declare (type s32 w h) (type u32 base c))
          (if (= (bit-at cnt 13) 1)
              (setq x (logand x (- w 1)) y (logand y (- h 1)))
              (when (or (< x 0) (< y 0) (>= x w) (>= y h)) (return-from affine-texel 0)))
          (if (= (bit-at cnt 2) 1)
              (progn (setq c (bg16 e (+ base (* 2 (+ (* y w) x)))))
                     (if (= (bit-at c 15) 1) (logior #x10000 c) 0))
              (progn (setq c (bg8 e (+ base (* y w) x)))
                     (if (= c 0) 0 (bg-pal e c)))))
        (let ((side (ash 128 size)) (cell 0) (tx 0) (ty 0) (index 0) (entry 0))
          (declare (type s32 side) (type u32 cell tx ty index entry))
          (if (= (bit-at cnt 13) 1)
              (setq x (logand x (- side 1)) y (logand y (- side 1)))
              (when (or (< x 0) (< y 0) (>= x side) (>= y side)) (return-from affine-texel 0)))
          (setq cell (+ (ash (ash y -3) (+ 4 size)) (ash x -3)) tx (logand x 7) ty (logand y 7))
          (if (= extended 0)
              (setq index (bg8 e (+ tiles (* (bg8 e (+ map cell)) 64) (* ty 8) tx)))
              (progn
                (setq entry (bg16 e (+ map (* cell 2))))
                (when (= (bit-at entry 10) 1) (setq tx (- 7 tx)))
                (when (= (bit-at entry 11) 1) (setq ty (- 7 ty)))
                (setq index (bg8 e (+ tiles (* (logand entry #x3FF) 64) (* ty 8) tx)))))
          (cond ((= index 0) 0)
                ((and (= extended 1) (= ext 1))
                 (logior #x10000 (e2d-vram e 16 +sp-bgext+ (+ (* bg #x2000) (* (ash entry -12) 512) (* index 2)))))
                (t (bg-pal e index)))))))

(defun large-texel (e cnt x y)
  "mode 6's BG2 at its texel X Y: a 256-colour bitmap of 512 x 1024 or 1024 x 512"
  (declare (type e2d e) (type u32 cnt) (type s32 x y))
  (let ((w (if (= (bit-at cnt 14) 1) 1024 512)) (h (if (= (bit-at cnt 14) 1) 512 1024)) (c 0))
    (declare (type s32 w h) (type u32 c))
    (if (= (bit-at cnt 13) 1)
        (setq x (logand x (- w 1)) y (logand y (- h 1)))
        (when (or (< x 0) (< y 0) (>= x w) (>= y h)) (return-from large-texel 0)))
    (setq c (bg8 e (+ (* y w) x)))
    (if (= c 0) 0 (bg-pal e c))))

(defun agb-bitmap-texel (e mode frame x y)
  "the GBA's BG2 in its bitmap mode MODE at its texel X Y: mode 3 240 x 160 of 15-bit colours, mode 4 240 x 160
   of palette indices (0 transparent), mode 5 160 x 128 of 15-bit colours; FRAME (0 or A000h) the one DISPCNT
   bit 4 picks in modes 4 and 5; outside it, nothing ([NBA] Sources/HW/PPU/Background.cc)"
  (declare (type e2d e) (type u32 mode frame) (type s32 x y))
  (let ((w (if (= mode 5) 160 240)) (h (if (= mode 5) 128 160)))
    (declare (type s32 w h))
    (cond ((or (< x 0) (< y 0) (>= x w) (>= y h)) 0)
          ((= mode 4) (let ((c (bg8 e (+ frame (* y w) x)))) (declare (type u32 c)) (if (= c 0) 0 (bg-pal e c))))
          (t (logior #x10000 (logand (bg16 e (+ frame (* 2 (+ (* y w) x)))) #x7FFF))))))

(defun bg-rotated-line (e bg kind mode)
  "BG2's or BG3's line through its affine transform: each pixel's texel the internal reference point (the
   mosaic block's first line's, under mosaic) moved by PA and PC a dot; KIND 0 an affine map, 1 the DS's
   extended background, 2 mode 6's large bitmap, 3 the GBA's bitmap mode MODE"
  (declare (type e2d e) (type u32 bg kind mode))
  (let* ((k (- bg 2)) (cnt (bgcnt e bg)) (mosaic (bit-at cnt 6)) (mw (+ 1 (bit-field (reg16 e #x4C) 0 4)))
         (rx (if (= mosaic 1) (aref (e2d-mref-x e) k) (aref (e2d-ref-x e) k)))
         (ry (if (= mosaic 1) (aref (e2d-mref-y e) k) (aref (e2d-ref-y e) k)))
         (pa (sext 16 (reg16 e (+ #x20 (* 16 k))))) (pc (sext 16 (reg16 e (+ #x24 (* 16 k)))))
         (tiles (bg-tiles e cnt)) (map (bg-map e cnt)) (ext (bit-at (e2d-dispcnt e) 30))
         (frame (if (and (>= mode 4) (= (bit-at (e2d-dispcnt e) 4) 1)) #xA000 0)))
    (declare (type u32 k cnt mosaic mw tiles map ext frame) (type s32 rx ry pa pc))
    (dotimes (px (e2d-width))
      (let* ((col (if (= mosaic 1) (- px (mod px mw)) px))
             (x (ash (+ rx (* pa col)) -8)) (y (ash (+ ry (* pc col)) -8)))
        (declare (type u32 col) (type s32 x y))
        (setf (bgl bg px)
              (cond ((<= kind 1) (affine-texel e bg cnt kind tiles map ext x y))
                    ((= kind 2) (large-texel e cnt x y))
                    (t (agb-bitmap-texel e mode frame x y))))))
    nil))

(defun bg-3d-line (e py)
  "engine A's BG0 as the 3D picture's line PY, moved by BG0's horizontal scroll"
  (declare (type e2d e) (type u32 py))
  (let ((hofs (sext 9 (logand (reg16 e #x10) #x1FF))))
    (declare (type s32 hofs))
    (dotimes (px (e2d-width))
      (let ((x (+ px hofs)))
        (declare (type s32 x))
        (setf (bgl 0 px)
              (if (and (>= x 0) (< x 256))
                  (let ((c (e2d-3d e x py))) (declare (type u32 c)) (if (= (ash c -24) 0) 0 c))
                  0))))
    nil))

(defun bg-line (e bg mode py)
  "background BG's line PY in BG mode MODE: the GBA's modes 0-5 (0 four text BGs, 1 two and BG2 affine, 2 BG2
   and BG3 affine, 3-5 BG2 a bitmap), or the DS's 0-6; nothing where the mode has no such background"
  (declare (type e2d e) (type u32 bg mode py))
  (agb-or
   (cond ((or (= mode 0) (and (= mode 1) (< bg 2))) (bg-text-line e bg py))
         ((or (and (= mode 1) (= bg 2)) (and (= mode 2) (>= bg 2))) (bg-rotated-line e bg 0 mode))
         ((and (>= mode 3) (<= mode 5) (= bg 2)) (bg-rotated-line e bg 3 mode))
         (t (dotimes (px (e2d-width)) (setf (bgl bg px) 0))))
   (cond ((= mode 6) (cond ((= bg 2) (bg-rotated-line e bg 2 mode))
                           ((= bg 0) (bg-text-line e bg py))
                           (t (dotimes (px (e2d-width)) (setf (bgl bg px) 0)))))
         ((= mode 7) (if (< bg 2) (bg-text-line e bg py) (dotimes (px (e2d-width)) (setf (bgl bg px) 0))))
         ((or (< bg 2) (and (= bg 2) (or (< mode 2) (= mode 3))) (and (= bg 3) (= mode 0))) (bg-text-line e bg py))
         ((= bg 3) (bg-rotated-line e bg (if (>= mode 3) 1 0) mode))
         (t (bg-rotated-line e bg (if (= mode 5) 1 0) mode))))
  nil)

;;; ---- windows ----

(defun in-span (v lo hi)
  (declare (type u32 v lo hi))
  (if (<= lo hi) (and (>= v lo) (< v hi)) (or (>= v lo) (< v hi))))

(defun window-line (e py)
  "the layers each pixel of line PY may show, into *WMASK*: bits 0-3 the backgrounds, 4 the objects, 5 the
   colour effects; window 0 over window 1 over the objects' window over the outside, everything without one"
  (declare (type e2d e) (type u32 py))
  (let ((cnt (e2d-dispcnt e)) (winin (reg16 e #x48)) (winout (reg16 e #x4A)))
    (declare (type u32 cnt winin winout))
    (if (= (bit-field cnt 13 3) 0)
        (dotimes (px (e2d-width)) (setf (aref *wmask* px) #x3F))
        (progn
          (dotimes (px (e2d-width))
            (setf (aref *wmask* px)
                  (if (and (= (bit-at cnt 15) 1) (= (aref (e2d-o-win e) px) 1)) (bit-field winout 8 6) (bit-field winout 0 6))))
          (dotimes (k 2)
            (let* ((w (- 1 k)) (hz (reg16 e (+ #x40 (* 2 w)))) (vt (reg16 e (+ #x44 (* 2 w)))))
              (declare (type u32 w hz vt))
              (when (and (= (bit-at cnt (+ 13 w)) 1) (in-span py (ash vt -8) (logand vt #xFF)))
                (dotimes (px (e2d-width))
                  (when (in-span px (ash hz -8) (logand hz #xFF))
                    (setf (aref *wmask* px) (bit-field winin (* 8 w) 6)))))))))
    nil))

;;; ---- the composition ----

(defun front-layers (e px mask order count)
  "the two front layers that show a pixel at PX: 0-3 a background, 4 the objects, 5 the backdrop (behind them
   all); the front one in bits 0-3, the one behind it in bits 4-7. ORDER holds the COUNT backgrounds DISPCNT
   shows, front to back (by priority, then by number), 4 bits each: the number, then the priority; the objects
   of a priority are in front of its backgrounds. MASK is the pixel's window mask"
  (declare (type e2d e) (type u32 px mask order count))
  (let ((first 5) (op (if (= (bit-at mask 4) 1) (aref (e2d-o-prio e) px) 4)) (rest order))
    (declare (type u3 first) (type u8 op) (type u32 rest))
    (dotimes (k count)
      (let ((n (bit-field rest 0 2)) (p (bit-field rest 2 2)))
        (when (<= op p)
          (when (< first 5) (return-from front-layers (logior first (ash 4 4))))
          (setq first 4 op 4))
        (when (and (= (bit-at mask n) 1) (/= (bgl n px) 0))
          (when (< first 5) (return-from front-layers (logior first (ash n 4))))
          (setq first n))
        (setq rest (ash rest -4))))
    (when (< op 4)
      (when (< first 5) (return-from front-layers (logior first (ash 4 4))))
      (setq first 4))
    (logior first (ash 5 4))))

(defun layer-rgb (e layer px three-d backdrop)
  "the colour (the engine's bits a channel) layer LAYER (as FRONT-LAYERS numbers them) shows at PX"
  (declare (type e2d e) (type u32 layer px three-d backdrop))
  (cond ((= layer 5) backdrop)
        ((= layer 4) (e2d-rgb6 (aref (e2d-o-col e) px)))
        ((and (= layer 0) (= three-d 1)) (logand (bgl 0 px) #xFFFFFF))
        (t (e2d-rgb6 (logand (bgl layer px) #xFFFF)))))

(defun compose-line (e py)
  "the engine's backgrounds and objects composed on line PY into e2d-shown (the engine's bits a channel): each
   shown background's line made, then at each pixel the two front layers through the windows and BLDCNT's
   colour effects"
  (declare (type e2d e) (type u32 py))
  (let* ((cnt (e2d-dispcnt e)) (mode (logand cnt 7)) (bgs (bit-field cnt 8 4))
         (three-d (agb-or 0 (if (and (= (e2d-id e) 0) (= (bit-at cnt 3) 1)) 1 0)))
         (bld (reg16 e #x50)) (ab (reg16 e #x52))
         (eva (min 16 (bit-field ab 0 5))) (evb (min 16 (bit-field ab 8 5)))
         (evy (min 16 (bit-field (reg16 e #x54) 0 5)))
         (backdrop (e2d-rgb6 (e2d-pal e 16 (* (e2d-id e) #x400)))) (order 0) (count 0))
    (declare (type u32 cnt mode bgs three-d bld ab eva evb evy backdrop order) (type u3 count))
    (when (= (bit-at cnt 7) 1)
      ;; forced blank: white
      (dotimes (px (e2d-width)) (setf (aref (e2d-shown e) px) (agb-or #x1F1F1F #x3F3F3F)))
      (return-from compose-line nil))
    (dotimes (n 4)
      (when (= (bit-at bgs n) 1)
        (if (and (= n 0) (= three-d 1)) (bg-3d-line e py) (bg-line e n mode py))))
    (window-line e py)
    (dotimes (p 4)
      (dotimes (n 4)
        (when (and (= (bit-at bgs n) 1) (= (logand (bgcnt e n) 3) p))
          (setq order (logior order (ash (logior n (ash p 2)) (* 4 count))) count (+ count 1)))))
    (dotimes (px (e2d-width))
      (let* ((mask (aref *wmask* px)) (front (front-layers e px mask order count))
             (top (bit-field front 0 3)) (bottom (bit-field front 4 3))
             (t-rgb (layer-rgb e top px three-d backdrop)) (b-rgb (layer-rgb e bottom px three-d backdrop))
             (t-layer (ash 1 top)) (b-layer (ash 1 bottom))
             (t-kind (cond ((= top 4) (aref (e2d-o-kind e) px)) ((and (= top 0) (= three-d 1)) 3) (t 0)))
             (t-alpha (cond ((= top 4) (aref (e2d-o-alpha e) px)) ((= t-kind 3) (ash (bgl 0 px) -24)) (t 0)))
             (second (if (= (logand bld (ash b-layer 8)) 0) 0 1)))
        (declare (type u32 mask front t-rgb b-rgb t-layer b-layer t-kind t-alpha second) (type u3 top bottom))
        (setf (aref (e2d-shown e) px)
              (cond ((and (or (= t-kind 1) (= t-kind 2)) (= second 1))
                     ;; a semi-transparent or bitmap object blends whatever BLDCNT's effect is
                     (if (= t-kind 2)
                         (mix t-rgb b-rgb t-alpha (- 16 (min 16 t-alpha)) 4 8)
                         (mix t-rgb b-rgb eva evb 4 (agb-or 0 8))))
                    ((and (= t-kind 3) (= second 1))
                     ;; a 3D pixel blends by its own alpha
                     (if (= t-alpha 31) t-rgb (mix t-rgb b-rgb (+ t-alpha 1) (- 31 t-alpha) 5 16)))
                    ((= (logand bld t-layer) 0) t-rgb)
                    ((= (bit-at mask 5) 0) t-rgb)
                    (t (let ((effect (bit-field bld 6 2)))
                         (declare (type u32 effect))
                         (cond ((and (= effect 1) (= second 1)) (mix t-rgb b-rgb eva evb 4 (agb-or 0 8)))
                               ((= effect 2) (brighter t-rgb evy (agb-or 0 8)))
                               ((= effect 3) (darker t-rgb evy (agb-or 0 7)))
                               (t t-rgb))))))))
    nil))

(defun e2d-line (e line)
  "the engine's line LINE (0-191) into e2d-out; engine A's capture of it; the affine points moved on"
  (declare (type e2d e) (type u32 line))
  (let* ((cnt (e2d-dispcnt e)) (display (agb-or 1 (logand (ash cnt -16) (if (= (e2d-id e) 0) 3 1))))
         (capturing (e2d-capturing e)) (mos (reg16 e #x4C)) (mb (reg16 e #x6C))
         (f (min 16 (bit-field mb 0 5))) (bm (bit-field mb 14 2)) (c 0))
    (declare (type u32 cnt display capturing mos mb f bm c))
    ;; the mosaic's block starts at lines that are a multiple of its height
    (when (= (mod line (+ 1 (bit-field mos 4 4))) 0)
      (dotimes (k 2)
        (setf (aref (e2d-mref-x e) k) (aref (e2d-ref-x e) k) (aref (e2d-mref-y e) k) (aref (e2d-ref-y e) k))))
    (when (and (= (e2d-on e) 1) (or (= display 1) (= capturing 1)))
      (e2d-objects e line)
      (compose-line e line))
    (dotimes (x (e2d-width))
      (setq c (cond ((= (e2d-on e) 0) (if (= (e2d-id e) 0) 0 #x3F3F3F))
                    ((= display 0) #x3F3F3F)
                    ((= display 1) (aref (e2d-shown e) x))
                    ((= display 2) (e2d-rgb6 (e2d-vram e 16 +sp-lcdc+ (+ (* (bit-field cnt 18 2) #x20000) (* 2 (+ (* line 256) x))))))
                    (t (e2d-rgb6 (aref (e2d-mmem e) (+ (* line 256) x))))))
      ;; the master brightness: toward white (1) or black (2); the GBA's line out at 6 bits a channel
      (setf (aref (e2d-out e) x)
            (agb-or (ash c 1) (cond ((= bm 1) (brighter c f 0)) ((= bm 2) (darker c f 0)) (t c)))))
    ;; the capture after the line is shown: display mode 2 reads a bank the capture may be writing, and shows
    ;; what it held (the last frame's capture), as games that draw 3D on both screens need
    (agb-or nil (when (and (= (e2d-on e) 1) (= capturing 1)) (e2d-capture-line e line)))
    ;; BG2's and BG3's points move by PB and PD
    (dotimes (k 2)
      (let ((at (+ #x20 (* 16 k))))
        (setf (aref (e2d-ref-x e) k) (sext 32 (wrap 32 (+ (aref (e2d-ref-x e) k) (sext 16 (reg16 e (+ at 2))))))
              (aref (e2d-ref-y e) k) (sext 32 (wrap 32 (+ (aref (e2d-ref-y e) k) (sext 16 (reg16 e (+ at 6)))))))))
    (setf (e2d-lines e) (+ (e2d-lines e) 1)))
  nil)
