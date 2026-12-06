;;;; agb.lisp - the 2D engine as the GBA's display (the agb-2d switch) on hand-made lines: bitmap modes, effects, objects.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after agbbuild.lisp and src/isa/nds2d. The memories are the
;;;; test's own (the hooks defined again over arrays, as src/sys/gba/gpu.lisp
;;;; does over the GBA's VRAM, palette and OAM). Each label holds the value
;;;; worked out by hand from the GBA's rules (GBATEK "LCD I/O Color Special
;;;; Effects", "LCD VRAM Bitmap BG Modes", "LCD OBJ - VRAM Character
;;;; Mapping" *(unverified)*, [NBA]): a channel of 5 bits goes out doubled
;;;; (6 bits, #x00BBGGRR). Where the DS's engine differs (its 6-bit effects
;;;; with their rounding, its 1D bit), the label says what the DS would give.
;;;; Then a frame of every part is hashed (nds2d_agb, lower_nds2d_agb print
;;;; the same).

(in-package :isa.nds2d)

(declaim (type (simple-array (unsigned-byte 8) (131072)) *vr*)
         (type (simple-array (unsigned-byte 8) (1024)) *pr* *or*))
(defvar *vr* (make-array 131072 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *pr* (make-array 1024 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *or* (make-array 1024 :element-type '(unsigned-byte 8) :initial-element 0))

;; the GBA's VRAM: the backgrounds' from 0, the objects' 32 KiB from 10000h
(defun vat (space offset)
  (declare (type u8 space) (type u32 offset))
  (if (= space +sp-obj+) (+ #x10000 (logand offset #x7FFF)) (logand offset #x1FFFF)))

(defun e2d-vram (e width space offset)
  (declare (type e2d e) (type u8 width space) (type u32 offset) (ignore e))
  (if (= width 8)
      (aref *vr* (vat space offset))
      (logior (aref *vr* (vat space offset)) (ash (aref *vr* (vat space (+ offset 1))) 8))))

(defun e2d-pal (e width offset)
  (declare (type e2d e) (type u8 width) (type u32 offset) (ignore e width))
  (logior (aref *pr* (logand offset #x3FF)) (ash (aref *pr* (logand (+ offset 1) #x3FF)) 8)))

(defun e2d-oam (e width offset)
  (declare (type e2d e) (type u8 width) (type u32 offset) (ignore e width))
  (logior (aref *or* (logand offset #x3FF)) (ash (aref *or* (logand (+ offset 1) #x3FF)) 8)))

(defun pal16 (at c) (declare (type u32 at c)) (setf (aref *pr* at) (logand c #xFF) (aref *pr* (+ at 1)) (ash c -8)) nil)
(defun oam16 (at c) (declare (type u32 at c)) (setf (aref *or* at) (logand c #xFF) (aref *or* (+ at 1)) (ash c -8)) nil)
(defun v16 (at c) (declare (type u32 at c)) (setf (aref *vr* at) (logand c #xFF) (aref *vr* (+ at 1)) (ash c -8)) nil)

(declaim (type e2d *g*))
(defvar *g* (make-e2d))

(defun w (at v) (declare (type u32 at v)) (e2d-io-write *g* 16 at v))
(defun out (x) (declare (type u32 x)) (aref (e2d-out *g*) x))

(defun line-1 ()
  "line 1 of a new frame (BG2's reference point moves on at each line)"
  (e2d-frame-start *g*) (e2d-line *g* 0) (e2d-line *g* 1)
  nil)

(defun put-hex (s v)
  (host-write-string s) (host-write-hex v 8) (host-newline))

(define-entry main "main" ()
  (let ((g *g*) (h 14695981039346656037))
    (declare (type u64 h))
    (e2d-reset g 0)
    (dotimes (n 128) (oam16 (* 8 n) #x200))                  ; every object hidden
    ;; the backdrop: red 10 (0Ah)
    (pal16 0 10)
    ;; mode 3: BG2 a 240 x 160 bitmap of 15-bit colours through the identity
    (w #x20 #x100) (w #x26 #x100)
    (v16 (* 2 (+ (* 5 240) 10)) #x7C1F)                      ; (10, 5): magenta, 31 0 31
    (v16 (* 2 (+ (* 5 240) 11)) #xFC1F)                      ; (11, 5): the same with bit 15, which is no alpha
    (w #x00 (logior 3 (ash 1 10)))
    (e2d-frame-start g)
    (dotimes (y 6) (e2d-line g y))
    (put-hex "mode 3 (10, 5): magenta doubled (3E003E) " (out 10))
    (put-hex "  (11, 5) bit 15 set: the same (3E003E) " (out 11))
    ;; mode 4, frame 1 (DISPCNT bit 4): palette index 3 at A000h + 0 is green
    (pal16 6 #x03E0)
    (setf (aref *vr* #xA000) 3)
    (w #x00 (logior 4 #x10 (ash 1 10)))
    (e2d-frame-start g) (e2d-line g 0)
    (put-hex "mode 4 frame 1 (0, 0): green (3E00) " (out 0))
    (w #x00 (logior 4 (ash 1 10)))
    (e2d-frame-start g) (e2d-line g 0)
    (put-hex "  frame 0 there: index 0, the backdrop (14) " (out 0))
    ;; mode 5: 160 x 128; x 200 is outside: the backdrop
    (w #x00 (logior 5 (ash 1 10)))
    (e2d-frame-start g) (e2d-line g 0)
    (put-hex "mode 5 x 200, outside 160: the backdrop (14) " (out 200))
    ;; the last dot, 239, and none past it (the line is 240 dots)
    (w #x00 (logior 3 (ash 1 10)))
    (v16 (* 2 239) #x001F)
    (e2d-frame-start g) (e2d-line g 0)
    (put-hex "mode 3 x 239: red (3E) " (out 239))
    (put-hex "  x 240, past the line: untouched (0) " (out 240))
    ;; effects on mode 3's red 31 at (0, 1) and red 10 at (1, 1), over the backdrop's red 10
    (v16 (* 2 240) #x001F) (v16 (* 2 241) #x000A)
    ;; alpha 8:8: min(31, (31*8 + 10*8) >> 4) = 20 -> 28h (the DS: (62*8 + 20*8 + 8) >> 4 = 41)
    (w #x50 (logior 4 (ash 1 6) (ash #x20 8))) (w #x52 (logior 8 (ash 8 8)))
    (line-1)
    (put-hex "alpha 8:8 of red 31 over red 10: 20 doubled (28) " (out 0))
    ;; brighten 8 of BG2's red 10: 10 + ((31-10)*8 >> 4) = 20 -> 28h (the DS: 42); green and blue
    ;; 0 + (31*8 >> 4) = 15 -> 1Eh
    (w #x50 (logior 4 (ash 2 6))) (w #x54 8)
    (line-1)
    (put-hex "brighten 8 of red 10: 20, green and blue 15, doubled (1E1E28) " (out 1))
    ;; darken 4 of red 31: 31 - (31*4 >> 4) = 24 -> 30h
    (w #x50 (logior 4 (ash 3 6))) (w #x54 4)
    (line-1)
    (put-hex "darken 4 of red 31: 24 doubled (30) " (out 0))
    (w #x50 0)
    ;; forced blank: white
    (w #x00 (logior #x80 3 (ash 1 10)))
    (line-1)
    (put-hex "forced blank: white (3E3E3E) " (out 0))
    ;; an 8 x 16 object, 16 colours, tile 1, at (20, 10): its second tile is tile 2 in the 1D mapping (DISPCNT
    ;; bit 6), tile 33 in the 2D one; tile 1 colour 1, tile 2 colour 2, tile 33 colour 3
    (pal16 #x202 #x7FFF) (pal16 #x204 #x03E0) (pal16 #x206 #x7C00)
    (dotimes (i 32)
      (setf (aref *vr* (+ #x10000 32 i)) #x11 (aref *vr* (+ #x10000 64 i)) #x22 (aref *vr* (+ #x10000 (* 33 32) i)) #x33))
    (oam16 0 (logior 10 (ash 2 14))) (oam16 2 20) (oam16 4 1)
    (w #x00 (logior 0 (ash 1 12) #x40))
    (e2d-line g 20)
    (put-hex "1D object's second tile (line 20): green, tile 2 (3E00) " (out 20))
    (w #x00 (logior 0 (ash 1 12)))
    (e2d-line g 20)
    (put-hex "  2D: blue, tile 33 (3E0000) " (out 20))
    (e2d-line g 12)
    (put-hex "  its first tile (line 12): white (3E3E3E) " (out 20))
    ;; in a bitmap mode tiles 0-511 show nothing; tile 512 does
    (w #x00 (logior 3 (ash 1 12) #x40))
    (e2d-line g 12)
    (put-hex "mode 3, object tile 1: hidden, the backdrop (14) " (out 20))
    (dotimes (i 32) (setf (aref *vr* (+ #x10000 (* 512 32) i)) #x11))
    (oam16 4 512)
    (e2d-line g 12)
    (put-hex "  tile 512: white (3E3E3E) " (out 20))
    ;; a frame of every part: mode 1's text BG0 and affine BG2, an affine object, mosaic, both windows, alpha
    (dotimes (i 65536) (setf (aref *vr* i) (logand (* i 7) #xFF)))
    (dotimes (i 256) (pal16 (* 2 i) (logand (* i 977) #x7FFF)) (pal16 (+ #x200 (* 2 i)) (logand (* i 331) #x7FFF)))
    (oam16 0 (logior 40 (ash 3 8) #x1000)) (oam16 2 (logior 100 (ash 1 14))) (oam16 4 (logior 4 (ash 1 12)))
    (oam16 6 200) (oam16 14 30) (oam16 22 (- 65536 30)) (oam16 30 200)
    (w #x08 (logior 2 (ash 2 8) #x40)) (w #x0C (logior 3 (ash 8 8) (ash 1 14) (ash 1 2)))
    (w #x20 200) (w #x22 60) (w #x24 (- 65536 60)) (w #x26 200)
    (w #x28 (ash 10 8)) (w #x2C (ash 20 8))
    (w #x4C #x3322)
    (w #x40 (logior 100 (ash 30 8))) (w #x42 (logior 250 (ash 120 8)))
    (w #x44 (logior 120 (ash 40 8))) (w #x46 (logior 180 (ash 90 8)))
    (w #x48 (logior #x37 (ash #x1D 8))) (w #x4A (logior #x2F (ash #x3F 8)))
    (w #x50 (logior #x05 (ash 1 6) (ash #x22 8))) (w #x52 (logior 9 (ash 7 8)))
    (w #x00 (logior 1 (ash #x15 8) #x6000 #x40))
    (e2d-frame-start g)
    (dotimes (y 160)
      (e2d-line g y)
      (dotimes (x 240) (setq h (wrap 64 (* (logxor h (out x)) 1099511628211)))))
    (host-write-string "frame hash ") (host-write-hex h 16)
    (host-write-string " lines ") (host-write-udec (e2d-lines g))
    (host-newline)))

#-ctil (main)
