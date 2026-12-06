;;;; ppu.lisp - the Game Boy's PPU: the modes and their lengths, LY and LYC, the STAT interrupt, a line's pixels.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PANDOCS "Rendering overview", "LCD Status Registers", "LCDC", "OAM",
;;;; "Tile Data", "Tile Maps", "Window", "Palettes", "Accessing VRAM and OAM"].
;;;; A line is 456 dots: mode 2 (the OAM scan) for 80, mode 3 (the pixels) for
;;;; 172 dots plus SCX mod 8, 6 for a window on the line and 6 to 11 for each
;;;; object (Pan Docs' "OBJ penalty algorithm"), mode 0 for the rest; lines 144 to
;;;; 153 are mode 1, entered with the VBlank interrupt. LY reads 0 four dots into
;;;; line 153 (Pan Docs: "a few dots"; four is a choice), and LYC compares with
;;;; the LY the CPU reads. The STAT interrupt line is the OR of the selected
;;;; conditions (mode 0, 1, 2, LYC = LY), and the interrupt is requested on its
;;;; rising edge, so a condition that stays high blocks another. At line 144's
;;;; start the mode 2 select counts too, for one M-cycle: a monochrome console
;;;; requests the STAT interrupt with VBlank when only bit 5 is set ([MOONEYE]
;;;; ppu/vblank_stat_intr-GS, checked on the DMG, MGB, SGB and SGB2).
;;;;
;;;; A line's pixels are made at the start of its mode 3 from the registers then:
;;;; the background, the window (its own line counter, from WY = LY and x >= WX -
;;;; 7) and up to 10 objects, picked in OAM order by the scan; between objects the
;;;; smaller X wins, then the earlier one; an object's pixel shows where it is
;;;; opaque, unless its BG-over-OBJ bit is set and the background's colour is not
;;;; 0. A register changed during mode 3 shows from the next line (raster effects
;;;; within a line are not described). The screen holds each pixel's shade, 0 to
;;;; 3, after its palette.
;;;;
;;;; During mode 3 the CPU reads $FF from VRAM and its writes are lost; during
;;;; modes 2 and 3, OAM's (mem.lisp). With the LCD off (LCDC bit 7) LY is 0, the
;;;; mode 0, and the screen shows white; turned on, the PPU starts line 0 at dot 0.
;;;; An OAM DMA in progress hides every object from the scan (dma.lisp).
;;;;
;;;; On the Color (+GB-COLOR+ 1, src/sys/gbc) the screen holds RGB555: in its own
;;;; mode the map's attributes in VRAM bank 1 (palette, tile bank, flips, over
;;;; objects), the objects' palettes and tile bank, OPRI's order, and LCDC bit 0
;;;; clear putting objects over everything; in the Game Boy's mode its shades
;;;; through the compatibility palettes.

(in-package :sys.gb)


(declaim (type u8 *lcdc* *stat* *scy* *scx* *ly* *lyc* *bgp* *obp0* *obp1* *wy* *wx* *ppu-mode* *stat-line*
               *win-line* *win-y-hit* *nobj* *line-done* *vbk* *m2-at-144*)
         (type u16 *ppu-dot* *mode3-len*)
         (type (simple-array u8 (10)) *objs*))
