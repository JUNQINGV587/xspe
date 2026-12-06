;;;; calls.lisp - the BIOS's calls that end at once: arithmetic, copies, the affine sets, unpacking and decompression, resets.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each call works on the CPU's registers and reads and writes memory
;;;; through the CPU's bus (CPU-READ, CPU-WRITE, bus.lisp), as the BIOS's code
;;;; does. The numbers and arguments are GBATEK's "GBA BIOS Functions"
;;;; *(unverified)*; the behaviours where a game can tell are those the
;;;; console shows in mGBA's test suite, as [SCARLETNX-AGB] bios/bios.c gives
;;;; them (read for facts: that file is MPL-2.0):
;;;;
;;;; - Div (06h) and DivArm (07h, its operands swapped): R0 the quotient, R1
;;;;   the remainder, R3 the quotient's magnitude; a zero denominator gives R0
;;;;   1 (-1 for a negative numerator), R1 the numerator, R3 1 (the BIOS would
;;;;   loop for ever); 80000000h by -1 gives 80000000h, 0, 80000000h.
;;;; - Sqrt (08h): the integer square root of R0, rounded down.
;;;; - ArcTan (09h): of R0, a tangent in 1.14, the BIOS's polynomial in
;;;;   a = -(t * t >> 14): b = (A9h * a >> 14) + 390h, then b = (b * a >> 14) +
;;;;   each of 91Ch, FB6h, 16AAh, 2081h, 3651h, A2F9h; R0 the angle t * b >> 16
;;;;   as a signed halfword, R1 a, R3 b (32-bit products, arithmetic shifts).
;;;; - ArcTan2 (0Ah): the angle of (R0, R1) as a 16-bit turn: on an axis 0,
;;;;   4000h, 8000h or C000h; else ArcTan of the smaller over the larger, moved
;;;;   to its octant; R1 that ArcTan's a, R3 170h.
;;;; - CpuSet (0Bh): R2's count (bits 0-20), fill (24), words (26); halfwords
;;;;   from an odd address take the high byte alone (the BIOS's LDRH rotates).
;;;;   CpuFastSet (0Ch): words, the count rounded up to 8. Both, and
;;;;   BitUnPack, do nothing from below EWRAM; a decompression does nothing
;;;;   from an address with none of bits 25-27.
;;;; - GetBiosChecksum (0Dh): BAAE187Fh, the GBA's BIOS's.
;;;; - BgAffineSet (0Eh), ObjAffineSet (0Fh): the angle's high byte one of 256
;;;;   steps, its sine and cosine in 1.14 cut toward zero; pa = sx cos >> 14,
;;;;   pb = -(sx sin >> 14), pc = sy sin >> 14, pd = sy cos >> 14; BgAffineSet's
;;;;   start the origin less the matrix times the screen point.
;;;; - BitUnPack (10h): input widths 1, 2, 4, 8; output 1-32 no narrower; the
;;;;   offset added to units not zero (to all with its bit 31); a last
;;;;   partial word written as a byte, halfword or word.
;;;; - LZ77UnComp (11h, 12h), HuffUnComp (13h), RLUnComp (14h, 15h), the
;;;;   difference unfilters (16h-18h): their streams; the "Vram" calls write
;;;;   halfwords (a byte not paired yet is not in memory, so a back reference
;;;;   to it reads what memory holds, as on the console); LZ77's header read
;;;;   as an LDR rotates it for an unaligned source; Huffman's width 0 is 8,
;;;;   one that does not divide 32 (or 1) decodes nothing.
;;;; - RegisterRamReset (01h), SoftReset (00h), MidiKey2Freq (1Fh), MultiBoot
;;;;   (25h: no cable, R0 1), SoundBias (19h: the level at once, 0 or 200h),
;;;;   SoundDriverGetJumpList (2Ah: 36 pointers to a call that returns).
;;;; - The BIOS's sound driver (1Ah-1Eh, 20h-24h, 28h, 29h, 2Fh) is not
;;;;   described: each returns at once, said once (the games' own players run
;;;;   without it).

(in-package :sys.gba)

(defmacro cr8 (a) `(cpu-read 8 ,a))
(defmacro cr16 (a) `(cpu-read 16 ,a))
(defmacro cr32 (a) `(cpu-read 32 ,a))
(defmacro cw8 (a v) `(cpu-write 8 ,a ,v))
(defmacro cw16 (a v) `(cpu-write 16 ,a ,v))
(defmacro cw32 (a v) `(cpu-write 32 ,a ,v))
(defmacro s32 (v) "V's 32 bits as a signed integer" `(sext 32 (wrap 32 ,v)))
(defmacro mul32 (a b) "the signed 32-bit product of A and B, as the ARM7TDMI's MUL gives it" `(s32 (* ,a ,b)))

(defconstant +bios-nop+ #x3FF0)          ; a call in the BIOS that returns at once (SoundDriverGetJumpList's)

;;; ---- arithmetic ------------------------------------------------------------------------------------------

(defun bios-div (n d)
  (declare (type s64 n d))
  (cond ((= d 0) (setf (gr 0) (if (< n 0) #xFFFFFFFF 1) (gr 1) (wrap 32 n) (gr 3) 1))
        ((and (= n -2147483648) (= d -1)) (setf (gr 0) #x80000000 (gr 1) 0 (gr 3) #x80000000))
        (t (let ((q (truncate n d)))
             (declare (type s64 q))
             (setf (gr 0) (wrap 32 q) (gr 1) (wrap 32 (rem n d)) (gr 3) (wrap 32 (abs q))))))
  nil)

(defun bios-sqrt (v)
  "the integer square root of V, rounded down"
  (declare (type u32 v))
  (let ((value v) (root 0) (bit (ash 1 30)))
    (declare (type u32 value root bit))
    (loop while (> bit value) do (setq bit (ash bit -2)))
    (loop while (/= bit 0)
          do (if (>= value (+ root bit))
                 (setq value (- value (+ root bit)) root (+ (ash root -1) bit))
                 (setq root (ash root -1)))
             (setq bit (ash bit -2)))
    root))

(declaim (type s64 *atan-a* *atan-b*))
(defparameter *atan-a* 0)
(defparameter *atan-b* 0)

(defun bios-arctan (tangent)
  "the angle of TANGENT (1.14) as a signed halfword; its a and b in *ATAN-A*, *ATAN-B*"
  (declare (type s64 tangent))
  (let* ((a (s32 (- 0 (ash (mul32 tangent tangent) -14)))) (b (+ (ash (mul32 #xA9 a) -14) #x390)))
    (declare (type s64 a b))
    (setq b (+ (ash (mul32 b a) -14) #x91C))
    (setq b (+ (ash (mul32 b a) -14) #xFB6))
    (setq b (+ (ash (mul32 b a) -14) #x16AA))
    (setq b (+ (ash (mul32 b a) -14) #x2081))
    (setq b (+ (ash (mul32 b a) -14) #x3651))
    (setq b (+ (ash (mul32 b a) -14) #xA2F9))
    (setq *atan-a* a *atan-b* b)
    (sext 16 (wrap 16 (ash (mul32 tangent b) -16)))))

(defun bios-arctan2 (x y)
  "the angle of (X, Y) as a 16-bit turn; *ATAN-A* the ArcTan's a where one ran"
  (declare (type s64 x y))
  (cond ((= y 0) (if (>= x 0) 0 #x8000))
        ((= x 0) (if (>= y 0) #x4000 #xC000))
        (t (let ((over-x (if (= x -1) (s32 (- 0 (ash y 14))) (truncate (s32 (ash y 14)) x)))
                 (over-y (if (= y -1) (s32 (- 0 (ash x 14))) (truncate (s32 (ash x 14)) y))))
             (declare (type s64 over-x over-y))
             (wrap 16 (if (>= y 0)
                          (cond ((and (>= x 0) (>= x y)) (bios-arctan over-x))
                                ((and (< x 0) (>= (- 0 x) y)) (+ (bios-arctan over-x) #x8000))
                                (t (- #x4000 (bios-arctan over-y))))
                          (cond ((and (<= x 0) (> (- 0 x) (- 0 y))) (+ (bios-arctan over-x) #x8000))
                                ((and (> x 0) (>= x (- 0 y))) (bios-arctan over-x))
                                (t (- #xC000 (bios-arctan over-y))))))))))

;;; ---- copies ------------------------------------------------------------------------------------------------

(defun bios-cpu-set (src dst control fast)
  "CpuSet (FAST 0) and CpuFastSet (1): a fill reads its unit once"
  (declare (type u32 src dst control) (type u8 fast))
  (let ((count (logand control #x1FFFFF)) (fill (logbitp 24 control)) (s src) (d dst) (v 0))
    (declare (type u32 count s d v))
    (when (= fast 1) (setq count (logand (+ count 7) (lognot 7))))
    (if (or (= fast 1) (logbitp 26 control))
        (progn
          (when fill (setq v (cr32 s)))
          (dotimes (i count)
            (unless fill (setq v (cr32 s)))
            (cw32 d v)
            (setq s (wrap 32 (+ s 4)) d (wrap 32 (+ d 4)))))
        (progn
          (when fill (setq v (ash (cr16 s) (if (logbitp 0 s) -8 0))))
          (dotimes (i count)
            (unless fill (setq v (ash (cr16 s) (if (logbitp 0 s) -8 0))))
            (cw16 d v)
            (setq s (wrap 32 (+ s 2)) d (wrap 32 (+ d 2)))))))
  nil)

;;; ---- the affine sets -------------------------------------------------------------------------------------

;; the sine of each of 256 steps around the circle in 1.14, cut toward zero (made when the table expands)
(defmacro define-sine-table ()
  `(progn
     (declaim (type (simple-array (signed-byte 32) (256)) *bios-sine*))
     (defparameter *bios-sine*
       (make-array 256 :element-type '(signed-byte 32)
                       :initial-contents ',(loop for i below 256
                                                 collect (truncate (* (sin (* i (/ (* 2 (acos -1d0)) 256))) 16384)))))))
(define-sine-table)

(defun bios-sin (angle) (declare (type u32 angle)) (aref *bios-sine* (logand (ash angle -8) #xFF)))
(defun bios-cos (angle) (declare (type u32 angle)) (aref *bios-sine* (logand (+ (ash angle -8) 64) #xFF)))

(defun bios-bg-affine-set (src dst count)
  (declare (type u32 src dst count))
  (let ((s src) (d dst))
    (declare (type u32 s d))
    (dotimes (i count)
      (let* ((ox (s32 (cr32 s))) (oy (s32 (cr32 (+ s 4)))) (cx (sext 16 (cr16 (+ s 8)))) (cy (sext 16 (cr16 (+ s 10))))
             (sx (sext 16 (cr16 (+ s 12)))) (sy (sext 16 (cr16 (+ s 14)))) (angle (cr16 (+ s 16)))
             (pa (ash (* sx (bios-cos angle)) -14)) (pb (- 0 (ash (* sx (bios-sin angle)) -14)))
             (pc (ash (* sy (bios-sin angle)) -14)) (pd (ash (* sy (bios-cos angle)) -14)))
        (declare (type s64 ox oy cx cy sx sy pa pb pc pd) (type u32 angle))
        (cw16 d (wrap 16 pa)) (cw16 (+ d 2) (wrap 16 pb)) (cw16 (+ d 4) (wrap 16 pc)) (cw16 (+ d 6) (wrap 16 pd))
        (cw32 (+ d 8) (wrap 32 (- ox (+ (* pa cx) (* pb cy)))))
        (cw32 (+ d 12) (wrap 32 (- oy (+ (* pc cx) (* pd cy))))))
      (setq s (wrap 32 (+ s 20)) d (wrap 32 (+ d 16)))))
  nil)

(defun bios-obj-affine-set (src dst count stride)
  (declare (type u32 src dst count stride))
  (let ((s src) (d dst))
    (declare (type u32 s d))
    (dotimes (i count)
      (let* ((sx (sext 16 (cr16 s))) (sy (sext 16 (cr16 (+ s 2)))) (angle (cr16 (+ s 4))))
        (declare (type s64 sx sy) (type u32 angle))
        (cw16 d (wrap 16 (ash (* sx (bios-cos angle)) -14)))
        (cw16 (wrap 32 (+ d stride)) (wrap 16 (- 0 (ash (* sx (bios-sin angle)) -14))))
        (cw16 (wrap 32 (+ d (* 2 stride))) (wrap 16 (ash (* sy (bios-sin angle)) -14)))
        (cw16 (wrap 32 (+ d (* 3 stride))) (wrap 16 (ash (* sy (bios-cos angle)) -14))))
      (setq s (wrap 32 (+ s 8)) d (wrap 32 (+ d (* 4 stride))))))
  nil)

;;; ---- unpacking -------------------------------------------------------------------------------------------

(defun bios-bit-unpack (src dst info)
  (declare (type u32 src dst info))
  (let ((len (cr16 info)) (in-w (cr8 (+ info 2))) (out-w (cr8 (+ info 3))) (offset (cr32 (+ info 4))))
    (declare (type u32 len in-w out-w offset))
    (when (and (or (= in-w 1) (= in-w 2) (= in-w 4) (= in-w 8))
               (or (= out-w 1) (= out-w 2) (= out-w 4) (= out-w 8) (= out-w 16) (= out-w 32))
               (>= out-w in-w))
      (let ((zeros (logbitp 31 offset)) (off (logand offset #x7FFFFFFF)) (word 0) (held 0) (d dst)
            (in-mask (- (ash 1 in-w) 1)) (out-mask (if (= out-w 32) #xFFFFFFFF (- (ash 1 out-w) 1))))
        (declare (type u32 off word held d in-mask out-mask))
        (dotimes (i len)
          (let ((byte (cr8 (wrap 32 (+ src i)))) (bit 0))
            (declare (type u32 byte bit))
            (loop while (< bit 8)
                  do (let ((v (logand (ash byte (- bit)) in-mask)))
                       (declare (type u32 v))
                       (when (or (/= v 0) zeros) (setq v (logand (+ v off) out-mask)))
                       (setq word (logior word (wrap 32 (ash v held))) held (+ held out-w))
                       (when (= held 32) (cw32 d word) (setq d (wrap 32 (+ d 4)) word 0 held 0)))
                     (setq bit (+ bit in-w)))))
        (cond ((= held 0) nil)
              ((<= held 8) (cw8 d word))
              ((<= held 16) (cw16 d word))
              (t (cw32 d word))))))
  nil)

;; the writer of decompressed bytes: one at a time, or two at a time as a halfword (the "Vram" calls)
(declaim (type u32 *out-at*) (type u8 *out-half* *out-held*) (type u32 *out-low*))
(defparameter *out-at* 0)
(defparameter *out-half* 0)
(defparameter *out-held* 0)
(defparameter *out-low* 0)

(defun out-start (at half) (declare (type u32 at) (type u8 half)) (setq *out-at* at *out-half* half *out-held* 0) nil)

(defun out-put (byte)
  (declare (type u32 byte))
  (cond ((= *out-half* 0) (cw8 *out-at* byte))
        ((= *out-held* 0) (setq *out-low* byte *out-held* 1))
        (t (cw16 (logand *out-at* (lognot 1)) (logior *out-low* (ash byte 8))) (setq *out-held* 0)))
  (setq *out-at* (wrap 32 (+ *out-at* 1)))
  nil)

(defun out-end ()
  "a byte the halfwords' writer still holds, written alone in its halfword"
  (when (and (= *out-half* 1) (= *out-held* 1)) (cw16 (logand *out-at* (lognot 1)) *out-low*) (setq *out-held* 0))
  nil)

(defun bios-lz77 (source dst half)
  (declare (type u32 source dst) (type u8 half))
  (let* ((turn (* 8 (logand source 3))) (header (rotr 32 (cr32 source) turn))
         (size (ash header -8)) (made 0) (src (wrap 32 (+ source 4))))
    (declare (type u32 turn header size made src))
    (out-start dst half)
    (loop while (< made size)
          do (let ((flags (cr8 src)) (bit 0))
               (declare (type u32 flags bit))
               (setq src (wrap 32 (+ src 1)))
               (loop while (and (< bit 8) (< made size))
                     do (if (not (logbitp 7 flags))
                            (progn (out-put (cr8 src)) (setq src (wrap 32 (+ src 1)) made (+ made 1)))
                            (let* ((first (cr8 src)) (second (cr8 (wrap 32 (+ src 1)))) (len (+ (ash first -4) 3))
                                   (dist (+ (logior (ash (logand first 15) 8) second) 1)) (i 0))
                              (declare (type u32 first second len dist i))
                              (setq src (wrap 32 (+ src 2)))
                              (loop while (and (< i len) (< made size))
                                    do (out-put (cr8 (wrap 32 (- *out-at* dist))))
                                       (setq i (+ i 1) made (+ made 1)))))
                        (setq flags (wrap 8 (ash flags 1)) bit (+ bit 1)))))
    (out-end))
  nil)

(defun bios-huffman (source dst)
  (declare (type u32 source dst))
  (let* ((src (logand source (lognot 3))) (header (cr32 src)) (bits (if (= (logand header 15) 0) 8 (logand header 15)))
         (remaining (ash header -8)) (tree (wrap 32 (+ src 5))) (at tree) (node 0) (block 0) (seen 0) (d dst))
    (declare (type u32 src header bits remaining tree at node block seen d))
    (unless (or (/= (mod 32 bits) 0) (= bits 1))
      (setq src (wrap 32 (+ src 5 (* 2 (cr8 (+ src 4))) 1)) node (cr8 at))
      (loop while (> remaining 0)
            do (let ((stream (cr32 src)) (left 32))
                 (declare (type u32 stream left))
                 (setq src (wrap 32 (+ src 4)))
                 (loop while (and (> left 0) (> remaining 0))
                       do (let ((next (+ (logand at (lognot 1)) (* 2 (logand node #x3F)) 2)) (right (logbitp 31 stream)))
                            (declare (type u32 next))
                            (if (not (logbitp (if right 6 7) node))
                                (setq at (if right (+ next 1) next) node (cr8 at))
                                (let ((symbol (cr8 (if right (+ next 1) next))))
                                  (declare (type u32 symbol))
                                  (setq block (logior block (wrap 32 (ash (logand symbol (- (ash 1 bits) 1)) seen)))
                                        seen (+ seen bits) at tree node (cr8 tree))
                                  (when (= seen 32)
                                    (cw32 d block)
                                    (setq d (wrap 32 (+ d 4)) remaining (if (> remaining 4) (- remaining 4) 0)
                                          block 0 seen 0)))))
                          (setq left (- left 1) stream (wrap 32 (ash stream 1))))))
      (setf (gr 0) src (gr 1) d)))
  nil)

(defun bios-run-length (source dst half)
  (declare (type u32 source dst) (type u8 half))
  (let ((size (ash (cr32 source) -8)) (made 0) (src (wrap 32 (+ source 4))))
    (declare (type u32 size made src))
    (out-start dst half)
    (loop while (< made size)
          do (let ((flag (cr8 src)))
               (declare (type u32 flag))
               (setq src (wrap 32 (+ src 1)))
               (if (logbitp 7 flag)
                   (let ((byte (cr8 src)) (n (+ (logand flag #x7F) 3)))
                     (declare (type u32 byte n))
                     (setq src (wrap 32 (+ src 1)))
                     (loop while (and (> n 0) (< made size)) do (out-put byte) (setq n (- n 1) made (+ made 1))))
                   (let ((n (+ (logand flag #x7F) 1)))
                     (declare (type u32 n))
                     (loop while (and (> n 0) (< made size))
                           do (out-put (cr8 src)) (setq src (wrap 32 (+ src 1)) n (- n 1) made (+ made 1)))))))
    (out-end))
  nil)

(defun bios-unfilter (source dst in-w out-w)
  "the difference unfilters: IN-W bytes a unit in, OUT-W out (8-bit units paired into halfwords for 1 and 2)"
  (declare (type u32 source dst) (type u8 in-w out-w))
  (let* ((src (logand source (lognot 3))) (remaining (s32 (ash (cr32 src) -8))) (prev 0) (d dst) (held 0) (pair 0))
    (declare (type u32 src prev d held pair) (type s64 remaining))
    (setq src (wrap 32 (+ src 4)))
    (loop while (> remaining 0)
          do (let ((v (if (= in-w 2) (wrap 16 (+ (cr16 src) prev)) (wrap 8 (+ (cr8 src) prev)))))
               (declare (type u32 v))
               (setq prev v src (wrap 32 (+ src in-w)))
               (cond ((and (= out-w 2) (= in-w 1))
                      (setq held (logior held (ash v (* 8 pair))) pair (+ pair 1))
                      (when (= pair 2)
                        (cw16 d held)
                        (setq d (wrap 32 (+ d 2)) remaining (- remaining 2) pair 0 held 0)))
                     ((= out-w 1) (cw8 d v) (setq d (wrap 32 (+ d 1)) remaining (- remaining 1)))
                     (t (cw16 d v) (setq d (wrap 32 (+ d 2)) remaining (- remaining 2))))))
    (setf (gr 0) src (gr 1) d))
  nil)

;;; ---- resets ----------------------------------------------------------------------------------------------

(defun bios-register-ram-reset (flags)
  "the memories and registers FLAGS names put back as the BIOS leaves them; DISPCNT 80h whatever FLAGS says"
  (declare (type u32 flags))
  (cw16 #x04000000 #x0080)
  (when (logbitp 0 flags) (guest-zero +ewram-base+ +ewram-size+))
  (when (logbitp 1 flags) (guest-zero +iwram-base+ (- +iwram-size+ #x200)))
  (when (logbitp 2 flags) (guest-zero +pal-base+ +pal-size+))
  (when (logbitp 3 flags) (guest-zero +vram-base+ +vram-size+))
  (when (logbitp 4 flags) (guest-zero +oam-base+ +oam-size+))
  (when (logbitp 5 flags)
    (cw16 #x04000128 0) (cw16 #x04000134 #x8000) (cw16 #x0400012A 0) (cw16 #x04000140 0)
    (cw32 #x04000150 0) (cw32 #x04000154 0))
  (when (logbitp 6 flags)
    (cw16 #x04000060 0) (cw16 #x04000062 0) (cw16 #x04000064 0) (cw16 #x04000068 0) (cw16 #x0400006C 0)
    (cw16 #x04000070 0) (cw16 #x04000072 0) (cw16 #x04000074 0) (cw16 #x04000078 0) (cw16 #x0400007C 0)
    (cw16 #x04000080 0) (cw16 #x04000082 0) (cw16 #x04000084 0)
    (cw16 #x04000088 #x0200)
    (let ((at #x90)) (declare (type u32 at)) (loop while (< at #xA0) do (cw32 (+ #x04000000 at) 0) (setq at (+ at 4)))))
  (when (logbitp 7 flags)
    (let ((at 4)) (declare (type u32 at))
      (loop while (< at #x56) do (unless (= at 6) (cw16 (+ #x04000000 at) 0)) (setq at (+ at 2))))
    (cw16 #x04000020 #x100) (cw16 #x04000026 #x100) (cw16 #x04000030 #x100) (cw16 #x04000036 #x100)
    (let ((at #xB0)) (declare (type u32 at)) (loop while (< at #xE0) do (cw16 (+ #x04000000 at) 0) (setq at (+ at 2))))
    (let ((at #x100)) (declare (type u32 at)) (loop while (< at #x110) do (cw16 (+ #x04000000 at) 0) (setq at (+ at 2))))
    (cw16 #x04000200 0) (cw16 #x04000202 #xFFFF) (cw16 #x04000204 0) (cw16 #x04000208 0))
  nil)

(defun bios-soft-reset ()
  "SoftReset: IWRAM's top 200h bytes (the stacks, the BIOS's flags, the handler) cleared, R0-R12 0, the IRQ and
   supervisor stacks set with their LR and SPSR 0, system mode in ARM state, from EWRAM's start when the byte at
   03007FFAh asks for it, else from the cartridge's"
  (let ((entry (if (= (cr8 #x03007FFA) 0) +rom-base+ +ewram-base+)) (c *cpu*))
    (declare (type u32 entry))
    (guest-zero (+ +iwram-base+ (- +iwram-size+ #x200)) #x200)
    (cpu-mode-set +mode-irq+)
    (setf (gr 13) #x03007FA0 (gr 14) 0)
    (arm-set-spsr-of c 0)
    (cpu-mode-set +mode-svc+)
    (setf (gr 13) #x03007FE0 (gr 14) 0)
    (arm-set-spsr-of c 0)
    (cpu-mode-set #x1F)
    (arm-write-cpsr c #x1F)
    (dotimes (i 13) (setf (gr i) 0))
    (setf (gr 13) #x03007F00)
    (cpu-jump entry))
  nil)

;;; ---- MidiKey2Freq ------------------------------------------------------------------------------------------

;; 2^(-i / 3072) times 2^32, for i a 3072th of an octave (the 256 steps of a semitone): made when the table expands
(defmacro define-pitch-table ()
  `(progn
     (declaim (type (simple-array (unsigned-byte 64) (3072)) *bios-pitch*))
     (defparameter *bios-pitch*
       (make-array 3072 :element-type '(unsigned-byte 64)
                        :initial-contents ',(loop for i below 3072
                                                  collect (round (* (expt 2d0 (- (/ i 3072d0))) 4294967296d0)))))))
(define-pitch-table)

(defun bios-midi-key-2-freq (wave key fine)
  "the wave's sample rate (its word at WAVE + 4) at the MIDI key KEY and the fraction FINE / 256 of a semitone:
   rate / 2^((180 - key - fine / 256) / 12), rounded down *(unverified: mGBA computes it in floats)*"
  (declare (type u32 wave key fine))
  (let* ((rate (cr32 (+ wave 4))) (down (- (* 180 256) (+ (* key 256) (logand fine #xFF)))))
    (declare (type u32 rate) (type s64 down))
    (if (< down 0)
        (wrap 32 (* rate (ash 1 (min 31 (floor (- 0 down) 3072)))))
        (let ((octaves (floor down 3072)) (step (mod down 3072)))
          (declare (type s64 octaves step))
          (if (>= octaves 32) 0 (wrap 32 (ash (* rate (aref *bios-pitch* step)) (- 0 32 octaves))))))))
