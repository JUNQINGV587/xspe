;;;; state.lisp - a DS 2D engine as a machine: its registers, the affine reference points, the main memory display.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The DS has two 2D engines, A (registers at 4000000h) and B (at
;;;; 4001000h), each with four backgrounds and 128 objects, windows, colour
;;;; effects, mosaic and a master brightness ([GBATEK] "DS Video", "LCD I/O
;;;; Display Control", "LCD I/O BG Control", "LCD I/O BG Rotation/Scaling",
;;;; "LCD I/O Window Feature", "LCD I/O Mosaic Function", "LCD I/O Color
;;;; Special Effects", "DS Video OBJs", "DS Video Extended Palettes", "DS
;;;; Display Capture", "DS Main Memory Display Mode", "DS Master Brightness"
;;;; *(unverified)*). Engine A alone has the 3D picture as BG0, the large
;;;; bitmap (BG mode 6), the VRAM and main memory display modes and the
;;;; capture. What each engine shows is made a line at a time (line.lisp),
;;;; with the registers as they are when the line is drawn: a register a
;;;; game changes between lines takes effect on the next line.
;;;;
;;;;   regs     the registers 00h-6Fh of the engine as written (bytes), the
;;;;            ones another area owns aside (DISPSTAT, VCOUNT: the board's;
;;;;            DISP3DCNT: the 3D engine's)
;;;;   ref-*    BG2's and BG3's internal reference points (20.8): loaded
;;;;            from BGxX and BGxY at the frame's start and when written,
;;;;            then moved by PB and PD after each line; mref-* the point at
;;;;            the first line of a mosaic block
;;;;   mmem     the main memory display's frame (256 x 192 pixels), which
;;;;            DISP_MMEM_FIFO fills two pixels a word from the frame's start
;;;;   o-*      the objects of the line being drawn (obj.lisp)
;;;;   out      the line's pixels as the engine shows it (6 bits a channel,
;;;;            #x00BBGGRR); shown the same before the master brightness
;;;;
;;;; The memories are the board's: the backgrounds' and objects' VRAM, the
;;;; extended palettes, the LCDC banks (+sp-...+), palette RAM, OAM and the
;;;; 3D picture, through hooks the machine defines again (E2D-VRAM,
;;;; E2D-VRAM-WRITE, E2D-PAL, E2D-OAM, E2D-3D). Alone they read 0.

(in-package :isa.nds2d)

;; the VRAM spaces an engine reads (the machine maps each onto its banks, by the engine's ID)
(defconstant +sp-bg+ 0)          ; the backgrounds' VRAM (A: 512 KiB, B: 128 KiB)
(defconstant +sp-obj+ 1)         ; the objects' VRAM (A: 256 KiB, B: 128 KiB)
(defconstant +sp-bgext+ 2)       ; the backgrounds' extended palettes: 4 slots of 8 KiB
(defconstant +sp-objext+ 3)      ; the objects' extended palette: 8 KiB
(defconstant +sp-lcdc+ 4)        ; the LCDC banks A-D, 128 KiB each from 0 (display mode 2, the capture)

(defstruct (e2d (:conc-name e2d-))
  (id 0 :type u8)                        ; 0 engine A, 1 engine B
  (on 1 :type u8)                        ; POWCNT1's bit for the engine (1 A, 9 B): the machine's
  (regs (make-array 112 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (112)))
  (ref-x (make-array 2 :element-type '(signed-byte 32) :initial-element 0) :type (simple-array (signed-byte 32) (2)))
  (ref-y (make-array 2 :element-type '(signed-byte 32) :initial-element 0) :type (simple-array (signed-byte 32) (2)))
  (mref-x (make-array 2 :element-type '(signed-byte 32) :initial-element 0) :type (simple-array (signed-byte 32) (2)))
  (mref-y (make-array 2 :element-type '(signed-byte 32) :initial-element 0) :type (simple-array (signed-byte 32) (2)))
  (mmem (make-array 49152 :element-type '(unsigned-byte 16) :initial-element 0) :type (simple-array (unsigned-byte 16) (49152)))
  (mmem-at 0 :type u32)
  ;; the objects of the line
  (o-col (make-array 256 :element-type '(unsigned-byte 16) :initial-element 0) :type (simple-array (unsigned-byte 16) (256)))
  (o-prio (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (256)))
  (o-kind (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (256)))
  (o-alpha (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (256)))
  (o-win (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (256)))
  ;; the line: what is shown, and the engine's graphics before the master brightness (the capture's source A)
  (out (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (256)))
  (shown (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (256)))
  ;; the capture: 1 while a frame is captured (DISPCAPCNT bit 31 at the frame's start)
  (capturing 0 :type u8)
  (lines 0 :type u64) (captured 0 :type u64))

;; (agb-or agb ds): AGB in a build of the GBA's display (the agb-2d switch), else DS: a constant of the build
(defmacro agb-or (agb ds) (if (build-has :agb-2d) agb ds))
;; a line's dots: 240 on the GBA, 256 on the DS
(defmacro e2d-width () (if (build-has :agb-2d) 240 256))

(defmacro reg8 (e at) `(aref (e2d-regs ,e) ,at))
(defmacro reg16 (e at) `(logior (aref (e2d-regs ,e) ,at) (ash (aref (e2d-regs ,e) (+ ,at 1)) 8)))
(defmacro reg32 (e at) `(logior (reg16 ,e ,at) (ash (reg16 ,e (+ ,at 2)) 16)))

;; DISPCNT: 32 bits on the DS; the GBA's is 16 (its next halfword is the green swap, which no rule here reads)
(defun e2d-dispcnt (e) (declare (type e2d e)) (agb-or (reg16 e #x00) (reg32 e #x00)))
(defun e2d-capcnt (e) (declare (type e2d e)) (reg32 e #x64))
(defun bgcnt (e bg) (declare (type e2d e) (type u8 bg)) (reg16 e (+ 8 (* 2 bg))))

;;; ---- what the board supplies ---------------------------------------------------------------

(declaim (notinline e2d-vram e2d-vram-write e2d-pal e2d-oam e2d-3d))

(defun e2d-vram (e width space offset)
  "WIDTH (8, 16, 32) bits of the engine's VRAM space SPACE (+sp-...+) at OFFSET"
  (declare (type e2d e) (type u8 width space) (type u32 offset) (ignorable e width space offset))
  0)

(defun e2d-vram-write (e width space offset value)
  "WIDTH bits of VALUE to VRAM space SPACE at OFFSET (the capture's: +sp-lcdc+)"
  (declare (type e2d e) (type u8 width space) (type u32 offset value) (ignorable e width space offset value))
  nil)

(defun e2d-pal (e width offset)
  "palette RAM (2 KiB from 5000000h) at OFFSET"
  (declare (type e2d e) (type u8 width) (type u32 offset) (ignorable e width offset))
  0)

(defun e2d-oam (e width offset)
  "OAM (2 KiB from 7000000h) at OFFSET"
  (declare (type e2d e) (type u8 width) (type u32 offset) (ignorable e width offset))
  0)

(defun e2d-3d (e x y)
  "the 3D picture's pixel X Y: R G B 6 bits (bytes 0-2), alpha 5 bits (byte 3)"
  (declare (type e2d e) (type u32 x y) (ignorable e x y))
  0)

;;; ---- the registers -------------------------------------------------------------------------
;;; ADDR is the offset from the engine's base (4000000h or 4001000h).

(defun load-ref (e k)
  "BG2's (K 0) or BG3's (1) internal reference point from BGxX and BGxY (28 bits, signed)"
  (declare (type e2d e) (type u8 k))
  (let ((at (+ #x28 (* 16 k))))
    (setf (aref (e2d-ref-x e) k) (sext 28 (logand (reg32 e at) #xFFFFFFF))
          (aref (e2d-ref-y e) k) (sext 28 (logand (reg32 e (+ at 4)) #xFFFFFFF))
          (aref (e2d-mref-x e) k) (aref (e2d-ref-x e) k) (aref (e2d-mref-y e) k) (aref (e2d-ref-y e) k)))
  nil)

(defun e2d-io-write (e width addr value)
  "a write of WIDTH bits of VALUE to the engine's register at ADDR (00h-6Fh from its base)"
  (declare (type e2d e) (type u8 width) (type u32 addr value))
  (if (and (= addr #x68) (= (e2d-id e) 0))
      ;; DISP_MMEM_FIFO: two pixels a word (one for a halfword), from the frame's start
      (dotimes (k (if (= width 32) 2 1))
        (setf (aref (e2d-mmem e) (e2d-mmem-at e)) (bit-field value (* 16 k) 16)
              (e2d-mmem-at e) (if (>= (+ (e2d-mmem-at e) 1) 49152) 0 (+ (e2d-mmem-at e) 1))))
      (progn
        (dotimes (i (ash width -3))
          (when (< (+ addr i) 112)
            (setf (reg8 e (+ addr i)) (bit-field value (* 8 i) 8))))
        ;; BG2X/Y, BG3X/Y: the internal point reloaded
        (when (and (< addr #x40) (>= (+ addr (ash width -3)) #x28))
          (when (and (< addr #x30) (>= (+ addr (ash width -3)) #x29)) (load-ref e 0))
          (when (>= (+ addr (ash width -3)) #x39) (load-ref e 1)))))
  nil)

(defun e2d-io-read (e width addr)
  "a read of the engine's register at ADDR: the readable ones as written (DISPCNT, BGxCNT,
   WININ, WINOUT, BLDCNT, BLDALPHA, DISPCAPCNT, MASTER_BRIGHT); the others read 0"
  (declare (type e2d e) (type u8 width) (type u32 addr))
  (let ((v 0))
    (declare (type u32 v))
    (dotimes (i (ash width -3))
      (let ((a (+ addr i)))
        (when (and (< a 112)
                   (or (< a 4) (and (>= a 8) (< a #x10)) (and (>= a #x48) (< a #x4C)) (and (>= a #x50) (< a #x54))
                       (and (>= a #x64) (< a #x68) (= (e2d-id e) 0)) (and (>= a #x6C) (< a #x6E))))
          (setq v (logior v (ash (reg8 e a) (* 8 i)))))))
    v))

(defun e2d-frame-start (e)
  "the frame's start (the vertical blank's end, before line 0): the reference points reloaded,
   the main memory display's FIFO back to its first pixel, a capture begun when asked"
  (declare (type e2d e))
  (load-ref e 0) (load-ref e 1)
  (setf (e2d-mmem-at e) 0)
  (setf (e2d-capturing e) (if (and (= (e2d-id e) 0) (= (bit-at (e2d-capcnt e) 31) 1)) 1 0))
  nil)

(defun e2d-reset (e id)
  (declare (type e2d e) (type u8 id))
  (dotimes (i 112) (setf (reg8 e i) 0))
  (setf (e2d-id e) id (e2d-on e) 1 (e2d-mmem-at e) 0 (e2d-capturing e) 0)
  (e2d-frame-start e)
  nil)
