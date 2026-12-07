;;;; mem.lisp - the Mega Drive's memory map under the 68000: the cartridge, the Z80's window, the I/O, TMSS, the VDP, the work RAM; the bus's cycles.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GENSOFT] "Memory map", [PLUTIEDEV] "Memory map". The 68000's 24-bit
;;;; space:
;;;;
;;;;   000000h-3FFFFFh  the cartridge: its ROM (cart.lisp), its battery RAM
;;;;                    over its header's range while A130F1h's bit 0 maps it
;;;;   A00000h-A0FFFFh  the Z80's space: its 8 KiB of RAM (and its mirror) at
;;;;                    0000h-3FFFh, the YM2612 at 4000h-5FFFh (ym.lisp), the
;;;;                    bank register at 6000h, the PSG at 7F11h
;;;;   A10000h-A1001Fh  the I/O chip (io.lisp)
;;;;   A11000h          the memory mode (written: nothing here)
;;;;   A11100h          the Z80's bus request: written bit 8 (a byte's bit
;;;;                    0) 1 asks for the bus; read, bit 8 is 0 while the
;;;;                    68000 has it
;;;;   A11200h          the Z80's reset: written bit 8 0 holds the Z80 in
;;;;                    reset, 1 lets it run
;;;;   A130F1h          the battery RAM's control: bit 0 maps it, bit 1
;;;;                    protects it from writes
;;;;   A14000h          TMSS: the long "SEGA" lets the VDP be used on a
;;;;                    console of version 1 or later
;;;;   C00000h-DFFFFFh  the VDP (vdp.lisp) where the address's bits 18-16 and
;;;;                    7-5 are 0: its ports at 0, 4, 8 (each twice), the PSG
;;;;                    at 11h-17h
;;;;   E00000h-FFFFFFh  the work RAM, 64 KiB, mirrored
;;;;
;;;; The 68000 reaches the Z80's space when it has the Z80's bus; a word
;;;; read there gives the byte twice, a word write writes its high byte
;;;; [GPGX] *(unverified)*. The Z80 is not described (docs/processors.md):
;;;; it never runs, so its RAM keeps what the 68000 wrote, and the bus is the
;;;; 68000's whenever it asks for it (this description's choice; the
;;;; console grants it when the Z80 releases it). A Z80 let out of reset with
;;;; its bus free would run: the run says once that it does not.
;;;;
;;;; A console with TMSS (version 1 or later) locks the VDP until "SEGA" is
;;;; written; this machine is a version 0 console, without TMSS (a choice:
;;;; io.lisp's version register), and A14000h's long is kept and does
;;;; nothing. Where nothing answers (400000h-9FFFFFh, the gaps of the I/O and
;;;; control areas, the VDP's unused addresses) a read gives 0 and a write
;;;; does nothing, both counted and the first said; the console's 68000 sees
;;;; its own bus there, or locks up (not described).
;;;;
;;;; Time (sched.lisp): each of the 68000's bus cycles is 28 master clocks,
;;;; which pass before its access, the events due by then run first; a
;;;; 32-bit access is two cycles, its high word first, as the 68000 makes
;;;; them on its 16-bit bus. A DMA's reads (vdp.lisp) take no cycle of the
;;;; 68000's: it is held for the DMA's own time.

(in-package :sys.md)

(declaim (type u8 *z80-busreq* *z80-reset* *said-z80* *said-unmapped* *code-dirty*)
         (type (simple-array (unsigned-byte 8) (256)) *code-lines*)
         (type u32 *tmss*)
         (type u64 *unmapped*))
(defparameter *z80-busreq* 0)           ; 1: the 68000 asked for the Z80's bus
(defparameter *z80-reset* 1)            ; 1: the Z80 is held in reset
(defparameter *said-z80* 0)
(defparameter *said-unmapped* 0)
(defparameter *code-dirty* 0)           ; 1: a Work RAM write touched a translated code line
(defparameter *code-lines* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *tmss* 0)                 ; A14000h's long
(defparameter *unmapped* 0)             ; accesses where nothing answers

(defun unmapped (a)
  "an access at A where nothing answers: counted, the first said -> 0"
  (declare (type u32 a))
  (setq *unmapped* (+ *unmapped* 1))
  (when (= *said-unmapped* 0)
    (setq *said-unmapped* 1)
    (say 1 "md: nothing answers at " (hex a 6) " (pc " (hex (m68k-pc *cpu*) 6) "): reads 0 and writes nothing, counted"))
  0)

(defun z80-granted-p () (= *z80-busreq* 1))

(defun z80-check ()
  "reset the Z80 when reset is asserted; catch up before state transitions"
  (when (= *z80-reset* 1)
    (z80-reset *z80*)
    (setq *z80-bank* 0))
  nil)

;;; ---- the cartridge's battery RAM --------------------------------------------------------------------

(defun sram-index (a)
  "the battery RAM's byte at 68000 address A -> its index, or #xFFFFFFFF where it has none (outside its range,
   unmapped, or the other byte of a word of an odd or even kind)"
  (declare (type u32 a))
  (if (or (= *sram-kind* 0) (= *sram-on* 0) (< a *sram-start*) (> a *sram-end*))
      #xFFFFFFFF
      (let ((i (case *sram-kind*
                 (1 (if (logbitp 0 a) (ash (- a *sram-start*) -1) #xFFFFFFFF))
                 (2 (if (logbitp 0 a) #xFFFFFFFF (ash (- a *sram-start*) -1)))
                 (t (- a *sram-start*)))))
        (declare (type u32 i))
        (if (< i *sram-size*) i #xFFFFFFFF))))

(defun cart-read8 (a)
  (declare (type u32 a))
  (let ((i (sram-index a)))
    (declare (type u32 i))
    (if (/= i #xFFFFFFFF) (mem-read 8 (+ +sram+ i)) (rom8 a))))

(defun cart-write8 (a v)
  "a write to the cartridge: the battery RAM's when it has the byte and is not protected; the ROM ignores it"
  (declare (type u32 a) (type u8 v))
  (let ((i (sram-index a)))
    (declare (type u32 i))
    (when (and (/= i #xFFFFFFFF) (= *sram-wp* 0))
      (mem-write 8 (+ +sram+ i) v)
      (setq *cart-dirty* 1)))
  nil)

;;; ---- the Z80's space, the control area, the VDP's ports ---------------------------------------------

(defun zspace-read8 (a)
  (declare (type u32 a))
  (z80-catch-up)
  (let ((z (logand a #x7FFF)))
    (declare (type u32 z))
    (cond ((< z #x4000) (mem-read 8 (+ +zram+ (logand z #x1FFF))))
          ((< z #x6000) (ym-read z))
          (t (unmapped a)))))

(defun zspace-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (z80-catch-up)
  (let ((z (logand a #x7FFF)))
    (declare (type u32 z))
    (cond ((< z #x4000) (mem-write 8 (+ +zram+ (logand z #x1FFF)) v))
          ((< z #x6000) (ym-write z v))
          ((< z #x6100) (z80-bank-write v))
          ((= (logand z #x7FF9) #x7F11) (psg-write v))
          (t (unmapped a))))
  nil)

(defun ctrl-read8 (a)
  "the control area A11000h-A11FFFh: the bus request's state at A11100h's even byte"
  (declare (type u32 a))
  (z80-catch-up)
  (if (= (logand a #x0F01) #x100) (if (z80-granted-p) 0 1) 0))

(defun ctrl-write8 (a v)
  "a byte of the control area: A11100h's and A11200h's bit 0 (the word's bit 8)"
  (declare (type u32 a) (type u8 v))
  (z80-catch-up)
  (case (logand a #x0F01)
    (#x100 (setq *z80-busreq* (logand v 1)) (z80-check))
    (#x200 (setq *z80-reset* (logxor (logand v 1) 1)) (z80-check))
    (t nil))
  nil)

(defun vdp-port (a)
  "the VDP's port at A (C00000h-DFFFFFh): its offset 0-1Fh, or #xFF where the address is not one of its"
  (declare (type u32 a))
  (if (= (logand a #x0700E0) 0) (logand a #x1F) #xFF))

(defun vdp-read16 (a)
  (declare (type u32 a))
  (let ((p (vdp-port a)))
    (declare (type u8 p))
    (cond ((< p 4) (vdp-data-read))
          ((< p 8) (vdp-status-read))
          ((< p #x10) (vdp-hv-read))
          (t (unmapped a)))))

(defun vdp-read8 (a)
  (declare (type u32 a))
  (let ((p (vdp-port a)))
    (declare (type u8 p))
    (if (< p #x10)
        (let ((w (vdp-read16 a)))
          (declare (type u16 w))
          (if (logbitp 0 a) (logand w #xFF) (ash w -8)))
        (unmapped a))))

(defun vdp-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (let ((p (vdp-port a)))
    (declare (type u8 p))
    (cond ((< p 4) (vdp-data-write v))
          ((< p 8) (vdp-ctrl-write v))
          ((and (>= p #x10) (< p #x18)) (psg-write (logand v #xFF)))
          ((or (= p #x1C) (= p #x1E)) nil)                ; the test register: nothing
          (t (unmapped a))))
  nil)

(defun vdp-write8 (a v)
  "a byte written to a port is written as a word of it twice; the PSG takes its odd bytes"
  (declare (type u32 a) (type u8 v))
  (let ((p (vdp-port a)))
    (declare (type u8 p))
    (if (and (>= p #x10) (< p #x18))
        (if (logbitp 0 p) (psg-write v) nil)
        (vdp-write16 a (logior (ash v 8) v))))
  nil)

;;; ---- the map ------------------------------------------------------------------------------------------

(defun md-read8 (a)
  "the byte at 68000 address A (24 bits)"
  (declare (type u32 a))
  (cond ((< a #x400000) (cart-read8 a))
        ((>= a #xE00000) (mem-read 8 (+ +ram+ (logand a #xFFFF))))
        ((< a #xA00000) (unmapped a))
        ((< a #xA10000) (zspace-read8 a))
        ((< a #xA10020) (io-read8 a))
        ((and (>= a #xA11000) (< a #xA12000)) (ctrl-read8 a))
        ((and (>= a #xC00000) (< a #xE00000)) (vdp-read8 a))
        (t (unmapped a))))

(defun md-read16 (a)
  "the word at 68000 address A (even, 24 bits)"
  (declare (type u32 a))
  (cond ((< a #x400000)
         (if (and (= *sram-on* 0) (< (+ a 1) *rom-size*))
             (logior (ash (mem-read 8 (+ +rom+ a)) 8) (mem-read 8 (+ +rom+ (+ a 1))))
             (logior (ash (cart-read8 a) 8) (cart-read8 (+ a 1)))))
        ((>= a #xE00000)
         (let ((off (logand a #xFFFF)))
           (declare (type u32 off))
           (logior (ash (mem-read 8 (+ +ram+ off)) 8) (mem-read 8 (+ +ram+ (logand (+ off 1) #xFFFF))))))
        ((< a #xA00000) (unmapped a))
        ((< a #xA10000) (let ((b (zspace-read8 a))) (declare (type u8 b)) (logior (ash b 8) b)))
        ((< a #xA10020) (let ((b (io-read8 a))) (declare (type u8 b)) (logior (ash b 8) b)))
        ((and (>= a #xA11000) (< a #xA12000)) (ash (ctrl-read8 a) 8))
        ((and (>= a #xC00000) (< a #xE00000)) (vdp-read16 a))
        (t (unmapped a))))

(defun md-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (cond ((< a #x400000) (cart-write8 a v))
        ((>= a #xE00000)
         (let ((off (logand a #xFFFF)))
           (declare (type u32 off))
           (mem-write 8 (+ +ram+ off) v)
           (when (= (aref *code-lines* (ash off -8)) 1) (setq *code-dirty* 1))))
        ((< a #xA00000) (unmapped a))
        ((< a #xA10000) (zspace-write8 a v))
        ((< a #xA10020) (io-write8 a v))
        ((and (>= a #xA11000) (< a #xA12000)) (ctrl-write8 a v))
        ((= a #xA130F1) (setq *sram-on* (logand v 1) *sram-wp* (logand (ash v -1) 1)))
        ((and (>= a #xA13000) (< a #xA13100)) nil)        ; a cartridge's own registers: none described
        ((and (>= a #xA14000) (< a #xA14004))
         (let ((s (* 8 (- 3 (logand a 3)))))
           (declare (type u32 s))
           (setq *tmss* (logior (logand *tmss* (logxor #xFFFFFFFF (ash #xFF s))) (ash v s)))))
        ((and (>= a #xC00000) (< a #xE00000)) (vdp-write8 a v))
        (t (unmapped a)))
  nil)

(defun md-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (cond ((>= a #xE00000)
         (let ((off (logand a #xFFFF)))
           (declare (type u32 off))
           (mem-write 16 (+ +ram+ off) v :be)
           (when (= (aref *code-lines* (ash off -8)) 1) (setq *code-dirty* 1))))
        ((and (>= a #xC00000) (< a #xE00000)) (vdp-write16 a v))
        ((and (>= a #xA00000) (< a #xA10000)) (zspace-write8 a (ash v -8)))
        ((and (>= a #xA10000) (< a #xA10020)) (io-write8 (logior a 1) (logand v #xFF)))
        ((and (>= a #xA11000) (< a #xA12000)) (ctrl-write8 a (ash v -8)))
        (t (md-write8 a (ash v -8)) (md-write8 (+ a 1) (logand v #xFF))))
  nil)

(defun md-peek16 (a)
  "the word at A with no effect: the cartridge's and the RAM's, 0 elsewhere"
  (declare (type u32 a))
  (cond ((< a #x400000) (logior (ash (cart-read8 a) 8) (cart-read8 (+ a 1))))
        ((>= a #xE00000)
         (let ((off (logand a #xFFFF)))
           (declare (type u32 off))
           (logior (ash (mem-read 8 (+ +ram+ off)) 8) (mem-read 8 (+ +ram+ (logand (+ off 1) #xFFFF))))))
        (t 0)))

(defun md-dma-read16 (a)
  "a DMA's read of the 68000's bus at A: no cycle of the 68000's"
  (declare (type u32 a))
  (md-read16 (logand a #xFFFFFE)))

;;; ---- the bus functions (src/isa/m68k/bus.lisp's) -----------------------------------------------------

(defun m68k-bus-read8 (a)
  (declare (type u32 a))
  (md-cycles +bus-clocks+)
  (md-read8 (logand a #xFFFFFF)))

(defun m68k-bus-read16 (a)
  (declare (type u32 a))
  (md-cycles +bus-clocks+)
  (md-read16 (logand a #xFFFFFF)))

(defun m68k-bus-read32 (a)
  (declare (type u32 a))
  (let ((hi (m68k-bus-read16 a)))
    (declare (type u16 hi))
    (logior (ash hi 16) (m68k-bus-read16 (logand (+ a 2) #xFFFFFF)))))

(defun m68k-bus-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (md-cycles +bus-clocks+)
  (md-write8 (logand a #xFFFFFF) v))

(defun m68k-bus-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (md-cycles +bus-clocks+)
  (md-write16 (logand a #xFFFFFF) v))

(defun m68k-bus-write32 (a v)
  (declare (type u32 a) (type u32 v))
  (m68k-bus-write16 a (ash v -16))
  (m68k-bus-write16 (logand (+ a 2) #xFFFFFF) (logand v #xFFFF)))

(defun m68k-bus-peek16 (a)
  (declare (type u32 a))
  (md-peek16 (logand a #xFFFFFF)))

(defun m68k-bus-iack (level ivec)
  "the 68000's acknowledge of LEVEL: the VDP's pending flag cleared; every level is autovectored (the VDP's
   interrupts' vectors are 70h and 78h) [GENSOFT] *(unverified)*"
  (declare (type (unsigned-byte 8) level) (type (unsigned-byte 16) ivec) (ignore ivec))
  (md-cycles +bus-clocks+)
  (vdp-iack level)
  +ivec-autovector+)
