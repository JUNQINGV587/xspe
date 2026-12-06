;;;; gpu.lisp - the GBA's display on the board: the 2D engine as the GBA's, its memories, its registers, the frame.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The glue between the board and src/isa/nds2d, the DS's 2D engine, which
;;;; grew from the GBA's display and is built as it with the agb-2d switch
;;;; (src/sys/gba/machine.cmake): 240 dots a line, BG modes 0-5, the colour
;;;; effects at 5 bits ([NBA] Sources/HW/PPU). The board calls:
;;;;
;;;;   (gba-gpu-io-read byte), (gba-gpu-io-write byte v mask)   the display's
;;;;     registers 000h-05Fh but DISPSTAT and VCOUNT (lcd.lisp), a halfword
;;;;     (io.lisp's merge and what a read gives are the board's)
;;;;   (gpu-line line)    a shown line made, at its horizontal blank (lcd.lisp)
;;;;   (gpu-vblank)       the frame whole, shown (GBA-GPU-SHOW, gpushow.lisp)
;;;;   (gpu-frame-start)  before line 0: the affine reference points reloaded
;;;;
;;;; and the engine reads the board's memories through its hooks: the
;;;; backgrounds' VRAM from 06000000h, the objects' 32 KiB from 06010000h,
;;;; the palette (the backgrounds' 512 bytes, then the objects') and the OAM.
;;;; Each line is made with the registers as they are at its horizontal
;;;; blank. The frame is 240 x 160, 6 bits a channel (#x00BBGGRR).

(in-package :sys.gba)

(declaim (type isa.nds2d:e2d *gba-2d*) (type (simple-array (unsigned-byte 32) (38400)) *gba-frame*)
         (type u64 *gpu-frames*))
(defvar *gba-2d* (isa.nds2d:make-e2d))
(defvar *gba-frame* (make-array 38400 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *gpu-frames* 0)

;;; ---- the engine's hooks over the board's memories ----

(defun isa.nds2d:e2d-vram (e width space offset)
  (declare (type isa.nds2d:e2d e) (type u8 width space) (type u32 offset) (ignore e))
  (let ((o (if (= space isa.nds2d:+sp-obj+) (+ #x10000 (logand offset #x7FFF)) (logand offset #x1FFFF))))
    (declare (type u32 o))
    (when (>= o +vram-size+) (setq o (- o #x8000)))
    (mem-rd width (+ +vram-base+ (logand o (lognot (- (ash width -3) 1)))))))

(defun isa.nds2d:e2d-pal (e width offset)
  (declare (type isa.nds2d:e2d e) (type u8 width) (type u32 offset) (ignore e))
  (mem-rd width (+ +pal-base+ (logand offset #x3FE))))

(defun isa.nds2d:e2d-oam (e width offset)
  (declare (type isa.nds2d:e2d e) (type u8 width) (type u32 offset) (ignore e))
  (mem-rd width (+ +oam-base+ (logand offset #x3FE))))

;;; ---- the registers ----

(defun gba-gpu-io-read (byte)
  "the display's register halfword at BYTE (000h-05Eh) as the engine holds it"
  (declare (type u32 byte))
  (logior (isa.nds2d:e2d-io-read *gba-2d* 8 byte) (ash (isa.nds2d:e2d-io-read *gba-2d* 8 (+ byte 1)) 8)))

(defun gba-gpu-io-write (byte v mask)
  "the bits MASK selects of V written to the display's register halfword at BYTE"
  (declare (type u32 byte) (type u16 v mask))
  (when (/= (logand mask #xFF) 0) (isa.nds2d:e2d-io-write *gba-2d* 8 byte (logand v #xFF)))
  (when (/= (logand mask #xFF00) 0) (isa.nds2d:e2d-io-write *gba-2d* 8 (+ byte 1) (ash v -8)))
  nil)

(defun gba-gpu-written (byte)
  "the display's register halfword at BYTE as written, all of it (the write-only ones too)"
  (declare (type u32 byte))
  (logior (aref (isa.nds2d:e2d-regs *gba-2d*) byte) (ash (aref (isa.nds2d:e2d-regs *gba-2d*) (+ byte 1)) 8)))

;;; ---- lines and frames ----

(defun gpu-line (line)
  "line LINE (0-159) made into the frame"
  (declare (type u32 line))
  (isa.nds2d:e2d-line *gba-2d* line)
  (dotimes (x 240)
    (setf (aref *gba-frame* (+ (* line 240) x)) (aref (isa.nds2d:e2d-out *gba-2d*) x)))
  nil)

(defun gpu-frame-start ()
  "before line 0: BG2's and BG3's reference points from BGxX and BGxY again"
  (isa.nds2d:e2d-frame-start *gba-2d*)
  nil)

;; the binary defines it again over the presenter (gpushow.lisp): no direct calls
(declaim (notinline gba-gpu-show))
(defun gba-gpu-show ()
  "show *gba-frame*: nothing without a presenter"
  nil)

(defun gpu-vblank ()
  "the vertical blank: the frame shown"
  (setq *gpu-frames* (+ *gpu-frames* 1))
  (gba-gpu-show)
  nil)

(defun board-frame-hash ()
  "a 64-bit FNV-1a hash of the frame (240 x 160, 6 bits a channel)"
  (let ((h #xCBF29CE484222325))
    (declare (type u64 h))
    (dotimes (i 38400)
      (setq h (wrap 64 (* (logxor h (aref *gba-frame* i)) #x100000001B3))))
    h))

(defun gba-gpu-reset ()
  (isa.nds2d:e2d-reset *gba-2d* 0)
  (setq *gpu-frames* 0)
  (dotimes (i 38400) (setf (aref *gba-frame* i) 0))
  nil)
