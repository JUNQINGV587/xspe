;;;; cap.lisp - engine A's display capture: a line of its graphics, the 3D picture, VRAM or main memory, into VRAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; DISPCAPCNT (4000064h, [GBATEK] "DS Display Capture" *(unverified)*):
;;;; bits 0-4 EVA, 8-12 EVB, 16-17 the VRAM bank written (A-D), 18-19 the
;;;; write offset (x 8000h), 20-21 the size (128 x 128, 256 x 64, 256 x 128,
;;;; 256 x 192), 24 source A (0 the engine's graphics, 1 the 3D picture
;;;; alone), 25 source B (0 the VRAM bank DISPCNT bits 18-19 name, at the
;;;; read offset of bits 26-27, 1 the main memory display), 29-30 what is
;;;; captured (0 A, 1 B, 2 and 3 A and B blended), 31 on (cleared when the
;;;; capture's last line is written). The arithmetic is melonDS's
;;;; GPU.cpp DoCapture as [SCARLETNX-NDSGPU]'s compose.comp has it: 5 bits
;;;; a channel, alpha bit 15. A capture starts at a frame's start
;;;; (e2d-frame-start); each line is captured when the engine draws it.

(in-package :isa.nds2d)

(defun e2d-capture-line (e line)
  "line LINE of the capture into the LCDC bank DISPCAPCNT names"
  (declare (type e2d e) (type u32 line))
  (let* ((cap (e2d-capcnt e)) (cnt (e2d-dispcnt e)) (size (bit-field cap 20 2))
         (w (if (= size 0) 128 256))
         (h (cond ((= size 1) 64) ((= size 3) 192) (t 128)))
         (source (bit-field cap 29 2)) (eva (min 16 (bit-field cap 0 5))) (evb (min 16 (bit-field cap 8 5)))
         (roff (if (= (bit-field cnt 16 2) 2) 0 (* (bit-field cap 26 2) #x8000)))
         (rbank (* (bit-field cnt 18 2) #x20000)) (wbank (* (bit-field cap 16 2) #x20000))
         (woff (* (bit-field cap 18 2) #x8000)))
    (declare (type u32 cap cnt size w h source eva evb roff rbank wbank woff))
    (when (>= line h) (return-from e2d-capture-line nil))
    (dotimes (x w)
      (let ((a 0) (aa 1) (b 0) (ba 0) (d 0) (da 0) (c 0))
        (declare (type u32 a aa b ba d da c))
        (if (= (bit-at cap 24) 1)
            (let ((p (e2d-3d e x line)))
              (declare (type u32 p))
              (setq a (logand p #xFFFFFF) aa (if (= (ash p -24) 0) 0 1)))
            (setq a (aref (e2d-shown e) x)))
        ;; A at 5 bits a channel
        (setq a (logior (ash (bit-field a 0 8) -1) (ash (ash (bit-field a 8 8) -1) 8) (ash (ash (bit-field a 16 8) -1) 16)))
        (setq c (if (= (bit-at cap 25) 1)
                    (aref (e2d-mmem e) (+ (* line 256) x))
                    (e2d-vram e 16 +sp-lcdc+ (+ rbank (logand (+ roff (* 2 (+ (* line 256) x))) #x1FFFF)))))
        (setq b (logior (bit-field c 0 5) (ash (bit-field c 5 5) 8) (ash (bit-field c 10 5) 16)) ba (bit-at c 15))
        (cond ((= source 0) (setq d a da aa))
              ((= source 1) (setq d b da ba))
              (t (dotimes (i 3)
                   (setq d (logior d (ash (min 31 (ash (+ (* (bit-field a (* 8 i) 8) aa eva) (* (bit-field b (* 8 i) 8) ba evb) 8) -4))
                                          (* 8 i)))))
                 (setq da (logior (if (> eva 0) aa 0) (if (> evb 0) ba 0)))))
        (e2d-vram-write e 16 +sp-lcdc+ (+ wbank (logand (+ woff (* 2 (+ (* line w) x))) #x1FFFF))
                        (logior (bit-field d 0 5) (ash (bit-field d 8 5) 5) (ash (bit-field d 16 5) 10) (ash da 15)))))
    (when (= line (- h 1))
      ;; the capture done: bit 31 cleared
      (setf (aref (e2d-regs e) #x67) (logand (aref (e2d-regs e) #x67) #x7F)
            (e2d-capturing e) 0
            (e2d-captured e) (+ (e2d-captured e) 1))))
  nil)
