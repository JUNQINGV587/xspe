;;;; board.lisp - the display's glue (src/sys/nds/gpu.lisp) as the nds board drives it: registers, lines, the vblank.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The board's memories and IRQ are the test's own: NDS-VRAM-READ,
;;;; NDS-PAL-READ, NDS-OAM-READ and NDS-IRQ-RAISE defined again over arrays
;;;; (as the board defines them; boardstub.lisp holds the stubs until branch
;;;; nds has them). Each label holds the value worked out by hand.

(in-package :sys.nds)

(declaim (type (simple-array (unsigned-byte 8) (2048)) *tpal*)
         (type (simple-array (unsigned-byte 64) (32)) *irqs*))
(defvar *tpal* (make-array 2048 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *irqs* (make-array 32 :element-type '(unsigned-byte 64) :initial-element 0))

(defun nds-vram-read (width space offset)
  (declare (type u8 width space) (type u32 offset) (ignore width space offset))
  0)

(defun nds-pal-read (width offset)
  (declare (type u8 width) (type u32 offset) (ignore width))
  (logior (aref *tpal* (logand offset #x7FF)) (ash (aref *tpal* (logand (+ offset 1) #x7FF)) 8)))

(defun nds-oam-read (width offset)
  (declare (type u8 width) (type u32 offset) (ignore width offset))
  #x0200)                                 ; every object hidden

(defun nds-irq-raise (bit)
  (declare (type u8 bit))
  (setf (aref *irqs* bit) (+ (aref *irqs* bit) 1))
  nil)

(defun io (a v) (declare (type u32 a v)) (nds-gpu-io-write 32 a v))

(defun vtx (x y)
  (declare (type s32 x y))
  (io #x400048C (logior (logand x #xFFFF) (ash (logand y #xFFFF) 16)))
  (io #x400048C 0))

(defun frame ()
  (dotimes (l 263)
    (nds-gpu-line l)
    (when (= l 192) (nds-gpu-vblank)))
  nil)

(defun px (x y) (declare (type u32 x y)) (aref *nds-frame* (+ (* y 256) x)))

(defun put-hex (s v) (host-write-string s) (host-write-hex v 8) (host-newline))

(define-entry main "main" ()
  (nds-gpu-reset)
  ;; engine B's backdrop blue (palette 400h), engine A's green
  (setf (aref *tpal* 0) #xE0 (aref *tpal* 1) #x03 (aref *tpal* #x400) #x00 (aref *tpal* #x401) #x7C)
  (io #x4000000 (logior 8 (ash 1 8) (ash 1 16)))         ; A: BG0 the 3D picture, display graphics
  (io #x4001000 (ash 1 16))                              ; B: display graphics
  (io #x4000060 0)
  (put-hex "DISPCNT read back (10108) " (nds-gpu-io-read 32 #x4000000))
  (put-hex "POWCNT1 after reset (820F) " (nds-gpu-io-read 32 #x4000304))
  ;; a red triangle over the middle of the screen
  (io #x4000580 (logior (ash 255 16) (ash 191 24)))      ; VIEWPORT
  (io #x40004A4 (logior #xC0 (ash 31 16)))               ; POLYGON_ATTR
  (io #x4000500 0)                                       ; BEGIN_VTXS triangles
  (io #x4000480 #x001F)                                  ; COLOR
  (vtx -2048 -2048) (vtx 2048 -2048) (vtx 0 2048)
  (io #x4000540 0)                                       ; SWAP_BUFFERS
  (frame)
  ;; the picture drawn at the vblank is the next frame's
  (put-hex "first frame: A's centre green (3E00) " (px 128 100))
  (frame)
  (put-hex "second frame: the triangle red (3F) " (px 128 100))
  (put-hex "  outside it, A's backdrop green (3E00) " (px 10 10))
  (put-hex "  the lower screen, B's backdrop blue (3E0000) " (px 10 300))
  ;; POWCNT1 bit 15 clear: engine A below
  (io #x4000304 #x020F)
  (frame)
  (put-hex "A below: lower screen's triangle red (3F) " (px 128 292))
  (put-hex "  the upper screen blue (3E0000) " (px 10 10))
  ;; GXSTAT's FIFO interrupt when empty (bits 30-31 = 2): raised at each line
  (io #x4000600 (ash 2 30))
  (setf (aref *irqs* 21) 0)
  (frame)
  (put-hex "GXFIFO IRQs over a frame, one a line and one at the vblank (264 = 108h) " (aref *irqs* 21))
  (put-hex "geometry FIFO DMA wanted with the FIFO empty (1) " (nds-gx-fifo-wants-dma))
  (host-write-string "frame hash ") (host-write-hex (nds-frame-hash) 16) (host-newline))

#-ctil (main)
