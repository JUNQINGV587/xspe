;;;; render.lisp - the VDP's picture a line at a time: planes A and B, the window, the sprites, priorities, shadow and highlight.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MDVDP] "Patterns", "Name tables", "Scrolling", "Window", "Sprites",
;;;; "Priority", "Shadow/highlight"; [GENSOFT] "VDP". A reference renderer:
;;;; each line drawn whole at its start (vdp.lisp) from the registers, VRAM,
;;;; CRAM and VSRAM as they are then.
;;;;
;;;; A pattern is 8 x 8 pixels of 4 bits, 32 bytes, a row 4 bytes, the left
;;;; pixel in a byte's high nibble. A name table entry is a word: priority
;;;; (15), palette (14-13), vertical flip (12), horizontal flip (11), the
;;;; pattern (10-0). A pixel is a palette and a colour; colour 0 is
;;;; transparent.
;;;;
;;;; Planes A and B: register 16's sizes (32, 64 or 128 cells; the value 2
;;;; is not valid: drawn as 32, said once), register 11's scroll modes. The
;;;; horizontal scroll table (register 13) holds a word for A and one for B a
;;;; line: the first line's for the whole screen (mode 00), each cell's first
;;;; line's (10), each line's (11), the first eight lines' over again (01).
;;;; VSRAM holds A's and B's vertical scroll: words 0 and 1 for the whole
;;;; screen, or words 2n and 2n + 1 for the screen's 16-pixel column n
;;;; (register 11's bit 2).
;;;;
;;;; The window replaces plane A where it is: on the lines above (DOWN 0) or
;;;; from (DOWN 1) register 18's cell row, and else in the columns left of
;;;; (RIGT 0) or from (RIGT 1) register 17's 16-pixel column. It does not
;;;; scroll; its name table (register 3) is 64 cells wide in H40, 32 in H32.
;;;;
;;;; Sprites (register 5's table, 8 bytes each: Y + 128 (bits 9-0), the
;;;; size (11-10 width, 9-8 height, in cells less one) and the link (6-0), a
;;;; name table entry, X + 128 (8-0)): the list from sprite 0 by the links,
;;;; at most 80 sprites in H40 (64 in H32), until a link of 0. On a line at
;;;; most 20 sprites (16) and 320 pixels of them (256); the next one sets the
;;;; overflow flag and is not drawn. A sprite's cells are column by column.
;;;; The first sprite in the list is in front; two opaque sprite pixels on
;;;; one place set the collision flag. A sprite at X 0 (the field 0) after a
;;;; sprite on the line at another X hides the line's later sprites [MDVDP]
;;;; "Sprite masking" *(unverified)*. The VDP's cache of the table's first
;;;; words is not described: the table is read from VRAM.
;;;;
;;;; Priority, back to front: the backdrop (register 7), B low, A low (or
;;;; the window), sprites low, B high, A high, sprites high. With register
;;;; 12's shadow/highlight bit: a pixel whose planes A and B are both low
;;;; priority is shadowed; a sprite pixel in front of the planes of palette
;;;; 3 colour 14 highlights the pixel behind it (a shadowed one is normal),
;;;; of colour 15 shadows it, and is not drawn; another sprite pixel is
;;;; normal when it is high priority or of colour 14, else as the planes
;;;; are [MDVDP] *(unverified)*. Register 0's bit 5 shows the backdrop in
;;;; the 8 leftmost pixels.

(in-package :sys.md)

(declaim (type (simple-array (unsigned-byte 8) (320)) *la* *lb* *ls* *lap* *lbp* *lsp*)
         (type u8 *said-size*))
(defparameter *la* (make-array 320 :element-type '(unsigned-byte 8) :initial-element 0))   ; A's (or the window's) pixel
(defparameter *lb* (make-array 320 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ls* (make-array 320 :element-type '(unsigned-byte 8) :initial-element 0))   ; the sprites'
(defparameter *lap* (make-array 320 :element-type '(unsigned-byte 8) :initial-element 0))  ; their priorities
(defparameter *lbp* (make-array 320 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *lsp* (make-array 320 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *said-size* 0)

(defun pattern-pixel (entry row col)
  "the pixel (palette x 16 + colour) of name table ENTRY's pattern at ROW, COL (0-7), its flips applied"
  (declare (type u16 entry) (type u32 row col))
  (let* ((r (if (logbitp 12 entry) (- 7 row) row))
         (c (if (logbitp 11 entry) (- 7 col) col))
         (b (vram8 (+ (* (logand entry #x7FF) 32) (* r 4) (ash c -1))))
         (p (if (= (logand c 1) 0) (ash b -4) (logand b 15))))
    (declare (type u32 r c) (type u8 b p))
    (if (= p 0) 0 (logior p (ash (logand (ash entry -13) 3) 4)))))

(defun plane-cells (bits)
  "register 16's size field -> cells (the value 2 is not valid: 32, said once)"
  (declare (type u8 bits))
  (case bits
    (0 32) (1 64) (3 128)
    (t (when (= *said-size* 0)
         (setq *said-size* 1)
         (say 0 "md: a plane size of register 16's value 2 is not valid: drawn as 32 cells"))
       32)))

(defun hscroll-word (y plane)
  "the horizontal scroll of PLANE (0 A, 1 B) on line Y, register 11's mode"
  (declare (type u32 y plane))
  (let ((line (case (logand (vreg 11) 3) (0 0) (1 (logand y 7)) (2 (logand y #xFFF8)) (t y))))
    (declare (type u32 line))
    (logand (vram16 (+ (ash (logand (vreg 13) #x3F) 10) (* line 4) (* plane 2))) #x3FF)))

(defun draw-plane (y plane width buf pri)
  "PLANE's (0 A, 1 B) pixels on line Y into BUF and PRI"
  (declare (type u32 y plane width) (type (simple-array (unsigned-byte 8) (320)) buf pri))
  (let* ((pw (plane-cells (logand (vreg 16) 3)))
         (ph (plane-cells (logand (ash (vreg 16) -4) 3)))
         (base (if (= plane 0) (ash (logand (vreg 2) #x38) 10) (ash (logand (vreg 4) 7) 13)))
         (hs (hscroll-word y plane))
         (column (logbitp 2 (vreg 11))))
    (declare (type u32 pw ph base hs))
    (dotimes (x width)
      (let* ((vs (logand (vsram16 (if column (+ (* 2 (ash x -4)) plane) plane)) #x3FF))
             (px (logand (- (+ x 1024) hs) (- (* pw 8) 1)))
             (py (logand (+ y vs) (- (* ph 8) 1)))
             (entry (vram16 (+ base (* 2 (+ (* (ash py -3) pw) (ash px -3)))))))
        (declare (type u32 vs px py) (type u16 entry))
        (setf (aref buf x) (pattern-pixel entry (logand py 7) (logand px 7))
              (aref pri x) (ash entry -15)))))
  nil)

(defun window-p (x y)
  "pixel X of line Y is the window's"
  (declare (type u32 x y))
  (let* ((v (vreg 18)) (h (vreg 17)) (wy (* (logand v #x1F) 8)) (wx (* (logand h #x1F) 16)))
    (declare (type u8 v h) (type u32 wy wx))
    (or (if (logbitp 7 v) (>= y wy) (< y wy))
        (if (logbitp 7 h) (>= x wx) (< x wx)))))

(defun draw-window (y width)
  "the window's pixels over plane A's on line Y"
  (declare (type u32 y width))
  (let* ((h40 (h40-p))
         (base (ash (logand (vreg 3) (if h40 #x3C #x3E)) 10))
         (ww (if h40 64 32)))
    (declare (type u32 base ww))
    (dotimes (x width)
      (when (window-p x y)
        (let ((entry (vram16 (+ base (* 2 (+ (* (ash y -3) ww) (ash x -3)))))))
          (declare (type u16 entry))
          (setf (aref *la* x) (pattern-pixel entry (logand y 7) (logand x 7))
                (aref *lap* x) (ash entry -15))))))
  nil)

(defun draw-sprites (y width)
  "the sprites' pixels on line Y, the list's limits, the overflow and collision flags"
  (declare (type u32 y width))
  (let* ((h40 (h40-p))
         (sat (ash (logand (vreg 5) (if h40 #x7E #x7F)) 9))
         (max-total (if h40 80 64)) (max-line (if h40 20 16))
         (dots 0) (on-line 0) (masked 0) (seen-x 0) (link 0) (n 0) (done 0))
    (declare (type u32 sat max-total max-line dots on-line masked seen-x link n done))
    (dotimes (x width) (setf (aref *ls* x) 0 (aref *lsp* x) 0))
    (loop while (and (= done 0) (< n max-total)) do
      (let* ((e (+ sat (* link 8)))
             (sy (logand (vram16 e) #x3FF))
             (size (vram16 (+ e 2)))
             (hc (+ (logand (ash size -8) 3) 1))
             (wc (+ (logand (ash size -10) 3) 1))
             (row (- (+ y 128) sy)))
        (declare (type u32 e sy hc wc) (type s32 row) (type u16 size))
        (when (and (>= row 0) (< row (* hc 8)))
          (if (>= on-line max-line)
              (progn (setq *vovr* 1 done 1))
              (let* ((attr (vram16 (+ e 4)))
                     (xf (logand (vram16 (+ e 6)) #x1FF))
                     (sx (- xf 128))
                     (r (if (logbitp 12 attr) (- (* hc 8) 1 row) row)))
                (declare (type u16 attr) (type u32 xf) (type s32 sx r))
                (setq on-line (+ on-line 1))
                (if (= xf 0)
                    (when (= seen-x 1) (setq masked 1))
                    (setq seen-x 1))
                (dotimes (i (* wc 8))
                  (if (>= dots width)
                      (setq *vovr* 1 done 1)
                      (progn
                        (setq dots (+ dots 1))
                        (let ((x (+ sx i)))
                          (declare (type s32 x))
                          (when (and (= masked 0) (>= x 0) (< x width))
                            (let* ((c (if (logbitp 11 attr) (- (* wc 8) 1 i) i))
                                   (tile (+ (logand attr #x7FF) (* (ash c -3) hc) (ash r -3)))
                                   (p (pattern-pixel (logior (logand attr #x6000) (logand tile #x7FF))
                                                     (logand r 7) (logand c 7))))
                              (declare (type u32 c tile) (type u8 p))
                              (when (/= p 0)
                                (if (/= (aref *ls* x) 0)
                                    (setq *vcol* 1)
                                    (setf (aref *ls* x) p (aref *lsp* x) (ash attr -15))))))))))))
          nil)
        (setq link (logand (vram16 (+ e 2)) #x7F) n (+ n 1))
        (when (= link 0) (setq done 1)))))
  nil)

(defun compose (x shadow-mode)
  "the pixel at X from the line's layers -> the BGR333 colour with its shade in bits 10-9; SHADOW-MODE 1: shadow
   and highlight on"
  (declare (type u32 x) (type u8 shadow-mode))
  (let* ((a (aref *la* x)) (b (aref *lb* x)) (s (aref *ls* x))
         (ap (aref *lap* x)) (bp (aref *lbp* x)) (sp (aref *lsp* x))
         (back (logand (vreg 7) #x3F))
         ;; the planes' pixel in front and its priority
         (plane (cond ((and (/= a 0) (= ap 1)) a)
                      ((and (/= b 0) (= bp 1)) b)
                      ((/= a 0) a)
                      ((/= b 0) b)
                      (t back)))
         (plane-hi (or (and (/= a 0) (= ap 1)) (and (/= b 0) (= bp 1))))
         (sprite-front (and (/= s 0) (or (= sp 1) (not plane-hi)))))
    (declare (type u8 a b s ap bp sp back plane))
    (if (= shadow-mode 0)
        (cram-bgr (if sprite-front s plane))
        (let ((base (if (or (= ap 1) (= bp 1)) 0 1)))   ; 0 normal, 1 shadow
          (declare (type u8 base))
          (cond ((and sprite-front (= s #x3E))
                 (logior (cram-bgr plane) (ash (if (= base 1) 0 2) 9)))
                ((and sprite-front (= s #x3F))
                 (logior (cram-bgr plane) (ash 1 9)))
                (sprite-front
                 (logior (cram-bgr s) (ash (if (or (= sp 1) (= (logand s 15) 14)) 0 base) 9)))
                (t (logior (cram-bgr plane) (ash base 9))))))))

(defun render-line (y)
  "line Y of the active display into the screen"
  (declare (type u32 y))
  (let* ((width (if (h40-p) 320 256))
         (row (+ +screen+ (* y 640))))
    (declare (type u32 width row))
    (setq *screen-w* width)
    (if (or (not (display-on-p)) (not (logbitp 2 (vreg 1))))
        (let ((c (cram-bgr (logand (vreg 7) #x3F))))
          (declare (type u16 c))
          (dotimes (x width) (mem-write 16 (+ row (* 2 x)) c :le)))
        (let ((sh (if (logbitp 3 (vreg 12)) 1 0)) (blank8 (logbitp 5 (vreg 0))))
          (declare (type u8 sh))
          (draw-plane y 1 width *lb* *lbp*)
          (draw-plane y 0 width *la* *lap*)
          (draw-window y width)
          (draw-sprites y width)
          (dotimes (x width)
            (mem-write 16 (+ row (* 2 x))
                       (if (and blank8 (< x 8)) (cram-bgr (logand (vreg 7) #x3F)) (compose x sh))
                       :le)))))
  nil)