(defparameter *lcdc* 0)
(defparameter *stat* 0)                 ; the selects, bits 3 to 6
(defparameter *scy* 0)
(defparameter *scx* 0)
(defparameter *ly* 0)                   ; the line the PPU is on (0 to 153)
(defparameter *lyc* 0)
(defparameter *bgp* 0)
(defparameter *obp0* 0)
(defparameter *obp1* 0)
(defparameter *wy* 0)
(defparameter *wx* 0)
(defparameter *ppu-mode* 0)
(defparameter *ppu-dot* 0)              ; the dot in the line, 0 to 455
(defparameter *mode3-len* 172)
(defparameter *stat-line* 0)            ; the STAT interrupt line's level
(defparameter *m2-at-144* 0)            ; 1 in line 144's first M-cycle: the mode 2 select counts
(defparameter *win-line* 0)             ; the window's own line counter
(defparameter *win-y-hit* 0)            ; 1 once WY = LY this frame
(defparameter *objs* (make-array 10 :element-type 'u8 :initial-element 0))   ; the scan's objects (OAM index)
(defparameter *nobj* 0)
(defparameter *line-done* 0)            ; 1: this line's pixels are made
(defparameter *vbk* 0)                  ; the Color's VRAM bank (src/sys/gbc); 0 here

(defun lcd-on-p () (logbitp 7 *lcdc*))

(defun ly-read ()
  "LY as the CPU reads it: 0 from four dots into line 153"
  (if (and (= *ly* 153) (>= *ppu-dot* 4)) 0 *ly*))

(defun stat-read ()
  (if (lcd-on-p)
      (logior #x80 (logand *stat* #x78) (if (= (ly-read) *lyc*) 4 0) *ppu-mode*)
      (logior #x80 (logand *stat* #x78))))

(defun stat-level (sel)
  "the STAT interrupt line with the selects SEL"
  (declare (type u8 sel))
  (if (and (lcd-on-p)
           (or (and (logbitp 6 sel) (= (ly-read) *lyc*))
               (and (logbitp 3 sel) (= *ppu-mode* 0))
               (and (logbitp 4 sel) (= *ppu-mode* 1))
               (and (logbitp 5 sel) (or (= *ppu-mode* 2) (= *m2-at-144* 1)))))
      1 0))

(defun stat-update ()
  "the STAT line again: its rising edge requests the interrupt"
  (let ((l (stat-level *stat*)))
    (declare (type u8 l))
    (when (and (= l 1) (= *stat-line* 0)) (irq-request +irq-stat+))
    (setq *stat-line* l))
  nil)

(defun stat-write (v)
  "a write to STAT: its selects. On the monochrome consoles it acts as $FF for one M-cycle first, which may
   request the interrupt [PANDOCS \"LCD Status Registers\", spurious STAT interrupts]"
  (declare (type u8 v))
  (when (= *cgb* 0)
    (let ((l (stat-level #x78)))
      (when (and (= l 1) (= *stat-line* 0)) (irq-request +irq-stat+))
      (setq *stat-line* l)))
  (setq *stat* (logand v #x78))
  (stat-update))

(defun lyc-write (v)
  (declare (type u8 v))
  (setq *lyc* v)
  (stat-update))

(defun lcdc-write (v)
  "a write to LCDC: the LCD turned off stops the PPU at line 0, mode 0; turned on, it starts there"
  (declare (type u8 v))
  (let ((was (lcd-on-p)))
    (setq *lcdc* v)
    (cond ((and was (not (lcd-on-p)))
           (setq *ly* 0 *ppu-dot* 0 *ppu-mode* 0 *stat-line* 0 *win-line* 0 *win-y-hit* 0 *m2-at-144* 0)
           (dotimes (i (* 160 144)) (mem-write 16 (+ +screen+ (* 2 i)) (if (= +gb-color+ 1) #x7FFF 0) :le)))
          ((and (not was) (lcd-on-p))
           (setq *ly* 0 *ppu-dot* 0 *ppu-mode* 0 *line-done* 0 *win-line* 0 *win-y-hit* 0)
           (stat-update))))
  nil)

;;; ---- the OAM scan and the mode 3 length -------------------------------------------------------------

(defun obj-height () (if (logbitp 2 *lcdc*) 16 8))

(defun oam-scan ()
  "the first 10 objects in OAM order whose rows cover LY; none while an OAM DMA runs"
  (setq *nobj* 0)
  (unless (= *dma-active* 1)
    (dotimes (i 40)
      (when (< *nobj* 10)
        (let ((y (mem-read 8 (+ +oam+ (* 4 i)))))
          (when (and (<= y (+ *ly* 16)) (< (+ *ly* 16) (+ y (obj-height))))
            (setf (aref *objs* *nobj*) i)
            (setq *nobj* (+ *nobj* 1)))))))
  nil)

(defun window-on-line-p ()
  "the window shows on this line: enabled, WY reached this frame, WX within the screen"
  (and (logbitp 5 *lcdc*) (or (= *cgb* 1) (logbitp 0 *lcdc*)) (= *win-y-hit* 1) (<= *wx* 166)))

(defun mode3-length ()
  "172 dots, SCX mod 8, 6 for the window, and each object's penalty [PANDOCS \"Rendering overview\", the OBJ
   penalty algorithm: the tile under the object's leftmost pixel, counted once, gives its pixels to the right
   minus 2; 6 more for the object's fetch; an object at X 0, 11]"
  (let ((n (+ 172 (logand *scx* 7))) (win (window-on-line-p)) (seen 0))
    (declare (type u32 n) (type u64 seen))
    (when win (setq n (+ n 6)))
    (when (logbitp 1 *lcdc*)
      ;; the objects from left to right, ties by OAM order: a selection over the 10
      (let ((done 0))
        (declare (type u32 done))
        (dotimes (k *nobj*)
          (let ((best 255) (bx 255))
            (declare (type u32 best bx))
            (dotimes (j *nobj*)
              (unless (logbitp j done)
                (let ((x (mem-read 8 (+ +oam+ (* 4 (aref *objs* j)) 1))))
                  (when (< x bx) (setq bx x best j)))))
            (setq done (logior done (ash 1 best)))
            (when (< bx 168)
              (if (= bx 0)
                  (setq n (+ n 11))
                  (let* ((px (- bx 8))                                   ; the leftmost pixel on the screen's x
                         (in-win (and win (>= (+ px 7) *wx*)))
                         (col (if in-win (- (+ px 7) *wx*) (+ px *scx*)))  ; its x in the layer
                         (tile (logior (if in-win #x100 0) (logand (ash (wrap 8 col) -3) 31)))
                         (right (- 7 (logand col 7))))
                    (declare (type s32 px col right) (type u32 tile))
                    (unless (logbitp (logand tile 31) (if in-win (ash seen -32) seen))
                      (setq seen (logior seen (ash 1 (+ (logand tile 31) (if in-win 32 0)))))
                      (setq n (+ n (max 0 (- right 2)))))
                    (setq n (+ n 6)))))))))
    n))

;;; ---- a line's pixels ---------------------------------------------------------------------------------

(defun tile-row (tile row high)
  "the two bytes of TILE's ROW from the background's tile data (LCDC bit 4), in VRAM bank HIGH"
  (declare (type u8 tile row high))
  (let ((at (if (logbitp 4 *lcdc*)
                (+ (* tile 16) (* row 2))
                (+ #x1000 (* (if (>= tile 128) (- tile 256) tile) 16) (* row 2)))))
    (declare (type s32 at))
    (+ (mem-read 8 (+ +vram+ (* high #x2000) at)) (ash (mem-read 8 (+ +vram+ (* high #x2000) at 1)) 8))))

(defun row-colour (row x)
  "the colour 0-3 of pixel X (0 leftmost) of a tile row's two bytes ROW"
  (declare (type u16 row) (type u8 x))
  (logior (if (logbitp (- 7 x) row) 1 0) (if (logbitp (- 15 x) row) 2 0)))

(defun palette-shade (pal c)
  (declare (type u8 pal c))
  (logand (ash pal (- (* 2 c))) 3))

;; the Color's palettes (64 bytes each: eight palettes of four RGB555 colours, src/sys/gbc's registers) and its
;; object priority (OPRI: 0 by OAM order, 1 by X); the Game Boy uses neither
(declaim (type (simple-array u8 (64)) *bg-pal* *obj-pal*) (type u8 *opri*))
(defparameter *bg-pal* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *obj-pal* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *opri* 1)

(defun pal-colour (pals pal c)
  "palette PAL's colour C (RGB555) from the 64 bytes PALS"
  (declare (type (simple-array u8 (64)) pals) (type u8 pal c))
  (let ((i (+ (* pal 8) (* c 2))))
    (declare (type u8 i))
    (logior (aref pals i) (ash (logand (aref pals (+ i 1)) #x7F) 8))))

(defun ppu-line ()
  "this line's 160 pixels into the screen: the Game Boy's shades, or on the Color RGB555, in its own mode with the
   map's attributes and its palettes, in the Game Boy's mode through the compatibility palettes"
  (let ((y *ly*) (win (window-on-line-p)) (win-used 0) (bgon (logbitp 0 *lcdc*)) (cgb *cgb*))
    (declare (type u8 win-used cgb))
    (dotimes (x 160)
      (let ((bgc 0) (battr 0))
        (declare (type u8 bgc battr))
        (when (or bgon (= cgb 1))
          (let* ((inwin (and win (>= (+ x 7) *wx*)))
                 (wxp (if inwin (- (+ x 7) *wx*) 0))
                 (bx (logand (+ x *scx*) 255)) (by (logand (+ y *scy*) 255))
                 (map (if inwin
                          (+ (if (logbitp 6 *lcdc*) #x1C00 #x1800) (* 32 (ash *win-line* -3)) (ash wxp -3))
                          (+ (if (logbitp 3 *lcdc*) #x1C00 #x1800) (* 32 (ash by -3)) (ash bx -3))))
                 (col (if inwin (logand wxp 7) (logand bx 7)))
                 (row (if inwin (logand *win-line* 7) (logand by 7)))
                 (tile (mem-read 8 (+ +vram+ map))))
            (declare (type u32 wxp bx by map) (type u8 col row tile))
            (when inwin (setq win-used 1))
            (when (= cgb 1) (setq battr (mem-read 8 (+ +vram+ #x2000 map))))
            (let ((r (if (logbitp 6 battr) (- 7 row) row)) (cx (if (logbitp 5 battr) (- 7 col) col)))
              (declare (type u8 r cx))
              (setq bgc (row-colour (tile-row tile r (if (logbitp 3 battr) 1 0)) cx)))))
        ;; the object pixel: by OAM order (OPRI 0) or the smallest X, then OAM order
        (let ((oc 0) (oa 0) (best-x 256))
          (declare (type u8 oc oa) (type u32 best-x))
          (when (logbitp 1 *lcdc*)
            (dotimes (k *nobj*)
              (let* ((o (+ +oam+ (* 4 (aref *objs* k))))
                     (oy (mem-read 8 o)) (ox (mem-read 8 (+ o 1))) (ot (mem-read 8 (+ o 2))) (a (mem-read 8 (+ o 3)))
                     (cx (- (+ x 8) ox)))
                (declare (type s32 cx))
                (when (and (>= cx 0) (< cx 8) (if (and (= +gb-color+ 1) (= *opri* 0)) (= oc 0) (< ox best-x)))
                  (let* ((h (obj-height)) (r0 (- (+ y 16) oy)) (r (if (logbitp 6 a) (- h 1 r0) r0))
                         (tl (if (= h 16) (logior (logand ot #xFE) (ash r -3)) ot))
                         (at (+ (* tl 16) (* 2 (logand r 7)) (if (and (= cgb 1) (logbitp 3 a)) #x2000 0)))
                         (row (+ (mem-read 8 (+ +vram+ at)) (ash (mem-read 8 (+ +vram+ at 1)) 8)))
                         (c (row-colour row (if (logbitp 5 a) (- 7 cx) cx))))
                    (when (/= c 0) (setq oc c oa a best-x ox)))))))
          (let ((colour
                  (cond
                    ((= +gb-color+ 0)
                     ;; the monochrome's LCDC bit 0 clear: background and window white, whatever BGP says
                     (if (and (/= oc 0) (or (not (logbitp 7 oa)) (= bgc 0)))
                         (palette-shade (if (logbitp 4 oa) *obp1* *obp0*) oc)
                         (if bgon (palette-shade *bgp* bgc) 0)))
                    ((= cgb 1)
                      ;; LCDC bit 0 clear: objects over everything; else BG colour 1-3 wins over an object when
                      ;; its own bit 7 or the object's is set
                      (if (and (/= oc 0) (or (not bgon) (= bgc 0) (not (or (logbitp 7 battr) (logbitp 7 oa)))))
                          (pal-colour *obj-pal* (logand oa 7) oc)
                          (pal-colour *bg-pal* (logand battr 7) bgc)))
                    (t
                      (let ((shade (if bgon (palette-shade *bgp* bgc) 0)))
                        (declare (type u8 shade))
                        (if (and (/= oc 0) (or (not (logbitp 7 oa)) (= bgc 0)))
                            (pal-colour *obj-pal* (if (logbitp 4 oa) 1 0)
                                        (palette-shade (if (logbitp 4 oa) *obp1* *obp0*) oc))
                            (pal-colour *bg-pal* 0 shade)))))))
            (declare (type u16 colour))
            (mem-write 16 (+ +screen+ (* 2 (+ (* y 160) x))) colour :le)))))
    (when (= win-used 1) (setq *win-line* (+ *win-line* 1))))
  nil)

;;; ---- the dots -------------------------------------------------------------------------------------------

(defun ppu-dot ()
  "one dot of the line: the mode changes at the dots they fall on, the line's end"
  (let ((d *ppu-dot*))
    (cond ((>= *ly* 144) nil)
          ((= d 0) (setq *ppu-mode* 2 *line-done* 0)
           (when (= *wy* *ly*) (setq *win-y-hit* 1))
           (oam-scan) (stat-update))
          ((= d 80) (setq *ppu-mode* 3 *mode3-len* (mode3-length)) (ppu-line) (stat-update))
          ((= d (+ 80 *mode3-len*)) (setq *ppu-mode* 0) (stat-update) (ppu-hblank)))
    (when (and (= *ly* 153) (= d 4)) (stat-update))
    (when (and (= *ly* 144) (= d 4) (= *m2-at-144* 1)) (setq *m2-at-144* 0) (stat-update))
    (setq d (+ d 1))
    (when (= d 456)
      (setq d 0 *ly* (+ *ly* 1))
      (cond ((= *ly* 144) (setq *ppu-mode* 1 *m2-at-144* (if (= *cgb* 1) 0 1)) (irq-request +irq-vblank+) (frame-end))
            ((= *ly* 154) (setq *ly* 0 *win-line* 0 *win-y-hit* 0)))
      (setq *ppu-dot* d)
      (stat-update))
    (setq *ppu-dot* d))
  nil)

;; the Color's HBlank DMA steps here (src/sys/gbc); nothing on the Game Boy
(declaim (notinline ppu-hblank))
(defun ppu-hblank () nil)

(defun ppu-tick (dots)
  "DOTS dots of the PPU (4 an M-cycle, 2 in double speed); with the LCD off, a frame every 70224 dots"
  (declare (type u8 dots))
  (if (lcd-on-p)
      (dotimes (i dots) (ppu-dot))
      (progn
        (setq *off-dots* (+ *off-dots* dots))
        (when (>= *off-dots* +frame-dots+) (frame-end))))
  nil)

(defun vram-blocked-p () (and (lcd-on-p) (= *ppu-mode* 3)))
(defun oam-blocked-p () (and (lcd-on-p) (or (= *ppu-mode* 2) (= *ppu-mode* 3))))
