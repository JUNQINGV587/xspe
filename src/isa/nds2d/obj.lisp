;;;; obj.lisp - a DS 2D engine's objects on a line: normal, affine, 16 and 256 colours, bitmap, the object window.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 128 objects of the engine's OAM, in order; at each pixel the one
;;;; with the best priority and, of those, the first in OAM shows ([GBATEK]
;;;; "DS Video OBJs", "LCD OBJ - OAM Attributes" *(unverified)*; the rules
;;;; as [SCARLETNX-NDSGPU]'s compose.comp has them, from melonDS's
;;;; GPU2D_Soft.cpp). The result is a line of o-col (15-bit colour),
;;;; o-prio (0-3, 4 none), o-kind (0 plain, 1 semi-transparent, 2 bitmap,
;;;; whose alpha + 1 is in o-alpha) and o-win (the object window covers the
;;;; pixel). On the GBA (the agb-2d switch): the 1D mapping is DISPCNT bit 6
;;;; at 32 bytes a tile, there are no extended palettes and no bitmap objects
;;;; (attribute 0's mode 3 shows nothing), and in the bitmap modes tiles
;;;; 0-511 show nothing ([NBA] Sources/HW/PPU/Sprite.cc).
;;;; An object with the mosaic bit shows at each pixel what it has
;;;; at its mosaic block's first pixel. The objects take no time: the
;;;; console's limit of object pixels a line is not described.

(in-package :isa.nds2d)

(declaim (type (simple-array (unsigned-byte 8) (16)) +obj-w+ +obj-h+))
(defvar +obj-w+ (make-array 16 :element-type '(unsigned-byte 8)
                               :initial-contents '(8 16 8 8 16 32 8 8 32 32 16 8 64 64 32 8)))
(defvar +obj-h+ (make-array 16 :element-type '(unsigned-byte 8)
                               :initial-contents '(8 8 16 8 16 8 32 8 32 16 32 8 64 32 64 8)))

(defun obj16 (e at)
  (declare (type e2d e) (type u32 at))
  (e2d-vram e 16 +sp-obj+ (logand at (lognot 1))))

(defun obj-texel (e cnt a0 a2 w x y)
  "the colour of an object's texel X Y (of width W), bit 16 set when it is not transparent; CNT is DISPCNT"
  (declare (type e2d e) (type u32 cnt a0 a2 w x y))
  (let* ((tile (logand a2 #x3FF)) (d1 (agb-or (bit-at cnt 6) (bit-at cnt 4)))
         (address (if (= d1 1) (ash tile (+ 5 (agb-or 0 (bit-field cnt 20 2)))) (ash tile 5))) (index 0))
    (declare (type u32 tile d1 address index))
    ;; the GBA's bitmap modes keep the objects' first 16 KiB for BG2: tiles 0-511 show nothing
    (agb-or (when (and (>= (logand cnt 7) 3) (< tile 512)) (return-from obj-texel 0)) nil)
    (if (= (bit-at a0 13) 1)
        (progn
          (setq address (+ address (* (ash y -3) (if (= d1 1) (ash w 3) #x400)) (* (logand y 7) 8)))
          (setq index (e2d-vram e 8 +sp-obj+ (+ address (* (ash x -3) 64) (logand x 7))))
          (if (= index 0)
              0
              (logior #x10000
                      (if (agb-or nil (= (bit-at cnt 31) 1))
                          (e2d-vram e 16 +sp-objext+ (+ (* (ash a2 -12) 512) (* index 2)))
                          (e2d-pal e 16 (+ (* (e2d-id e) #x400) #x200 (* index 2)))))))
        (progn
          (setq address (+ address (* (ash y -3) (if (= d1 1) (ash w 2) #x400)) (* (logand y 7) 4)))
          (setq index (logand (ash (e2d-vram e 8 +sp-obj+ (+ address (* (ash x -3) 32) (ash (logand x 7) -1)))
                                   (- (* 4 (logand x 1))))
                              15))
          (if (= index 0)
              0
              (logior #x10000 (e2d-pal e 16 (+ (* (e2d-id e) #x400) #x200 (* (+ (* (ash a2 -12) 16) index) 2)))))))))

(defun obj-bitmap (e cnt a2 w x y)
  "a bitmap object's pixel, bit 16 set when its bit 15 is; CNT is DISPCNT"
  (declare (type e2d e) (type u32 cnt a2 w x y))
  (let ((tile (logand a2 #x3FF)) (address 0) (c 0))
    (declare (type u32 tile address c))
    (cond ((= (bit-at cnt 6) 1)
           (when (= (bit-at cnt 5) 1) (return-from obj-bitmap 0))
           (setq address (+ (ash tile (+ 7 (bit-at cnt 22))) (* (+ (* y w) x) 2))))
          ((= (bit-at cnt 5) 1)
           (setq address (+ (ash (logand tile #x1F) 4) (ash (logand tile #x3E0) 7) (* (+ (* y 256) x) 2))))
          (t (setq address (+ (ash (logand tile #x0F) 4) (ash (logand tile #x3F0) 7) (* (+ (* y 128) x) 2)))))
    (setq c (obj16 e address))
    (if (= (bit-at c 15) 1) (logior #x10000 c) 0)))

(defun obj-pixel (e cnt a0 a1 a2 kind w h pa pb pc pd dx dy)
  "an object's pixel at DX DY of its bounds: the colour with bit 16 set, or 0; W x H its size, PA-PD its matrix
   (an affine object's), CNT DISPCNT, all read once for the object's line"
  (declare (type e2d e) (type u32 cnt a0 a1 a2 kind w h) (type s32 pa pb pc pd dx dy))
  (let ((x 0) (y 0))
    (declare (type s32 x y))
    (if (= (logand kind 1) 1)
        (let* ((bw (if (= kind 3) (* 2 w) w)) (bh (if (= kind 3) (* 2 h) h))
               (cx (- dx (ash bw -1))) (cy (- dy (ash bh -1))))
          (declare (type s32 bw bh cx cy))
          (setq x (ash (+ (* cx pa) (* cy pb) (ash w 7)) -8)
                y (ash (+ (* cx pc) (* cy pd) (ash h 7)) -8))
          (when (or (< x 0) (< y 0) (>= x w) (>= y h)) (return-from obj-pixel 0)))
        (setq x (if (= (bit-at a1 12) 1) (- w 1 dx) dx)
              y (if (= (bit-at a1 13) 1) (- h 1 dy) dy)))
    (if (= (bit-field a0 10 2) 3)
        (obj-bitmap e cnt a2 w x y)
        (obj-texel e cnt a0 a2 w x y))))

(defun e2d-objects (e line)
  "the objects' line LINE into o-col, o-prio, o-kind, o-alpha, o-win"
  (declare (type e2d e) (type u32 line))
  (dotimes (i 256)
    (setf (aref (e2d-o-prio e) i) 4 (aref (e2d-o-win e) i) 0 (aref (e2d-o-kind e) i) 0))
  (when (= (bit-at (e2d-dispcnt e) 12) 0) (return-from e2d-objects nil))
  (let* ((cnt (e2d-dispcnt e)) (mos (reg16 e #x4C)) (mw (+ 1 (bit-field mos 8 4))) (mh (+ 1 (bit-field mos 12 4)))
         (base (* (e2d-id e) #x400)))
    (declare (type u32 cnt mos mw mh base))
    (dotimes (n 128)
      (let* ((a0 (e2d-oam e 16 (+ base (* n 8)))) (a1 (e2d-oam e 16 (+ base (* n 8) 2)))
             (a2 (e2d-oam e 16 (+ base (* n 8) 4))) (kind (bit-field a0 8 2)))
        (declare (type u32 a0 a1 a2 kind))
        (unless (= kind 2)
          (let* ((shape (logior (ash a0 -14) (ash (logand a1 #xC000) -12)))
                 (w (aref +obj-w+ shape)) (h (aref +obj-h+ shape))
                 (bw (if (= kind 3) (* 2 w) w)) (bh (if (= kind 3) (* 2 h) h))
                 (mosaic (bit-at a0 12)) (mode (bit-field a0 10 2)) (prio (bit-field a2 10 2))
                 (dy (logand (- (if (= mosaic 1) (- line (mod line mh)) line) (logand a0 #xFF)) #xFF))
                 (sx (sext 9 (logand a1 #x1FF))))
            (declare (type u32 shape w h bw bh mosaic mode prio dy) (type s32 sx))
            (when (and (< dy bh) (not (and (= mode 3) (agb-or t (= (ash a2 -12) 0)))))
              ;; an affine object's matrix, from the OAM entries its parameter group names
              (let* ((pr (+ base (* (bit-field a1 9 5) 32))) (affine (logand kind 1))
                     (pa (if (= affine 1) (sext 16 (e2d-oam e 16 (+ pr 6))) 0))
                     (pb (if (= affine 1) (sext 16 (e2d-oam e 16 (+ pr 14))) 0))
                     (pc (if (= affine 1) (sext 16 (e2d-oam e 16 (+ pr 22))) 0))
                     (pd (if (= affine 1) (sext 16 (e2d-oam e 16 (+ pr 30))) 0)))
                (declare (type u32 pr affine) (type s32 pa pb pc pd))
                (dotimes (k bw)
                  (let ((px (+ sx k)))
                    (declare (type s32 px))
                    (when (and (>= px 0) (< px 256)
                               (or (= mode 2) (< prio (aref (e2d-o-prio e) px))))
                      (let* ((dx (if (= mosaic 1) (- (- px (mod px mw)) sx) k))
                             (c (if (and (>= dx 0) (< dx bw)) (obj-pixel e cnt a0 a1 a2 kind w h pa pb pc pd dx dy) 0)))
                        (declare (type s32 dx) (type u32 c))
                        (when (= (bit-at c 16) 1)
                          (if (= mode 2)
                              (setf (aref (e2d-o-win e) px) 1)
                              (setf (aref (e2d-o-col e) px) (logand c #xFFFF)
                                    (aref (e2d-o-prio e) px) prio
                                    (aref (e2d-o-kind e) px) (cond ((= mode 3) 2) ((= mode 1) 1) (t 0))
                                    (aref (e2d-o-alpha e) px) (+ (ash a2 -12) 1)))))))))))))))
  nil)
