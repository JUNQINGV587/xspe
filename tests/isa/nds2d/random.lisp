;;;; random.lisp - the 2D engine on frames of pseudo-random registers and memories: each frame's hash.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The hand-made lines of line.lisp and agb.lisp check each rule with a
;;;; value worked out by hand; these frames check that the rules keep giving
;;;; the same pixels whatever the engine's state, so a rewrite of how a line
;;;; is made (the layers' order, the windows, the effects, mosaic, the
;;;; objects) cannot change one pixel unseen. The memories are the test's
;;;; own (the hooks over arrays, as line.lisp's and agb.lisp's): VRAM is
;;;; filled once from a fixed xorshift64 sequence; each frame takes its
;;;; registers, palette and OAM from the same sequence, and some registers
;;;; change again between lines, as a game's HBlank DMA changes them. The
;;;; 3D picture (engine A's BG0 on the DS) is a hash of the pixel and the
;;;; frame. Each frame prints the hash of its lines (what the engine shows,
;;;; e2d-out, and its graphics before the master brightness, e2d-shown).
;;;; Built as the DS's engine (nds2d_random: engines A and B, frames in
;;;; turn) or the GBA's (nds2d_agb_random, agbbuild.lisp first: engine A).

(in-package :isa.nds2d)

(declaim (type (simple-array (unsigned-byte 8) (655360)) *vr*)
         (type (simple-array (unsigned-byte 8) (2048)) *pr* *or*)
         (type u64 *seed* *pic*))
(defvar *vr* (make-array 655360 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *pr* (make-array 2048 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *or* (make-array 2048 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *seed* #x9E3779B97F4A7C15)
(defvar *pic* 0)

(defun rnd ()
  "the sequence's next number (xorshift64)"
  (let ((x *seed*))
    (declare (type u64 x))
    (setq x (logxor x (wrap 64 (ash x 13))))
    (setq x (logxor x (ash x -7)))
    (setq x (logxor x (wrap 64 (ash x 17))))
    (setq *seed* x)
    x))

(defun rnd-below (n)
  (declare (type u32 n))
  (mod (ash (rnd) -16) n))

;; the DS: five spaces of 128 KiB (+sp-...+); the GBA: the backgrounds' VRAM from 0, the objects' 32 KiB from
;; 10000h, as agb.lisp's
(defun vat (space offset)
  (declare (type u8 space) (type u32 offset))
  (agb-or (if (= space +sp-obj+) (+ #x10000 (logand offset #x7FFF)) (logand offset #x1FFFF))
          (+ (* space 131072) (logand offset #x1FFFF))))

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
  "the frame's 3D picture: a hash of the pixel; alpha 0 (nothing drawn) at about a pixel in four"
  (declare (type e2d e) (type u32 x y) (ignore e))
  (let ((h (wrap 64 (* (logxor *pic* (+ (* y 256) x)) #x9E3779B97F4A7C15))))
    (declare (type u64 h))
    (logand (ash h -32) (if (= (logand (ash h -24) 3) 0) #x003F3F3F #x1F3F3F3F))))

(declaim (type e2d *a* *b*))
(defvar *a* (make-e2d))
(defvar *b* (make-e2d))

;; the registers a frame takes: every byte from 08h to 5Fh, DISPCNT's, DISPCAPCNT's off, MASTER_BRIGHT's
(defun random-registers (e frame)
  (declare (type e2d e) (type u32 frame))
  (dotimes (i #x58) (e2d-io-write e 8 (+ 8 i) (rnd-below 256)))
  ;; in half the frames BG2's and BG3's transforms near the identity and their reference points within the first
  ;; 128 dots and lines, so that the rotated, bitmap and large backgrounds show their texels, not only what lies
  ;; outside them
  (when (< (mod frame 4) 2)
    (dotimes (k 2)
      (let ((at (+ #x20 (* 16 k))))
        (e2d-io-write e 16 at (wrap 16 (+ #xC0 (rnd-below 128))))
        (e2d-io-write e 16 (+ at 2) (wrap 16 (- (rnd-below 128) 64)))
        (e2d-io-write e 16 (+ at 4) (wrap 16 (- (rnd-below 128) 64)))
        (e2d-io-write e 16 (+ at 6) (wrap 16 (+ #xC0 (rnd-below 128))))
        (e2d-io-write e 32 (+ at 8) (rnd-below #x8000))
        (e2d-io-write e 32 (+ at 12) (rnd-below #x8000)))))
  ;; DISPCNT: any mode, layers, windows and bits, but the display shows the graphics (DS bits 16-17 = 1) and
  ;; the forced blank (bit 7) only in a frame of sixteen
  (e2d-io-write e 32 0 (logior (logand (wrap 32 (rnd)) (lognot #x00030080)) #x10000 (if (= (mod frame 16) 15) #x80 0)))
  (e2d-io-write e 32 #x64 0)
  (e2d-io-write e 16 #x6C (rnd-below 65536))
  nil)

;; between lines: a register of 08h-55h written again, at about one line in four
(defun random-line-write (e)
  (declare (type e2d e))
  (when (= (rnd-below 4) 0)
    (e2d-io-write e 8 (+ 8 (rnd-below #x4E)) (rnd-below 256)))
  nil)

(defun hash-line (h e)
  (declare (type u64 h) (type e2d e))
  (dotimes (x (e2d-width))
    (setq h (wrap 64 (* (logxor h (aref (e2d-out e) x)) 1099511628211)))
    (setq h (wrap 64 (* (logxor h (aref (e2d-shown e) x)) 1099511628211))))
  h)

(define-entry main "main" ()
  (let ((all 14695981039346656037))
    (declare (type u64 all))
    (e2d-reset *a* 0) (e2d-reset *b* 1)
    (dotimes (i 655360) (setf (aref *vr* i) (logand (rnd) #xFF)))
    (dotimes (frame 64)
      (let ((e (agb-or *a* (if (= (logand frame 1) 0) *a* *b*))) (h 14695981039346656037))
        (declare (type e2d e) (type u64 h))
        (dotimes (i 2048) (setf (aref *pr* i) (logand (rnd) #xFF) (aref *or* i) (logand (rnd) #xFF)))
        (setq *pic* (rnd))
        (random-registers e frame)
        (e2d-frame-start e)
        (dotimes (y (agb-or 160 192))
          (e2d-line e y)
          (setq h (hash-line h e))
          (random-line-write e))
        (setq all (wrap 64 (* (logxor all h) 1099511628211)))
        (host-write-string "frame ") (host-write-udec frame)
        (host-write-string " engine ") (host-write-udec (e2d-id e))
        (host-write-string " DISPCNT ") (host-write-hex (e2d-dispcnt e) 8)
        (host-write-string " hash ") (host-write-hex h 16)
        (host-newline)))
    (host-write-string "all frames ") (host-write-hex all 16)
    (host-newline)))

#-ctil (main)
