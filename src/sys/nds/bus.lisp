;;;; bus.lisp - the ARM9's memory map: its TCMs, main memory, the shared work RAM, the registers, the palettes, VRAM, the OAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every load, store and fetch of the ARM9 comes here (the a32-bus switch,
;;;; src/isa/a32/bus.lisp: ARM-BUS-READ8 .. ARM-BUS-WRITE64 defined again).
;;;; The map is GBATEK's "DS Memory Map" *(unverified)*, as [SCARLETNX-NDS]
;;;; src/nds/board/memory.c has it:
;;;;
;;;;   00000000h  the ITCM, 32 KiB through its virtual size (CP15 c9,c1,1), when
;;;;              CP15's control bit 18 has it on
;;;;   any        the DTCM, 16 KiB through its virtual size from its base (CP15
;;;;              c9,c1,0), when control bit 16 has it on; the ITCM before it
;;;;   02000000h  main memory, 4 MiB, mirrored to 02FFFFFFh
;;;;   03000000h  the shared work RAM as WRAMCNT gives the ARM9 its share: 32 KiB
;;;;              (0), the second 16 KiB (1), the first (2), none (3), mirrored
;;;;   04000000h  the registers (io.lisp)
;;;;   05000000h  the palettes, 2 KiB, mirrored
;;;;   06000000h  VRAM as the banks are mapped (vram.lisp)
;;;;   07000000h  the OAM, 2 KiB, mirrored
;;;;   FFFF0000h  the BIOS: no image is read (the HLE BIOS is not code), its data reads 0
;;;;
;;;; and nothing elsewhere (the GBA slot is empty): a read gives 0, a write
;;;; is lost. The ARM946E-S's bus has no unaligned access: a halfword's or a
;;;; word's address drops its low bits here (the rotation of an unaligned LDR
;;;; is the CPU's, the model's). The ARM9's 8-bit writes to the palettes,
;;;; VRAM and the OAM are lost, GBATEK *(unverified)*. The TCMs are the
;;;; processor's own: a DMA channel is on the bus and does not see them
;;;; (DMA-READ, DMA-WRITE: below main memory nothing, under the DTCM what is
;;;; there), as [SCARLETNX-NDS] src/nds/board/dma.c has it.

(in-package :sys.nds)

;;; ---- CP15's registers the map reads (cpu.lisp writes them) -------------------------------------------

