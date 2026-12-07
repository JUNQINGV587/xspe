;;;; bus.lisp - the CPU's memory map: the BIOS, the work RAMs, the registers, the palette, VRAM, the OAM, the cartridge; each access's cycles.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every load, store and fetch of the CPU comes here (the a32-bus switch,
;;;; src/isa/a32/bus.lisp: ARM-BUS-READ8 .. ARM-BUS-WRITE64 defined again).
;;;; The map decodes the address's bits 27-24 (GBATEK "GBA Memory Map"
;;;; *(unverified)*; [NBA] Sources/Bus/Bus.cc and [SCARLETNX-AGB] decode it
;;;; the same):
;;;;
;;;;   00000000h  the BIOS, 16 KiB: read only by code in the BIOS; from
;;;;              anywhere else a read gives the BIOS's last fetched opcode
;;;;              (*BIOS-OP*, sched.lisp)
;;;;   02000000h  EWRAM, 256 KiB, mirrored to 02FFFFFFh
;;;;   03000000h  IWRAM, 32 KiB, mirrored to 03FFFFFFh
;;;;   04000000h  the registers (io.lisp)
;;;;   05000000h  the palette, 1 KiB, mirrored
;;;;   06000000h  VRAM, 96 KiB in windows of 128 KiB whose last 32 KiB repeat
;;;;              the 32 KiB before them; in the bitmap modes (DISPCNT's mode
;;;;              3-5) the window's 16 KiB at 18000h-1BFFFh read 0 and take no
;;;;              write ([SCARLETNX-AGB], as mGBA and [NBA] have it)
;;;;   07000000h  the OAM, 1 KiB, mirrored
;;;;   08000000h  the cartridge's ROM (wait states 0), again at 0A000000h (1) and
;;;;              0C000000h (2) (cart.lisp); its GPIO port at C4h-C9h of each
;;;;              (gpio.lisp)
;;;;   0E000000h  the cartridge's save memory, 8 bits wide; its EEPROM at
;;;;              0D000000h (save.lisp)
;;;;
;;;; and nothing else: 00004000h-01FFFFFFh and from 10000000h a read gives the
;;;; open bus, the opcode the CPU fetched last (OPEN-BUS), a write is lost. The
;;;; bus has no unaligned access: a halfword's or a word's address drops its
;;;; low bits here (the rotation of an unaligned LDR is the CPU model's), but
;;;; on the save memory's 8-bit bus, where the address names its byte. A
;;;; byte written to the palette or to the backgrounds' part of VRAM lands in
;;;; both halves of its halfword; one written to the objects' part of VRAM
;;;; (from 10000h, from 14000h in the bitmap modes) or to the OAM is lost.
;;;;
;;;; The cycles of an access ([NBA] Bus.cc; WAITCNT's wait states, GBATEK
;;;; "GBA System Control" *(unverified)*): 1 for the BIOS, IWRAM, the
;;;; registers and the OAM; 3 for a byte or halfword of EWRAM, 6 for a word
;;;; (its bus is 16 bits wide with 2 wait states); 1 and 2 for the palette and
;;;; VRAM; the cartridge's 16-bit bus 1 + its first access's wait states
;;;; (WAITCNT: 4, 3, 2 or 8) or its sequential ones' (WS0 2 or 1, WS1 4 or 1,
;;;; WS2 8 or 1), a word two halfwords, the second sequential; the save memory
;;;; 1 + its wait states. An access is sequential when it is at the address
;;;; after the access before it, not at a 128 KiB boundary of the cartridge.
;;;; Not described: the cartridge's prefetch unit (WAITCNT bit 14), the CPU's
;;;; internal cycles (a multiply's, a register shift's, a load's last), and
;;;; the PPU's hold on VRAM, the palette and the OAM while it draws.
;;;;
;;;; The recompiler (src/rec/a32x86.lisp) holds in its blocks code from the
;;;; cartridge's ROM (08000000h-0CFFFFFFh, but the GPIO port's registers at
;;;; C4h-C9h of each window) and from the first mirror of EWRAM and IWRAM;
;;;; code anywhere else is interpreted (CODE-BLOCK-P). A block's fetches are
;;;; counted as CHARGE counts them (FETCH-CYCLES, FETCH-TAKE). It marks the 256-byte lines
;;;; of the work RAMs it read code from (*CODE-LINES*: EWRAM's 1024, then
;;;; IWRAM's 128); a store to one, by the CPU, a DMA or the BIOS, at any
;;;; mirror, unmarks it and queues it (*CODE-DIRTY*), and the recompiler drops
;;;; the blocks that may hold its code before it runs another
;;;; (CODE-DIRTY-NEXT), all of them when more lines were written than the
;;;; queue holds (*CODE-OVERFLOW*), as the N64's RDRAM does
;;;; (src/sys/n64/rdram.lisp). A mark outlives the blocks of its line when the
;;;; recompiler drops every block (its code region full, a state loaded): a
;;;; store there then drops nothing. A build whose CPU runs in its
;;;; interpreter only (the interp switch) has none of this.

(in-package :sys.gba)

;;; ---- the registers as written (io.lisp reads and writes them; the display's are gpu.lisp's) ------------

(declaim (type (simple-array u16 (512)) *io*))
(defparameter *io* (make-array 512 :element-type 'u16 :initial-element 0))

;; DISPCNT's BG mode, which decides VRAM's map
(defmacro bg-mode () `(logand (gba-gpu-written 0) 7))

;;; ---- the wait states (WAITCNT, io.lisp) ------------------------------------------------------------

;; the cartridge's wait states 0, 1, 2 and the save memory's (3): a first access's and a sequential one's
(declaim (type (simple-array u8 (4)) *ws-first* *ws-second*) (type u32 *bus-next*))
(defparameter *ws-first* (make-array 4 :element-type 'u8 :initial-element 4))
(defparameter *ws-second* (make-array 4 :element-type 'u8 :initial-element 2))
(defparameter *bus-next* 0)              ; the address after the last access: the next one there is sequential

(defun ws-first (bits) (declare (type u32 bits)) (case bits (0 4) (1 3) (2 2) (t 8)))

(defun waitcnt-set (v)
  "the wait states WAITCNT V sets: the save memory's (bits 0-1), WS0's (2-3, 4), WS1's (5-6, 7), WS2's (8-9, 10)"
  (declare (type u32 v))
  (setf (aref *ws-first* 0) (ws-first (bit-field v 2 2)) (aref *ws-second* 0) (if (= (bit-at v 4) 1) 1 2)
        (aref *ws-first* 1) (ws-first (bit-field v 5 2)) (aref *ws-second* 1) (if (= (bit-at v 7) 1) 1 4)
        (aref *ws-first* 2) (ws-first (bit-field v 8 2)) (aref *ws-second* 2) (if (= (bit-at v 10) 1) 1 8)
        (aref *ws-first* 3) (ws-first (bit-field v 0 2)) (aref *ws-second* 3) (ws-first (bit-field v 0 2)))
  nil)

(defun access-cycles (page width a seq)
  "the cycles of an access of WIDTH bits at A, in the region PAGE (A's bits 27-24, 16 above them), sequential
   when SEQ is 1 (the cartridge's: not at a 128 KiB boundary)"
  (declare (type u32 page width a) (type u8 seq))
  (case page
    (2 (if (= width 32) 6 3))
    ((5 6) (if (= width 32) 2 1))
    ((8 9 10 11 12 13)
     (let* ((ws (ash (- page 8) -1))
            (first (+ 1 (if (and (= seq 1) (/= (logand a #x1FFFF) 0)) (aref *ws-second* ws) (aref *ws-first* ws)))))
       (declare (type u32 ws first))
       (if (= width 32) (+ first 1 (aref *ws-second* ws)) first)))
    ((14 15) (+ 1 (aref *ws-first* 3)))
    (t 1)))

(defmacro page-of (a) `(if (>= ,a #x10000000) 16 (ash ,a -24)))

(defun charge (width al)
  "the CPU's access of WIDTH bits at AL (aligned) counted: its cycles, sequential after the access before it"
  (declare (type u8 width) (type u32 al))
  (setq *cycles* (+ *cycles* (access-cycles (page-of al) width al (if (= al *bus-next*) 1 0)))
        *bus-next* (wrap 32 (+ al (ash width -3))))
  nil)

(defun fetch-cycles (pc n bytes)
  "the cycles of a recompiled block's N fetches of BYTES (2 or 4) from PC (aligned), as CHARGE counts each: the
   first sequential after the access before it, each other after the one before it; nothing counted. Fetches
   within one 128 KiB window (a region's page holds whole ones) cost the first's and then the second's cycles
   each; one that crosses into another is counted a fetch at a time"
  (declare (type u32 pc n bytes))
  (let ((width (* 8 bytes)) (seq (if (= pc *bus-next*) 1 0)) (last (wrap 32 (+ pc (* (- n 1) bytes)))))
    (declare (type u32 width last) (type u8 seq))
    (cond ((= n 0) 0)
          ((= (ash pc -17) (ash last -17))
           (let ((page (page-of pc)))
             (+ (access-cycles page width pc seq)
                (* (- n 1) (access-cycles page width (wrap 32 (+ pc bytes)) 1)))))
          (t (let ((c 0) (a pc))
               (declare (type u64 c) (type u32 a))
               (dotimes (i n)
                 (setq c (+ c (access-cycles (page-of a) width a seq)) a (wrap 32 (+ a bytes)) seq 1))
               c)))))

(defun fetch-take (pc n bytes)
  "the N fetches of FETCH-CYCLES counted"
  (declare (type u32 pc n bytes))
  (unless (= n 0)
    (setq *cycles* (+ *cycles* (fetch-cycles pc n bytes)) *bus-next* (wrap 32 (+ pc (* n bytes)))))
  nil)

;;; ---- code for the recompiler's blocks (above) ------------------------------------------------------

(defconstant +code-ewram-lines+ (ash +ewram-size+ -8))
(defconstant +code-lines+ (+ +code-ewram-lines+ (ash +iwram-size+ -8)))
(defconstant +code-queue+ 64)
(defmacro define-code-lines ()
  `(progn
     (declaim (type (simple-array u8 (,+code-lines+)) *code-lines*)
              (type (simple-array u32 (,+code-queue+)) *code-dirty*))
     (defparameter *code-lines* (make-array ,+code-lines+ :element-type 'u8 :initial-element 0)
       "1 for each 256-byte line of EWRAM (the first ones) and IWRAM (the last) a block holds code of")
     (defparameter *code-dirty* (make-array ,+code-queue+ :element-type 'u32 :initial-element 0)
       "the marked lines stored to since the recompiler last looked")))
(define-code-lines)
(declaim (type u8 *code-ndirty* *code-taken* *code-overflow*))
(defparameter *code-ndirty* 0)
(defparameter *code-taken* 0 "the queued lines CODE-DIRTY-NEXT gave since the last store to a marked one")
(defparameter *code-overflow* 0 "1: more lines were stored to than *CODE-DIRTY* holds")

(defun code-block-p (a)
  "may a block hold the instruction at A? The ROM's windows but the GPIO port's registers, and the first mirror
   of EWRAM and IWRAM"
  (declare (type u32 a))
  (let ((page (page-of a)))
    (declare (type u32 page))
    (cond ((= page 2) (< a (+ +ewram-base+ +ewram-size+)))
          ((= page 3) (< a (+ +iwram-base+ +iwram-size+)))
          ((and (>= page 8) (<= page 12))
           (let ((o (logand a (- +rom-max+ 1)))) (or (< o #xC4) (>= o #xCA))))
          (t nil))))

(defun code-line (a)
  "the line of *CODE-LINES* of A in EWRAM or IWRAM, at any mirror; +CODE-LINES+ elsewhere"
  (declare (type u32 a))
  (case (page-of a)
    (2 (ash (logand a (- +ewram-size+ 1)) -8))
    (3 (+ +code-ewram-lines+ (ash (logand a (- +iwram-size+ 1)) -8)))
    (t +code-lines+)))

(defun code-mark (a)
  (declare (type u32 a))
  (let ((ln (code-line a)))
    (when (< ln +code-lines+) (setf (aref *code-lines* ln) 1)))
  nil)

(defun code-stored (a)
  "a store at A in EWRAM or IWRAM: a line a block holds code of unmarked and queued"
  (declare (type u32 a))
  (let ((ln (code-line a)))
    (when (and (< ln +code-lines+) (/= (aref *code-lines* ln) 0))
      (setf (aref *code-lines* ln) 0)
      (if (< *code-ndirty* +code-queue+)
          (setf (aref *code-dirty* *code-ndirty*) ln *code-ndirty* (+ *code-ndirty* 1))
          (setq *code-overflow* 1))
      (setq *code-stored* 1)))
  nil)

(defmacro code-store (a)
  "a store at A, in a build with the recompiler (above)"
  `(build-case (:interp nil) (t (code-stored ,a))))

(defun code-dirty-next ()
  (cond ((= *code-overflow* 1)
         (setq *code-overflow* 0 *code-ndirty* 0 *code-taken* 0)
         +code-all+)
        ((< *code-taken* *code-ndirty*)
         (let ((ln (aref *code-dirty* *code-taken*)))
           (setq *code-taken* (+ *code-taken* 1))
           (if (< ln +code-ewram-lines+)
               (+ +ewram-base+ (ash ln 8))
               (+ +iwram-base+ (ash (- ln +code-ewram-lines+) 8)))))
        (t (setq *code-ndirty* 0 *code-taken* 0) +code-none+)))

;;; ---- the memories --------------------------------------------------------------------------------

(defconstant +no-vram+ #xFFFFFFFF)

(defun vram-offset (a)
  "VRAM's offset of A in its window, or +NO-VRAM+ where the bitmap modes leave none"
  (declare (type u32 a))
  (let ((o (logand a #x1FFFF)))
    (declare (type u32 o))
    (cond ((and (>= (bg-mode) 3) (= (logand o #x1C000) #x18000)) +no-vram+)
          ((>= o #x18000) (- o #x8000))
          (t o))))

(defun rom-half (o)
  "the ROM's halfword at offset O (even): the image's over its extent, past it the address the cartridge latched;
   the GPIO port's registers once it was written (gpio.lisp)"
  (declare (type u32 o))
  (cond ((and (= *gp-touched* 1) (>= o #xC4) (< o #xCA)) (logior (gpio-view o) (ash (gpio-view (+ o 1)) 8)))
        ((< o *rom-extent*) (mem-read 16 (+ +rom-base+ (mod o *rom-size*)) :le))
        (t (logand (ash o -1) #xFFFF))))

(defun rom-read (width a)
  (declare (type u8 width) (type u32 a))
  (let ((o (logand a (- +rom-max+ 1))))
    (declare (type u32 o))
    (case width
      (8 (bit-field (rom-half (logand o (lognot 1))) (* 8 (logand o 1)) 8))
      (16 (rom-half o))
      (t (logior (rom-half o) (ash (rom-half (+ o 2)) 16))))))

;;; ---- the open bus --------------------------------------------------------------------------------

(defun peek (width a)
  "WIDTH bits of memory at A with no cycles and no register read: the open bus's look at the code"
  (declare (type u8 width) (type u32 a))
  (case (if (>= a #x10000000) 16 (ash a -24))
    (0 *bios-op*)
    (2 (mem-rd width (+ +ewram-base+ (logand a #x3FFFF))))
    (3 (mem-rd width (+ +iwram-base+ (logand a #x7FFF))))
    (5 (mem-rd width (+ +pal-base+ (logand a #x3FF))))
    (6 (let ((o (vram-offset a))) (if (= o +no-vram+) 0 (mem-rd width (+ +vram-base+ o)))))
    (7 (mem-rd width (+ +oam-base+ (logand a #x3FF))))
    ((8 9 10 11 12 13) (rom-read width a))
    (t 0)))

(defun open-bus-word ()
  "the word the CPU fetched last while the instruction at its pc runs ([SCARLETNX-AGB] cpu.c, from mGBA's
   GBALoadBad): A32 the word at pc + 8; Thumb the halfword at pc + 4 in both halves, but from the BIOS and
   the OAM the halfword at pc + 4 above the one at pc + 2, and from IWRAM above or below it by pc + 4's
   place in its word"
  (let* ((pc (arm-pc *cpu*)) (next (wrap 32 (+ pc 4))) (region (ash next -24)))
    (declare (type u32 pc next region))
    (if (= (bit-at (arm-cpsr *cpu*) 5) 0)
        (peek 32 (wrap 32 (+ pc 8)))
        (let ((h2 (peek 16 (wrap 32 (+ pc 2)))) (h4 (peek 16 next)))
          (declare (type u32 h2 h4))
          (if (or (= region 0) (= region 7) (and (= region 3) (= (bit-at next 1) 1)))
              (logior (ash h4 16) h2)
              (logior h4 (ash (if (= region 3) h2 h4) 16)))))))

(defun open-bus (width a)
  "a read of WIDTH bits at A where nothing answers: the open bus's lane"
  (declare (type u8 width) (type u32 a))
  (bit-field (open-bus-word) (* 8 (logand a (if (= width 8) 3 2))) width))

;;; ---- the accesses ----------------------------------------------------------------------------------

(defmacro aligned (width a) `(logand ,a (case ,width (8 #xFFFFFFFF) (16 #xFFFFFFFE) (t #xFFFFFFFC))))

(defun bus-load (width a)
  "WIDTH (8, 16, 32) bits at A, no cycles counted: A's low bits dropped for the width, but on the save memory's
   8-bit bus, which reads the byte A names"
  (declare (type u8 width) (type u32 a))
  (let ((al (aligned width a)))
    (declare (type u32 al))
    (case (page-of a)
      (0 (if (< al +bios-size+) (bit-field *bios-op* (* 8 (logand a (if (= width 8) 3 2))) width) (open-bus width a)))
      (2 (mem-rd width (+ +ewram-base+ (logand al #x3FFFF))))
      (3 (mem-rd width (+ +iwram-base+ (logand al #x7FFF))))
      (4 (io-read width al))
      (5 (mem-rd width (+ +pal-base+ (logand al #x3FF))))
      (6 (let ((o (vram-offset al))) (if (= o +no-vram+) 0 (mem-rd width (+ +vram-base+ o)))))
      (7 (mem-rd width (+ +oam-base+ (logand al #x3FF))))
      ((8 9 10 11 12) (rom-read width al))
      (13 (if (eeprom-at-p al) (eeprom-read) (rom-read width al)))
      ;; a wider read of the save memory gives the byte A names in every lane
      ((14 15) (let ((b (save-read a))) (case width (8 b) (16 (* b #x0101)) (t (* b #x01010101)))))
      (t (open-bus width a)))))

(defun bus-store (width a v)
  "WIDTH bits of V at A, no cycles counted; A as BUS-LOAD takes it"
  (declare (type u8 width) (type u32 a v))
  (let ((al (aligned width a)))
    (declare (type u32 al))
    (case (page-of a)
      (2 (code-store al) (mem-wr width (+ +ewram-base+ (logand al #x3FFFF)) v))
      (3 (code-store al) (mem-wr width (+ +iwram-base+ (logand al #x7FFF)) v))
      (4 (io-write width al v))
      (5 (if (= width 8)
             (mem-write 16 (+ +pal-base+ (logand al #x3FE)) (* (logand v #xFF) #x0101) :le)
             (mem-wr width (+ +pal-base+ (logand al #x3FF)) v)))
      (6 (let ((o (vram-offset al)))
           (declare (type u32 o))
           (cond ((= o +no-vram+) nil)
                 ((= width 8)
                  (when (< o (if (>= (bg-mode) 3) #x14000 #x10000))
                    (mem-write 16 (+ +vram-base+ (logand o (lognot 1))) (* (logand v #xFF) #x0101) :le)))
                 (t (mem-wr width (+ +vram-base+ o) v)))))
      (7 (unless (= width 8) (mem-wr width (+ +oam-base+ (logand al #x3FF)) v)))
      ;; the cartridge's GPIO port (gpio.lisp)
      ((8 10 12) (when (and (= width 16) (gpio-write-p al)) (gpio-write al v)))
      ;; the CPU's store to the EEPROM is a transfer of one halfword
      (13 (when (eeprom-at-p al) (eeprom-write v 1)))
      ;; a wider store to the save memory puts down the byte of the lane A names
      ((14 15) (save-write a (bit-field v (* 8 (logand a (case width (8 0) (16 1) (t 3)))) 8)))
      (t nil)))
  nil)

(defun bus-read (width a)
  "WIDTH bits at A as the CPU reads them, their cycles counted"
  (declare (type u8 width) (type u32 a))
  (charge width (aligned width a))
  (bus-load width a))

(defun bus-write (width a v)
  "WIDTH bits of V at A as the CPU writes them, their cycles counted"
  (declare (type u8 width) (type u32 a v))
  (charge width (aligned width a))
  (bus-store width a v)
  nil)

(defun arm-bus-read8 (a) (declare (type u32 a)) (bus-read 8 a))
(defun arm-bus-read16 (a) (declare (type u32 a)) (bus-read 16 a))
(defun arm-bus-read32 (a) (declare (type u32 a)) (bus-read 32 a))
(defun arm-bus-read64 (a)
  (declare (type u32 a))
  (let ((w (logand a #xFFFFFFFC)))
    (logior (bus-read 32 w) (ash (bus-read 32 (wrap 32 (+ w 4))) 32))))
(defun arm-bus-write8 (a v) (declare (type u32 a) (type u8 v)) (bus-write 8 a v) nil)
(defun arm-bus-write16 (a v) (declare (type u32 a) (type u16 v)) (bus-write 16 a v) nil)
(defun arm-bus-write32 (a v) (declare (type u32 a) (type u32 v)) (bus-write 32 a v) nil)
(defun arm-bus-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (let ((w (logand a #xFFFFFFFC)))
    (bus-write 32 w (ldb (byte 32 0) v))
    (bus-write 32 (wrap 32 (+ w 4)) (ldb (byte 32 32) v)))
  nil)

;; the CPU's view, for the HLE BIOS, which runs on it
(defun cpu-read (width a) (declare (type u8 width) (type u32 a)) (bus-read width a))
(defun cpu-write (width a v) (declare (type u8 width) (type u32 a v)) (bus-write width a v) nil)
