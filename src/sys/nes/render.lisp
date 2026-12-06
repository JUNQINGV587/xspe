;;;; render.lisp - the 2C02's picture, dot by dot: the background's fetches and shifters, sprite evaluation, the
;;;; sprites' fetches and units, the pixel, sprite 0 hit, the scroll's increments.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "PPU rendering", "PPU sprite evaluation", "PPU scrolling", "PPU
;;;; OAM", "PPU sprite priority". On the visible lines (0-239) and the pre-render
;;;; line (*PRE-LINE*), with the background or the sprites shown:
;;;;
;;;; - Background: the tile fetches, two dots each (the nametable byte at dot
;;;;   1 of each 8, the attribute byte at 3, the pattern's low plane at 5, its
;;;;   high one at 7), over dots 1-256 and 321-336, coarse X on at each 8th dot,
;;;;   fine Y and coarse Y on at dot 256, the horizontal bits from t at 257 and,
;;;;   on the pre-render line, the vertical ones at 280-304. The 16-bit shifters
;;;;   shift at dots 2-257 and 322-337 (bit 0 takes 0 in the low plane, 1 in the
;;;;   high one, the attribute latch's bit in the attribute's) and take the next
;;;;   tile in their low byte at dots 9, 17, ..., 257, 329 and 337.
;;;; - Sprites: secondary OAM filled with $FF over dots 1-64 (a write each even
;;;;   dot); evaluation over 65-256, a read on odd dots and a write on even
;;;;   ones, from OAMADDR on: a sprite in range is copied whole, the ninth sets
;;;;   the overflow flag, and while looking for it the hardware's bug moves the
;;;;   byte index with the sprite index; the eight slots' fetches over 257-320
;;;;   (OAMADDR held at 0), each a unit with its X counter, attribute and two
;;;;   pattern shifters (flipped at the fetch). After each pixel a unit whose
;;;;   counter reached 0 shifts; else its counter counts down (NESdev's dots
;;;;   2-257, the pixel being dot - 2 there, dot - 1 here).
;;;; - The pixel, dots 1-256 of a visible line, x = dot - 1: the background's
;;;;   bit (15 - fine X) of its shifters and its attribute's, the first opaque
;;;;   unit's, each 0 in the left 8 pixels where PPUMASK clips it; the sprite
;;;;   in front unless its priority bit is set and the background is opaque;
;;;;   sprite 0 hit when slot 0 holds sprite 0, both are opaque and x is not
;;;;   255. With both hidden, the backdrop (or the palette entry v points at,
;;;;   when v is in the palette). The screen keeps the entry with PPUMASK's
;;;;   greyscale (AND $30) and its emphasis bits above it.
;;;;
;;;; $2004 reads during rendering give the OAM buffer the evaluation uses:
;;;; $FF over dots 1-64, the byte last read from OAM over 65-256, secondary
;;;; OAM's over 257-320 ("PPU OAM", "OAM buffer").

(in-package :sys.nes)

(declaim (type u8 *nt-byte* *at-byte* *pt-lo* *pt-hi* *at-latch* *oam-buf* *oam2-addr* *oam2-full* *eval-m*
              *spr-y* *spr-tile* *spr-attr* *spr-x* *spr-lo* *spr-hi*
              *eval-found* *eval-state* *eval-sprite0* *line-sprite0* *nunits*)
         (type u16 *bg-lo* *bg-hi* *at-lo* *at-hi*)
         (type (simple-array u8 (8)) *unit-lo* *unit-hi* *unit-attr* *unit-x* *unit-on*))
