;;;; line.lisp - the DS 2D engines on hand-made frames: backgrounds, objects, windows, effects, display modes, capture.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The memories are the test's own (the hooks defined again over arrays,
;;;; as the machine does over its VRAM). Each label holds the value worked
;;;; out by hand from the rules in src/isa/nds2d (6 bits a channel,
;;;; #x00BBGGRR); then a frame of every part is hashed (nds2d_line,
;;;; lower_nds2d_line print the same).

(in-package :isa.nds2d)

(declaim (type (simple-array (unsigned-byte 8) (655360)) *vr*)
         (type (simple-array (unsigned-byte 8) (2048)) *pr* *or*))
(defvar *vr* (make-array 655360 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *pr* (make-array 2048 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *or* (make-array 2048 :element-type '(unsigned-byte 8) :initial-element 0))

(defun vat (space offset)
  (declare (type u8 space) (type u32 offset))
  (+ (* space 131072) (logand offset #x1FFFF)))

(defun e2d-vram (e width space offset)
  (declare (type e2d e) (type u8 width space) (type u32 offset) (ignore e))
  (if (= width 8)
      (aref *vr* (vat space offset))
      (logior (aref *vr* (vat space offset)) (ash (aref *vr* (vat space (+ offset 1))) 8))))

(defun e2d-vram-write (e width space offset value)
  (declare (type e2d e) (type u8 width space) (type u32 offset value) (ignore e width))
  (setf (aref *vr* (vat space offset)) (logand value #xFF)
        (aref *vr* (vat space (+ offset 1))) (bit-field value 8 8))
  nil)

(defun e2d-pal (e width offset)
  (declare (type e2d e) (type u8 width) (type u32 offset) (ignore e width))
  (logior (aref *pr* (logand offset #x7FF)) (ash (aref *pr* (logand (+ offset 1) #x7FF)) 8)))

(defun e2d-oam (e width offset)
  (declare (type e2d e) (type u8 width) (type u32 offset) (ignore e width))
  (logior (aref *or* (logand offset #x7FF)) (ash (aref *or* (logand (+ offset 1) #x7FF)) 8)))

(defun e2d-3d (e x y)
  (declare (type e2d e) (type u32 x y) (ignore e))
  ;; a 3D picture: the left half opaque blue, the right half red at alpha 15, none below line 100
  (cond ((>= y 100) 0) ((< x 128) #x1F3F0000) (t #x0F00003F)))

(defun pal16 (at c) (declare (type u32 at c)) (setf (aref *pr* at) (logand c #xFF) (aref *pr* (+ at 1)) (ash c -8)) nil)
(defun oam16 (at c) (declare (type u32 at c)) (setf (aref *or* at) (logand c #xFF) (aref *or* (+ at 1)) (ash c -8)) nil)
(defun v16 (space at c)
  (declare (type u8 space) (type u32 at c))
  (setf (aref *vr* (vat space at)) (logand c #xFF) (aref *vr* (vat space (+ at 1))) (ash c -8)) nil)

(declaim (type e2d *a* *b*))
(defvar *a* (make-e2d))
(defvar *b* (make-e2d))

(defun w (e at v) (declare (type e2d e) (type u32 at v)) (e2d-io-write e 32 at v))
(defun out (e x) (declare (type e2d e) (type u32 x)) (aref (e2d-out e) x))

(defun hash-line (h e)
  (declare (type u64 h) (type e2d e))
  (dotimes (x 256) (setq h (wrap 64 (* (logxor h (out e x)) 1099511628211))))
  h)

(defun put-hex (s v)
  (host-write-string s) (host-write-hex v 8) (host-newline))

(define-entry main "main" ()
  (let ((a *a*) (b *b*) (h 14695981039346656037))
    (declare (type u64 h))
    (e2d-reset a 0) (e2d-reset b 1)
    ;; palette: backdrop dark grey, BG colours 1 red 2 green 3 white, OBJ colour 1 yellow
    (pal16 0 #x0842) (pal16 2 #x001F) (pal16 4 #x03E0) (pal16 6 #x7FFF) (pal16 #x202 #x03FF)
    (pal16 #x400 #x7C00)                                     ; engine B's backdrop blue
    ;; BG0 text 16 colours: tiles at 0, map at 800h; tile 1 all colour 1, tile 2 colour 2
    (dotimes (i 32) (setf (aref *vr* (+ 32 i)) #x11 (aref *vr* (+ 64 i)) #x22))
    (dotimes (i 1024) (v16 0 (+ #x800 (* 2 i)) (if (< (mod i 32) 16) 1 2)))
    (w a #x08 (logior (ash 1 8) 1))                          ; BG0CNT: map 800h, priority 1; BG1CNT 0
    (w a #x00 (logior 0 (ash 1 8) (ash 1 16)))               ; DISPCNT: mode 0, BG0, display graphics
    (e2d-frame-start a)
    (e2d-line a 0)
    (put-hex "text BG0: x 0 red (3E), x 200 green (3E00), x 128 green (3E00) " (out a 0))
    (put-hex "  x 200 " (out a 200)) (put-hex "  x 128 " (out a 128))
    ;; scroll by 4: x 124 shows map x 128: green
    (w a #x10 4) (e2d-line a 1)
    (put-hex "scrolled 4: x 124 (3E00) x 123 (3E) " (out a 124)) (put-hex "  x 123 " (out a 123))
    (w a #x10 0)
    ;; an object: 8 x 8, 16 colours, tile 3 (colour 1 yellow), at 20, 2; priority 0
    (dotimes (i 32) (setf (aref *vr* (+ (vat 1 0) 96 i)) #x11))
    (oam16 0 2) (oam16 2 20) (oam16 4 3)
    (dotimes (n 127) (oam16 (* 8 (+ n 1)) #x200))           ; the others hidden
    (w a #x00 (logior (ash 1 8) (ash 1 12) (ash 1 16)))
    (e2d-line a 4)
    (put-hex "object at 20..27: x 20 yellow (3E3E), x 28 red (3E) " (out a 20)) (put-hex "  x 28 " (out a 28))
    ;; window 0 over x 0..9, inside: objects only; outside: everything
    (w a #x40 10) (w a #x44 192) (w a #x48 #x10) (w a #x4A #x3F)
    (w a #x00 (logior (ash 1 8) (ash 1 12) (ash 1 13) (ash 1 16)))
    (e2d-line a 4)
    (put-hex "window 0 x 0-9 objects only: x 5 backdrop (40404), x 10 red (3E) " (out a 5)) (put-hex "  x 10 " (out a 10))
    (w a #x00 (logior (ash 1 8) (ash 1 12) (ash 1 16)))
    ;; alpha blending: BG0 first target over the backdrop, 8/16 + 8/16: red 3E -> (3E*8+04*8+8)>>4 = 21, g b (4*8+8)>>4 = 2
    (w a #x50 (logior 1 (ash 1 6) (ash #x20 8))) (w a #x52 (logior 8 (ash 8 8)))
    (e2d-line a 5)
    (put-hex "BG0 blended 8:8 over the backdrop (20221) " (out a 0))
    ;; brighten 8: red 3E -> 3E + ((63-62)*8+8)>>4 = 3F, g b 0 + (63*8+8)>>4 = 32 (20h)
    (w a #x50 (logior 1 (ash 2 6))) (w a #x54 8)
    (e2d-line a 5)
    (put-hex "BG0 brightened 8 (20203F) " (out a 0))
    (w a #x50 0)
    ;; master brightness: down 16 = black; up 8 of red 3E: 3E + (1*8)>>4 = 3E, g b (63*8)>>4 = 1F
    (w a #x6C (logior (ash 2 14) 16)) (e2d-line a 5)
    (put-hex "master down 16 (0) " (out a 0))
    (w a #x6C (logior (ash 1 14) 8)) (e2d-line a 5)
    (put-hex "master up 8 (1F1F3E) " (out a 0))
    (w a #x6C 0)
    ;; the 3D picture as BG0 above the text BG1 (priority 1 -> BG1 priority 1 too, BG0 drawn later wins):
    ;; x 10 opaque blue (3F0000); x 200 red at alpha 15 over BG1's green with BLDCNT second target BG1:
    ;; r (3F*16 + 0*16 + 16)>>5 = 20, g (0*16 + 3E*16 + 16)>>5 = 1F
    (w a #x08 (logior (ash (logior (ash 1 8) 1) 16) 0))      ; BG0CNT 0, BG1CNT map 800h priority 1
    (w a #x50 (ash 2 8))
    (w a #x00 (logior 8 (ash 3 8) (ash 1 16)))
    (e2d-line a 10)
    (put-hex "3D opaque blue at x 10 (3F0000) " (out a 10))
    (put-hex "3D red alpha 15 over BG1 green at x 200 (1F20) " (out a 200))
    (w a #x50 0)
    ;; display mode 2: LCDC bank A (DISPCNT bits 18-19 = 0) pixel 0 of line 3
    (v16 4 (* 2 (* 3 256)) #x7FFF)
    (w a #x00 (ash 2 16)) (e2d-line a 3)
    (put-hex "VRAM display: white (3E3E3E) " (out a 0))
    ;; display mode 3: the main memory FIFO; the second word's first pixel is x 2
    (e2d-frame-start a)
    (w a #x68 #x001F7C00) (w a #x68 #x03E0)
    (w a #x00 (ash 3 16)) (e2d-line a 0)
    (put-hex "main memory display: x 0 blue (3E0000) x 1 red (3E) x 2 green (3E00) " (out a 0))
    (put-hex "  x 1 " (out a 1)) (put-hex "  x 2 " (out a 2))
    ;; engine B off: white; display 0: white
    (setf (e2d-on b) 0) (e2d-line b 0)
    (put-hex "engine B off (3F3F3F) " (out b 0))
    (setf (e2d-on b) 1) (w b #x00 (ash 1 16)) (e2d-line b 0)
    (put-hex "engine B's backdrop blue (3E0000) " (out b 0))
    ;; a capture of 256 x 64 of source A (graphics) into bank B: the text BG's red at x 0 as 1Fh with alpha
    (w a #x08 (logior (ash 1 8) 1))
    (w a #x00 (logior (ash 1 8) (ash 1 16)))
    (w a #x64 (logior (ash 1 16) (ash 1 20) (ash 1 31)))
    (e2d-frame-start a)
    (dotimes (y 192) (e2d-line a y))
    (put-hex "captured line 0 x 0 red (801F) " (e2d-vram a 16 +sp-lcdc+ #x20000))
    (put-hex "captured line 63 x 200 green (83E0) " (e2d-vram a 16 +sp-lcdc+ (+ #x20000 (* 2 (+ (* 63 256) 200)))))
    (put-hex "DISPCAPCNT bit 31 after the capture (0) " (bit-at (e2d-capcnt a) 31))
    ;; display mode 2 shows bank B while a capture writes it (Golden Sun: Dark Dawn's two 3D screens): a line
    ;; shows what the bank held, the last capture's red, while the capture writes the backdrop's blue over it
    (pal16 0 #x7C00)
    (w a #x00 (logior (ash 2 16) (ash 1 18)))
    (w a #x64 (logior (ash 1 16) (ash 1 20) (ash 1 31)))
    (e2d-frame-start a)
    (e2d-line a 0)
    (put-hex "shown while captured: the last capture's red (13E) " (out a 0))
    (put-hex "  the capture's blue (FC00) " (e2d-vram a 16 +sp-lcdc+ #x20000))
    (w a #x64 0)
    ;; a frame of every part: an extended 256-colour bitmap BG3 rotated, an affine object, BG2 affine,
    ;; mosaic, both windows, darken
    (dotimes (i 65536) (setf (aref *vr* (+ #x10000 i)) (logand (* i 7) #xFF)))
    (dotimes (i 256) (pal16 (* 2 i) (logand (* i 977) #x7FFF)) (pal16 (+ #x200 (* 2 i)) (logand (* i 331) #x7FFF)))
    (dotimes (i 32) (setf (aref *vr* (+ (vat 1 0) 128 i)) (logand (* i 37) #xFF)))
    (oam16 8 (logior 40 (ash 3 8) #x1000)) (oam16 10 (logior 100 (ash 1 14))) (oam16 12 (logior 4 (ash 1 12)))
    (oam16 6 200) (oam16 14 30) (oam16 22 (- 65536 30)) (oam16 30 200)
    (w a #x0C (logior (ash (logior #x84 (ash 4 8) (ash 1 14) 3) 16) (logior 2 (ash 2 8) #x40)))  ; BG2CNT, BG3CNT
    (w a #x30 (logior 200 (ash 60 16))) (w a #x34 (logior (- 65536 60) (ash 200 16)))
    (w a #x38 (ash 10 8)) (w a #x3C (ash 20 8))
    (w a #x20 #x0100) (w a #x24 (ash #x0100 16))
    (w a #x4C #x3322)
    (w a #x40 (logior 100 (ash 30 8) (ash (logior 250 (ash 120 8)) 16))) (w a #x44 (logior 120 (ash 40 8) (ash (logior 180 (ash 90 8)) 16)))
    (w a #x48 (logior #x3B (ash #x1E 8))) (w a #x4A (logior #x2F (ash #x3F 8)))
    (w a #x50 (logior #x0C (ash 3 6))) (w a #x54 6)
    (w a #x00 (logior 4 (ash #x1F 8) #x6000 (ash 1 16) (ash 1 22) #x10))
    (e2d-frame-start a)
    (dotimes (y 192) (e2d-line a y) (setq h (hash-line h a)))
    (host-write-string "frame hash ") (host-write-hex h 16)
    (host-write-string " lines ") (host-write-udec (e2d-lines a))
    (host-write-string " captures ") (host-write-udec (e2d-captured a))
    (host-newline)))

#-ctil (main)