(declaim (type u32 *cp15-control* *cp15-dtcm* *cp15-itcm* *wramcnt*))
(defparameter *cp15-control* #x00012078) ; the reset value, GBATEK *(unverified)*; boot.lisp sets the firmware's
(defparameter *cp15-dtcm* 0)
(defparameter *cp15-itcm* 0)
(defparameter *wramcnt* 3)

(defmacro tcm-size (reg) `(ash #x200 (ldb (byte 5 1) ,reg)))

(defun tcm-addr (a)
  "the store's address of A in the ITCM or the DTCM, 0 when neither has it"
  (declare (type u32 a))
  (cond ((and (logbitp 18 *cp15-control*) (< a (tcm-size *cp15-itcm*)))
         (+ +itcm-store+ (logand a (- +itcm-size+ 1))))
        ((and (logbitp 16 *cp15-control*)
              (let ((base (logand *cp15-dtcm* #xFFFFF000)))
                (and (>= a base) (< (- a base) (tcm-size *cp15-dtcm*)))))
         (+ +dtcm-store+ (logand (- a (logand *cp15-dtcm* #xFFFFF000)) (- +dtcm-size+ 1))))
        (t 0)))

(defun mem-addr (a)
  "the guest address of the memory that bus address A (not a register, not a TCM) shows, 0 for none"
  (declare (type u32 a))
  (case (ash a -24)
    (2 (+ +main-base+ (logand a (- +main-size+ 1))))
    (3 (case *wramcnt*
         (0 (+ +wram-base+ (logand a #x7FFF)))
         (1 (+ +wram-base+ #x4000 (logand a #x3FFF)))
         (2 (+ +wram-base+ (logand a #x3FFF)))
         (t 0)))
    (5 (+ +pal-base+ (logand a #x7FF)))
    (6 (vram-cpu-addr a))
    (7 (+ +oam-base+ (logand a #x7FF)))
    (t 0)))

(defmacro plain-read (width g)
  `(if (= ,g 0) 0 (mem-rd ,width ,g)))
(defmacro plain-write (width g v)
  `(unless (= ,g 0) (mem-wr ,width ,g ,v)))

;;; ---- the ARM9's accesses -----------------------------------------------------------------------------

(defun bus-read (width a)
  "WIDTH (8, 16, 32) bits at A as the ARM9 reads them, A aligned to the width"
  (declare (type u8 width) (type u32 a))
  (let ((t0 (tcm-addr a)))
    (cond ((/= t0 0) (mem-rd width t0))
          ((= (ash a -24) 4) (io-read width a))
          (t (let ((g (mem-addr a))) (plain-read width g))))))

(defun peek (width a)
  "a read for a stop's report (src/sys/gbads/cpu.lisp): the ARM9's, as BUS-READ gives it"
  (declare (type u8 width) (type u32 a))
  (bus-read width a))

;; --watch: a write to the word watched (cpu.lisp says it, with the pc)
(declaim (notinline watch-say))
(defun watch-say (width a v) (declare (type u8 width) (type u32 a v) (ignore width a v)) nil)

(defun bus-write (width a v)
  "WIDTH bits of V at A as the ARM9 writes them"
  (declare (type u8 width) (type u32 a v))
  (when (and (/= *opt-watch* 0) (= (logand a #xFFFFFFFC) (logand *opt-watch* #xFFFFFFFC)))
    (watch-say width a v))
  (let ((t0 (tcm-addr a)))
    (cond ((/= t0 0) (mem-wr width t0 v))
          ((= (ash a -24) 4) (io-write width a v))
          ((and (= width 8) (>= (ash a -24) 5) (<= (ash a -24) 7)) nil)
          (t (let ((g (mem-addr a))) (plain-write width g v)))))
  nil)

(defun arm-bus-read8 (a) (declare (type u32 a)) (bus-read 8 a))
(defun arm-bus-read16 (a) (declare (type u32 a)) (bus-read 16 (logand a #xFFFFFFFE)))
(defun arm-bus-read32 (a) (declare (type u32 a)) (bus-read 32 (logand a #xFFFFFFFC)))
(defun arm-bus-read64 (a)
  (declare (type u32 a))
  (let ((w (logand a #xFFFFFFFC)))
    (logior (bus-read 32 w) (ash (bus-read 32 (wrap 32 (+ w 4))) 32))))
(defun arm-bus-write8 (a v) (declare (type u32 a) (type u8 v)) (bus-write 8 a v) nil)
(defun arm-bus-write16 (a v) (declare (type u32 a) (type u16 v)) (bus-write 16 (logand a #xFFFFFFFE) v) nil)
(defun arm-bus-write32 (a v) (declare (type u32 a) (type u32 v)) (bus-write 32 (logand a #xFFFFFFFC) v) nil)
(defun arm-bus-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (let ((w (logand a #xFFFFFFFC)))
    (bus-write 32 w (ldb (byte 32 0) v))
    (bus-write 32 (wrap 32 (+ w 4)) (ldb (byte 32 32) v)))
  nil)

;;; ---- the bus without the TCMs: DMA, and what the HLE ARM7 reads and writes ----------------------------

(defun dma-read (width a)
  "WIDTH bits at A as a DMA channel or the ARM7 reads them: no TCM; below main memory 0"
  (declare (type u8 width) (type u32 a))
  (cond ((= (ash a -24) 4) (io-read width a))
        (t (let ((g (mem-addr a))) (plain-read width g)))))

(defun dma-write (width a v)
  (declare (type u8 width) (type u32 a v))
  (cond ((= (ash a -24) 4) (io-write width a v))
        ((and (= width 8) (>= (ash a -24) 5) (<= (ash a -24) 7)) nil)
        (t (let ((g (mem-addr a))) (plain-write width g v))))
  nil)

;; the ARM9's own view, for the HLE BIOS (which runs on the ARM9)
(defun cpu-read (width a)
  (declare (type u8 width) (type u32 a))
  (case width
    (8 (bus-read 8 a))
    (16 (bus-read 16 (logand a #xFFFFFFFE)))
    (t (bus-read 32 (logand a #xFFFFFFFC)))))
(defun cpu-write (width a v)
  (declare (type u8 width) (type u32 a v))
  (case width
    (8 (bus-write 8 a v))
    (16 (bus-write 16 (logand a #xFFFFFFFE) v))
    (t (bus-write 32 (logand a #xFFFFFFFC) v)))
  nil)