(defparameter *nt-byte* 0)
(defparameter *at-byte* 0)              ; the tile's 2-bit palette, from the attribute byte
(defparameter *pt-lo* 0)
(defparameter *pt-hi* 0)
(defparameter *at-latch* 0)
(defparameter *bg-lo* 0)
(defparameter *bg-hi* 0)
(defparameter *at-lo* 0)                ; the attribute shifters, 8 bits used each, as wide as the pattern's
(defparameter *at-hi* 0)
(defparameter *oam-buf* #xFF)           ; the value the evaluation moves; $2004 reads it during rendering
(defparameter *oam2-addr* 0)             ; secondary OAM's address: 0 at dots 65 and 257, then on (OAM2-STEP)
(defparameter *oam2-full* 0)             ; 1: it wrapped: it moves no more until dot 63, 255 or 339 clears it
(defparameter *spr-y* 0)                 ; the slot being fetched: its bytes as read from secondary OAM
(defparameter *spr-tile* 0)
(defparameter *spr-attr* 0)
(defparameter *spr-x* 0)
(defparameter *spr-lo* 0)                ; its pattern's planes
(defparameter *spr-hi* 0)
(defparameter *eval-m* 0)               ; the byte of the sprite being copied
(defparameter *eval-found* 0)           ; sprites copied this line
(defparameter *eval-state* 0)           ; 0 Y, 1 copying the rest, 2 overflow search, 3 done (reads, no writes)
(defparameter *eval-sprite0* 0)         ; 1: sprite 0 went into slot 0 this line
(defparameter *line-sprite0* 0)         ; the same, for the line the units draw
(defparameter *nunits* 0)
(defparameter *unit-lo* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *unit-hi* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *unit-attr* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *unit-x* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *unit-on* (make-array 8 :element-type 'u8 :initial-element 0))   ; 1: drawing (its counter halted)

(defun sprite-height () (if (logbitp 5 *ppu-ctrl*) 16 8))

;;; ---- the scroll's increments ("PPU scrolling") --------------------------------------------------------

(defun inc-coarse-x ()
  (if (= (logand *v* #x1F) 31)
      (setq *v* (logxor (logand *v* #x7FE0) #x0400))
      (setq *v* (+ *v* 1)))
  nil)

(defun inc-y ()
  (if (/= (logand *v* #x7000) #x7000)
      (setq *v* (+ *v* #x1000))
      (let ((y (logand (ash *v* -5) 31)))
        (declare (type u16 y))
        (setq *v* (logand *v* #x0FFF))
        (cond ((= y 29) (setq *v* (logxor (logand *v* #x7C1F) #x0800)))
              ((= y 31) (setq *v* (logand *v* #x7C1F)))
              (t (setq *v* (logior (logand *v* #x7C1F) (ash (+ y 1) 5)))))))
  nil)

;;; ---- the background -------------------------------------------------------------------------------------

(defun bg-reload ()
  (setq *bg-lo* (logior (logand *bg-lo* #xFF00) *pt-lo*)
        *bg-hi* (logior (logand *bg-hi* #xFF00) *pt-hi*)
        *at-lo* (logior (logand *at-lo* #xFF00) (if (logbitp 0 *at-byte*) #xFF 0))
        *at-hi* (logior (logand *at-hi* #xFF00) (if (logbitp 1 *at-byte*) #xFF 0))
        *at-latch* (logand *at-byte* 3))
  nil)

(defun bg-shift ()
  "the shifters' serial inputs: 0 into the low plane, 1 into the high one, the attribute latch's bits into the
   attribute's [ACCURACYCOIN \"BG Serial In\"]"
  (setq *bg-lo* (logand (ash *bg-lo* 1) #xFFFF) *bg-hi* (logand (logior (ash *bg-hi* 1) 1) #xFFFF)
        *at-lo* (logand (logior (ash *at-lo* 1) (logand *at-latch* 1)) #xFFFF)
        *at-hi* (logand (logior (ash *at-hi* 1) (ash *at-latch* -1)) #xFFFF))
  nil)

(defun bg-fetch (phase)
  "the tile fetch's step PHASE (dot mod 8)"
  (declare (type u8 phase))
  (case phase
    (1 (setq *nt-byte* (ppu-mem-read (logior #x2000 (logand *v* #x0FFF)))))
    (3 (let ((a (ppu-mem-read (logior #x23C0 (logand *v* #x0C00) (logand (ash *v* -4) #x38)
                                       (logand (ash *v* -2) #x07)))))
         (declare (type u8 a))
         (setq *at-byte* (logand (ash a (- (logior (if (logbitp 6 *v*) 4 0) (if (logbitp 1 *v*) 2 0)))) 3))))
    (5 (setq *pt-lo* (ppu-mem-read (+ (if (logbitp 4 *ppu-ctrl*) #x1000 0) (* *nt-byte* 16) (ash *v* -12)))))
    (7 (setq *pt-hi* (ppu-mem-read (+ (if (logbitp 4 *ppu-ctrl*) #x1000 0) (* *nt-byte* 16) (ash *v* -12) 8))))
    (0 (inc-coarse-x))
    (t nil))
  nil)

;;; ---- sprite evaluation -------------------------------------------------------------------------------

(defun oam2 (i) (declare (type u8 i)) (mem-read 8 (+ +oam2+ (logand i 31))))

(defun oam2-step ()
  "secondary OAM's address on by one; its wrap past 31 raises the flag that stops it [ACCURACYCOIN \"Frozen OAM2
   Increment\", \"Misaligned OAM2 Address\"]"
  (when (= *oam2-full* 0)
    (setq *oam2-addr* (logand (+ *oam2-addr* 1) 31))
    (when (= *oam2-addr* 0) (setq *oam2-full* 1)))
  nil)
(defun oam2-write (i v) (declare (type u8 i v)) (mem-write 8 (+ +oam2+ (logand i 31)) v) nil)

(defun oam2-clear-step ()
  "the clearing's step (dots 2-64): the address on by one, its wrap at dot 64 the flag dot 63 cleared before"
  (setq *oam2-addr* (logand (+ *oam2-addr* 1) 31))
  nil)

(defun in-range-p (y line)
  "sprite Y's rows hold LINE (the line it is evaluated on)"
  (declare (type u8 y) (type u16 line))
  (and (>= line y) (< (- line y) (sprite-height))))

(defun eval-dot (line dot)
  "a dot of 65-256 on OAMADDR itself: an odd dot reads OAM there into the buffer, an even one acts on it"
  (declare (type u16 line dot))
  (when (= dot 65)
    (setq *eval-found* 0 *eval-state* 0 *oam2-addr* 0 *eval-sprite0* 0 *eval-m* 0))
  (if (= (logand dot 1) 1)
      (setq *oam-buf* (mem-read 8 (+ +oam+ *oam-addr*)))
      (case *eval-state*
        (0 (oam2-write *oam2-addr* *oam-buf*)
           (if (in-range-p *oam-buf* line)
               (progn
                 ;; the first sprite evaluated is the line's sprite 0, wherever OAMADDR started
                 (when (= dot 66) (setq *eval-sprite0* 1))
                 (oam2-step)
                 (setq *eval-m* 1 *eval-state* 1)
                 (eval-on 1))
               (eval-on 4)))
        (1 (oam2-write *oam2-addr* *oam-buf*)
           (oam2-step)
           (setq *eval-m* (+ *eval-m* 1))
           (eval-on 1)
           ;; the X byte gets Y's range check too: out of range, OAMADDR goes back to a multiple of 4, so a misaligned
           ;; OAMADDR realigns [ACCURACYCOIN "Misaligned OAM behavior" 4]
           (when (and (= *eval-m* 4) (not (in-range-p *oam-buf* line)))
             (setq *oam-addr* (logand *oam-addr* #xFC)))
           (when (= *eval-m* 4)
             (setq *eval-found* (+ *eval-found* 1) *eval-m* 0)
             (when (and (< *eval-state* 3) (>= *eval-found* 8)) (setq *eval-state* 2))
             (when (= *eval-state* 1) (setq *eval-state* 0))))
        (2 (if (in-range-p *oam-buf* line)
               (setq *flags-next* (logior *flags-next* #x20) *eval-state* 3)
               ;; the bug: the byte index moves with the sprite index, its carry lost
               (eval-on (+ 4 (- (logand (+ *oam-addr* 1) 3) (logand *oam-addr* 3)))))
           (eval-read-oam2))
        (t (eval-on 4) (eval-read-oam2))))
  nil)

(defun eval-read-oam2 ()
  "an even dot whose write is off (secondary OAM full, or OAM read through): it reads secondary OAM at its address
   into the buffer instead [ACCURACYCOIN \"$2004 Stress Test\": OAM and OAM2[OAM2Address] by turns]"
  (setq *oam-buf* (oam2 *oam2-addr*))
  nil)

(defun eval-on (n)
  "OAMADDR on by N; past the 64th sprite the evaluation only reads (its state 3)"
  (declare (type s32 n))
  (let ((a (+ *oam-addr* n)))
    (declare (type s32 a))
    (when (>= a 256) (setq *eval-state* 3))
    (setq *oam-addr* (logand a #xFF)))
  nil)

;;; ---- the sprites' fetches and units ------------------------------------------------------------------

(defun sprite-pattern-addr (line)
  "the pattern address of the slot being fetched, its row for LINE + 1 (8x16: the tile's bit 0 the table)"
  (declare (type u16 line))
  (let* ((top (- (sprite-height) 1)) (row (logand (- (+ line 256) *spr-y*) top))
         (row (if (logbitp 7 *spr-attr*) (- top row) row)) (tile *spr-tile*))
    (declare (type u8 top row tile))
    (if (= (sprite-height) 16)
        (+ (if (logbitp 0 tile) #x1000 0) (* (logand tile #xFE) 16) (if (>= row 8) 16 0) (logand row 7))
        (+ (if (logbitp 3 *ppu-ctrl*) #x1000 0) (* tile 16) (logand row 7)))))

(defun sprite-fetch-lo (line)
  "the slot's pattern's low plane (dot 4 of its 8)"
  (declare (type u16 line))
  (setq *spr-lo* (ppu-mem-read (sprite-pattern-addr line)))
  nil)

(defun sprite-fetch-hi (line)
  "the slot's pattern's high plane (dot 6 of its 8)"
  (declare (type u16 line))
  (setq *spr-hi* (ppu-mem-read (+ (sprite-pattern-addr line) 8)))
  nil)

(defun sprite-load (slot line)
  "the slot's unit loaded (dot 7 of its 8) from the bytes read from secondary OAM and the pattern; an empty slot
   fetches tile $FF and loads transparent, and so does a sprite out of range of LINE's low 8 bits: the pre-render
   line is line 5 here, so what secondary OAM still holds can be drawn on line 0 [ACCURACYCOIN \"Sprites On
   Scanline 0\"]"
  (declare (type u8 slot) (type u16 line))
  (let ((lo *spr-lo*) (hi *spr-hi*) (top (- (sprite-height) 1)))
    (declare (type u8 lo hi top))
    (when (or (>= slot *nunits*) (> (logand (- (logand line 255) *spr-y*) 255) top)) (setq lo 0 hi 0))
    (when (logbitp 6 *spr-attr*) (setq lo (bit-reverse8 lo) hi (bit-reverse8 hi)))
    (setf (aref *unit-lo* slot) lo (aref *unit-hi* slot) hi (aref *unit-attr* slot) *spr-attr*
          (aref *unit-x* slot) *spr-x*))
  nil)

(defun bit-reverse8 (b)
  (declare (type u8 b))
  (let ((r 0))
    (declare (type u8 r))
    (dotimes (i 8) (when (logbitp i b) (setq r (logior r (ash 1 (- 7 i))))))
    r))

;;; ---- the pixel ---------------------------------------------------------------------------------------

(defun put-pixel (line x)
  "the pixel at X of LINE from the background's shifters and the units"
  (declare (type u16 line x))
  (let* ((fx (- 15 *fine-x*))
         (bg (if (and (logbitp 3 *ppu-mask*) (or (>= x 8) (logbitp 1 *ppu-mask*)))
                 (logior (if (logbitp fx *bg-lo*) 1 0) (if (logbitp fx *bg-hi*) 2 0))
                 0))
         (bgpal (logior (if (logbitp fx *at-lo*) 1 0) (if (logbitp fx *at-hi*) 2 0)))
         (sp 0) (sppal 0) (front 0) (s0 0))
    (declare (type u8 fx bg bgpal sp sppal front s0))
    (when (and (logbitp 4 *ppu-mask*) (or (>= x 8) (logbitp 2 *ppu-mask*)))
      (dotimes (i 8)
        (when (and (= sp 0) (or (= (aref *unit-on* i) 1) (= (aref *unit-x* i) 0)))
          (let ((p (logior (if (logbitp 7 (aref *unit-lo* i)) 1 0) (if (logbitp 7 (aref *unit-hi* i)) 2 0))))
            (declare (type u8 p))
            (when (/= p 0)
              (setq sp p sppal (logand (aref *unit-attr* i) 3) front (if (logbitp 5 (aref *unit-attr* i)) 0 1))
              (when (and (= i 0) (= *line-sprite0* 1)) (setq s0 1)))))))
    (when (and (= s0 1) (/= bg 0) (/= x 255)) (setq *flags-next* (logior *flags-next* #x40)))
    (let* ((entry (cond ((and (/= sp 0) (or (= bg 0) (= front 1))) (+ #x10 (* sppal 4) sp))
                        ((/= bg 0) (+ (* bgpal 4) bg))
                        (t 0)))
           (c (logand (mem-read 8 (+ +pal-ram+ (palette-index entry))) (if (logbitp 0 *ppu-mask*) #x30 #x3F))))
      (declare (type u8 entry c))
      (mem-write 16 (+ +screen+ (* 2 (+ x (* 256 line)))) (logior c (ash (emphasis) 6)) :le)))
  nil)

(defun units-step (shift)
  "the units' dot (1-256 of a visible line): a counting unit counts down, rendering or not, and at 0 halts its
   counter and draws; a drawing unit shifts when SHIFT is 1 (rendering on), and stays as it is in forced blanking.
   Dot 339 with rendering on sets every unit counting again (PPU-RENDER-DOT), so with rendering off there a unit
   left drawing draws again from the next line's first pixel [ACCURACYCOIN \"Stale Sprite Shift Regs\", \"Stale BG
   Shift Registers\" 4]"
  (declare (type u8 shift))
  (dotimes (i 8)
    (if (or (= (aref *unit-on* i) 1) (= (aref *unit-x* i) 0))
        (progn
          (setf (aref *unit-on* i) 1)
          (when (= shift 1)
            (setf (aref *unit-lo* i) (logand (ash (aref *unit-lo* i) 1) #xFF)
                  (aref *unit-hi* i) (logand (ash (aref *unit-hi* i) 1) #xFF))))
        (setf (aref *unit-x* i) (- (aref *unit-x* i) 1))))
  nil)

(defun backdrop-pixel (line x)
  "the pixel with the picture hidden: the backdrop, or the palette entry v points at"
  (declare (type u16 line x))
  (let* ((a (logand *v* #x3FFF)) (entry (if (>= a #x3F00) (logand a #x1F) 0))
         (c (logand (mem-read 8 (+ +pal-ram+ (palette-index entry))) (if (logbitp 0 *ppu-mask*) #x30 #x3F))))
    (declare (type u16 a) (type u8 entry c))
    (mem-write 16 (+ +screen+ (* 2 (+ x (* 256 line)))) (logior c (ash (emphasis) 6)) :le))
  nil)

;;; ---- a dot ---------------------------------------------------------------------------------------------

(defun ppu-render-dot (line dot)
  "the picture's work at LINE's DOT (a visible line or the pre-render one)"
  (declare (type u16 line dot))
  (let ((visible (< line 240)))
    (if (not (rendering-p))
        (when (and visible (>= dot 1) (<= dot 256))
          (backdrop-pixel line (- dot 1))
          (units-step 0))
        (progn
          ;; dot 0 of a visible line holds the next tile's pattern address on the bus, from the nametable byte
          ;; the line before read at 339 ("PPU rendering": so an MMC3 sees A12 high there when the background is at
          ;; $1000); the pre-render line follows idle ones and has none
          (when (and (= dot 0) visible)
            (ppu-bus (+ (if (logbitp 4 *ppu-ctrl*) #x1000 0) (* *nt-byte* 16) (ash *v* -12))))
          ;; the background's shifters and fetches
          (when (or (and (>= dot 2) (<= dot 257)) (and (>= dot 322) (<= dot 337))) (bg-shift))
          (when (and (= (logand dot 7) 1) (or (and (>= dot 9) (<= dot 257)) (= dot 329) (= dot 337))) (bg-reload))
          (when (or (and (>= dot 1) (<= dot 256)) (and (>= dot 321) (<= dot 336))) (bg-fetch (logand dot 7)))
          (when (= dot 256) (inc-y))
          (when (= dot 257) (setq *v* (logior (logand *v* #x7BE0) (logand *t* #x041F))))
          (when (and (= line *pre-line*) (>= dot 280) (<= dot 304))
            (setq *v* (logior (logand *v* #x041F) (logand *t* #x7BE0))))
          (when (or (= dot 337) (= dot 339)) (setq *nt-byte* (ppu-mem-read (logior #x2000 (logand *v* #x0FFF)))))
          ;; the pixel, then the units' dot
          (when (and visible (>= dot 1) (<= dot 256))
            (put-pixel line (- dot 1)))
          (when (and visible (>= dot 1) (<= dot 256)) (units-step 1))
          (when (= dot 339) (dotimes (i 8) (setf (aref *unit-on* i) 0)))
          ;; sprite evaluation (the visible lines), the fetches (also the pre-render line's)
          ;; secondary OAM's address stops when it wraps until these dots clear the flag
          (when (or (= dot 63) (= dot 255) (= dot 339)) (setq *oam2-full* 0))
          (cond ((and visible (>= dot 1) (<= dot 64))
                 (setq *oam-buf* #xFF)
                 (when (= (logand dot 1) 0) (oam2-write *oam2-addr* #xFF) (oam2-clear-step)))
                ((and visible (>= dot 65) (<= dot 256)) (eval-dot line dot))
                ((and (>= dot 257) (<= dot 320))
                 (setq *oam-addr* 0)
                 ;; the pre-render line fetches what secondary OAM still holds from line 239, or from the last line
                 ;; evaluated before rendering went off, with that evaluation's sprite 0 flag
                 (when (= dot 257) (setq *nunits* *eval-found* *line-sprite0* *eval-sprite0* *oam2-addr* 0))
                 ;; each slot's 8 dots read Y, the tile, the attributes and X four times, the address moving on after
                 ;; the first three and the last
                 (let ((d (logand (- dot 257) 7)))
                   (declare (type u16 d))
                   (setq *oam-buf* (oam2 *oam2-addr*))
                   (case d
                     (0 (setq *spr-y* *oam-buf*))
                     (1 (setq *spr-tile* *oam-buf*))
                     (2 (setq *spr-attr* *oam-buf*))
                     (t (setq *spr-x* *oam-buf*)))
                   (when (or (< d 3) (= d 7)) (oam2-step))
                   ;; the PPU's reads: two nametable bytes it does not use, then the pattern's planes
                   (case d
                     ((0 2) (ppu-mem-read (logior #x2000 (logand *v* #x0FFF))))
                     (4 (sprite-fetch-lo line))
                     (6 (sprite-fetch-hi line))
                     (7 (sprite-load (ash (- dot 257) -3) line))
                     (t nil))))
                ;; then secondary OAM's byte at the address, index 0 when the fetches wrapped it
                ((and (>= dot 321) (<= dot 340)) (setq *oam-buf* (oam2 *oam2-addr*)))
                (t nil)))))
  nil)
