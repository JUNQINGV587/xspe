;;;; color.lisp - the Game Boy Color on the Game Boy's area: its speed switch, banks, palette registers, HDMA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PANDOCS "CGB Registers", "Palettes", "VRAM Banks", "VRAM Tile Data", "LCDC.0", "Object Attributes",
;;;; "Drawing priority", "HDMA", "CPU speed switch"]. Loaded after src/sys/gb's files, this file defines again the
;;;; hooks they leave for the Color (io-read-more, io-write-more, gb-stop-insn, ppu-hblank, color-power-on);
;;;; the line with the Color's attributes and palettes is the Game Boy's own (src/sys/gb/ppu.lisp, by its model):
;;;;
;;;; - KEY1 ($FF4D): bit 0 asks for the speed switch, bit 7 reads the speed; STOP with bit 0 set switches it (and
;;;;   clears bit 0 and DIV) instead of stopping. In double speed an M-cycle is 2 dots (mem.lisp).
;;;; - VBK ($FF4F) picks VRAM's bank at $8000 (bit 0), SVBK ($FF70) work RAM's at $D000 (bits 0-2, 0 meaning 1).
;;;; - BCPS/BCPD ($FF68/$FF69) and OCPS/OCPD ($FF6A/$FF6B): 64 bytes of colours each, eight palettes of four
;;;;   RGB555 colours, the index's bit 7 moving it on after each data write; mode 3 hides them (reads $FF, writes
;;;;   lost).
;;;; - OPRI ($FF6C) bit 0: 0 objects by OAM order (the Color's), 1 by X (the Game Boy's).
;;;; - HDMA1-HDMA5 ($FF51-$FF55): a copy of 16-byte blocks from the source (its low 4 bits 0) to VRAM ($8000 +
;;;;   the destination's 13 bits, low 4 0). A write to HDMA5 with bit 7 clear copies its blocks (bits 0-6, + 1)
;;;;   at once, the CPU held 8 M-cycles a block (16 in double speed); with bit 7 set one block at each HBlank
;;;;   with the LCD on, 8 M-cycles held each; bit 7 clear while that runs stops it. HDMA5 reads the blocks left
;;;;   less 1, bit 7 set when none runs.
;;;; - The line in the Color's mode: each map entry's attributes in bank 1 (palette, bits 0-2; the tile's bank,
;;;;   3; X flip, 5; Y flip, 6; over objects, 7); an object's palette in bits 0-2 and its tile's bank in bit 3;
;;;;   LCDC bit 0 clear puts every object over the background and the window; an opaque background pixel
;;;;   (colour 1-3) shows over an object when its own bit 7 or the object's is set. In the Game Boy's mode (a
;;;;   cartridge whose header has no Color flag) the line is the Game Boy's, its shades through background
;;;;   palette 0 and object palettes 0 and 1, which the boot ROM fills from its table of games; without one,
;;;;   they are set to white, two greys and black ($7FFF $5294 $294A $0000), a choice.
;;;;
;;;; The screen holds RGB555 colours (present.lisp converts each 5-bit component as (c << 3) | (c >> 2)).
(in-package :sys.gb)

(declaim (type u8 *key1* *bcps* *ocps* *hdma-src-hi* *hdma-src-lo* *hdma-dst-hi* *hdma-dst-lo*
               *hdma-left* *hdma-on* *ff72* *ff73* *ff74* *ff75*))
(defparameter *key1* 0)                 ; bit 0: the speed switch asked for
(defparameter *bcps* 0)
(defparameter *ocps* 0)
(defparameter *hdma-src-hi* 0)
(defparameter *hdma-src-lo* 0)
(defparameter *hdma-dst-hi* 0)
(defparameter *hdma-dst-lo* 0)
(defparameter *hdma-left* 0)            ; HBlank DMA: the blocks left less 1
(defparameter *hdma-on* 0)              ; 1: an HBlank DMA runs
(defparameter *ff72* 0)                 ; $FF72-$FF75: registers that only keep what is written
(defparameter *ff73* 0)
(defparameter *ff74* 0)
(defparameter *ff75* 0)

(defun color-power-on ()
  "the Color's registers at power on; in the Game Boy's mode the compatibility palettes (a choice: no boot ROM
   table of games)"
  (setq *key1* 0 *bcps* 0 *ocps* 0 *opri* (if (= *cgb* 1) 0 1) *hdma-src-hi* 0 *hdma-src-lo* 0 *hdma-dst-hi* 0
        *hdma-dst-lo* 0 *hdma-left* #x7F *hdma-on* 0 *ff72* 0 *ff73* 0 *ff74* 0 *ff75* 0)
  (dotimes (i 64) (setf (aref *bg-pal* i) #xFF (aref *obj-pal* i) #xFF))
  (when (= *cgb* 0)
    (dotimes (p 3)
      (dotimes (k 4)
        (let ((c (case k (0 #x7FFF) (1 #x5294) (2 #x294A) (t 0))))
          (declare (type u16 c))
          (if (= p 0)
              (setf (aref *bg-pal* (* 2 k)) (logand c #xFF) (aref *bg-pal* (+ (* 2 k) 1)) (ash c -8))
              (setf (aref *obj-pal* (+ (* 8 (- p 1)) (* 2 k))) (logand c #xFF)
                    (aref *obj-pal* (+ (* 8 (- p 1)) (* 2 k) 1)) (ash c -8)))))))
  nil)

;;; ---- the registers ------------------------------------------------------------------------------------

(defun io-read-more (a)
  "the Color's registers ($FF4C-$FF7F); in the Game Boy's mode only those its hardware keeps"
  (declare (type u16 a))
  (cond ((= a #xFF4D) (if (= *cgb* 1) (logior (ash *double* 7) #x7E (logand *key1* 1)) #xFF))
        ((= a #xFF4F) (if (= *cgb* 1) (logior #xFE *vbk*) #xFF))
        ((= a #xFF55) (if (= *cgb* 1) (logior (if (= *hdma-on* 1) 0 #x80) (logand *hdma-left* #x7F)) #xFF))
        ((= a #xFF68) (if (= *cgb* 1) (logior *bcps* #x40) #xFF))
        ((= a #xFF69) (if (or (= *cgb* 0) (vram-blocked-p)) #xFF (aref *bg-pal* (logand *bcps* 63))))
        ((= a #xFF6A) (if (= *cgb* 1) (logior *ocps* #x40) #xFF))
        ((= a #xFF6B) (if (or (= *cgb* 0) (vram-blocked-p)) #xFF (aref *obj-pal* (logand *ocps* 63))))
        ((= a #xFF6C) (if (= *cgb* 1) (logior #xFE *opri*) #xFF))
        ((= a #xFF70) (if (= *cgb* 1) (logior #xF8 *svbk*) #xFF))
        ((= a #xFF72) *ff72*)
        ((= a #xFF73) *ff73*)
        ((= a #xFF74) (if (= *cgb* 1) *ff74* #xFF))
        ((= a #xFF75) (logior *ff75* #x8F))
        (t #xFF)))

(defun io-write-more (a v)
  (declare (type u16 a) (type u8 v))
  (cond ((= *cgb* 0)
         (cond ((= a #xFF72) (setq *ff72* v)) ((= a #xFF73) (setq *ff73* v)) ((= a #xFF75) (setq *ff75* (logand v #x70)))
               (t nil)))
        ((= a #xFF4D) (setq *key1* (logand v 1)))
        ((= a #xFF4F) (setq *vbk* (logand v 1)))
        ((= a #xFF51) (setq *hdma-src-hi* v))
        ((= a #xFF52) (setq *hdma-src-lo* (logand v #xF0)))
        ((= a #xFF53) (setq *hdma-dst-hi* (logand v #x1F)))
        ((= a #xFF54) (setq *hdma-dst-lo* (logand v #xF0)))
        ((= a #xFF55) (hdma-write v))
        ((= a #xFF68) (setq *bcps* (logand v #xBF)))
        ((= a #xFF69) (unless (vram-blocked-p) (setf (aref *bg-pal* (logand *bcps* 63)) v))
                      (when (logbitp 7 *bcps*) (setq *bcps* (logior #x80 (logand (+ *bcps* 1) 63)))))
        ((= a #xFF6A) (setq *ocps* (logand v #xBF)))
        ((= a #xFF6B) (unless (vram-blocked-p) (setf (aref *obj-pal* (logand *ocps* 63)) v))
                      (when (logbitp 7 *ocps*) (setq *ocps* (logior #x80 (logand (+ *ocps* 1) 63)))))
        ((= a #xFF6C) (setq *opri* (logand v 1)))
        ((= a #xFF70) (setq *svbk* (max 1 (logand v 7))))
        ((= a #xFF72) (setq *ff72* v))
        ((= a #xFF73) (setq *ff73* v))
        ((= a #xFF74) (setq *ff74* v))
        ((= a #xFF75) (setq *ff75* (logand v #x70)))
        (t nil))
  nil)

;;; ---- HDMA --------------------------------------------------------------------------------------------

(defun hdma-block ()
  "one 16-byte block from the source to VRAM, both moved on, the CPU held 8 M-cycles (16 in double speed)"
  (let ((src (logior (ash *hdma-src-hi* 8) *hdma-src-lo*))
        (dst (logior (ash *hdma-dst-hi* 8) *hdma-dst-lo*)))
    (declare (type u16 src dst))
    (dotimes (k 16)
      (mem-write 8 (+ +vram+ (* *vbk* #x2000) (logand (+ dst k) #x1FFF)) (gb-peek8 (logand (+ src k) #xFFFF))))
    (let ((s (logand (+ src 16) #xFFFF)) (d (logand (+ dst 16) #x1FFF)))
      (declare (type u16 s d))
      (setq *hdma-src-hi* (ash s -8) *hdma-src-lo* (logand s #xFF) *hdma-dst-hi* (ash d -8) *hdma-dst-lo* (logand d #xFF))))
  (dotimes (k (if (= *double* 1) 16 8)) (gb-mcycle))
  nil)

(defun hdma-write (v)
  "HDMA5: a general copy at once (bit 7 clear), an HBlank one (set), or the HBlank one stopped"
  (declare (type u8 v))
  (cond ((and (= *hdma-on* 1) (not (logbitp 7 v)))
         (setq *hdma-on* 0 *hdma-left* (logand v #x7F)))
        ((logbitp 7 v)
         (setq *hdma-on* 1 *hdma-left* (logand v #x7F)))
        (t
         (dotimes (k (+ (logand v #x7F) 1)) (hdma-block))
         (setq *hdma-left* #x7F)))
  nil)

(defun ppu-hblank ()
  "an HBlank with the LCD on: the HBlank DMA's next block"
  (when (= *hdma-on* 1)
    (hdma-block)
    (if (= *hdma-left* 0)
        (setq *hdma-on* 0 *hdma-left* #x7F)
        (setq *hdma-left* (- *hdma-left* 1))))
  nil)

;;; ---- the speed switch -------------------------------------------------------------------------------

(defun gb-stop-insn (cpu)
  "STOP: with KEY1's bit 0 set in the Color's mode, the speed switched, the bit and DIV cleared; else the Game
   Boy's STOP"
  (declare (type gbsm83 cpu))
  (if (and (= *cgb* 1) (= (logand *key1* 1) 1))
      (progn (div-write) (setq *double* (logxor *double* 1) *key1* 0))
      (progn (div-write) (setf (gbsm83-halt cpu) 1) (setq *stopped* 1)))
  nil)
