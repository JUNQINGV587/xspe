;;;; mem.lisp - the Game Boy's memory map: the cartridge, VRAM, work RAM, OAM, the I/O registers, HRAM, IE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PANDOCS "Memory Map", "Hardware Registers"]:
;;;;
;;;;   $0000-$7FFF  the cartridge's ROM (cart.lisp); the boot ROM over $0000-$00FF
;;;;                while it is mapped ($FF50, --boot-rom)
;;;;   $8000-$9FFF  VRAM; $FF during mode 3, writes lost (ppu.lisp)
;;;;   $A000-$BFFF  the cartridge's RAM or clock
;;;;   $C000-$DFFF  work RAM; $E000-$FDFF its echo ($C000-$DDFF)
;;;;   $FE00-$FE9F  OAM; $FF during modes 2 and 3, writes lost
;;;;   $FEA0-$FEFF  not usable: reads $00, or $FF while OAM is blocked; writes lost
;;;;                (a choice: Pan Docs gives the behaviour by revision)
;;;;   $FF00-$FF7F  the I/O registers; one with no register reads $FF
;;;;   $FF80-$FFFE  HRAM; $FFFF IE
;;;;
;;;; One M-cycle (GB-MCYCLE) moves every device: the timer and the serial port
;;;; with the system counter, the OAM DMA, the PPU and the APU by their dots, the
;;;; cartridge's clock. The CPU's bus access comes first in its M-cycle, and the
;;;; devices then move (GB-BUS-READ8, GB-BUS-WRITE8, which the GBSM83's bus
;;;; functions call, bus.lisp): an access sees the devices as the M-cycles
;;;; before it left them. A choice no source states; the other order puts
;;;; mooneye's rapid_toggle, boot_div and three of its PPU interrupt timings one
;;;; M-cycle off [MOONEYE]. GB-PEEK8 reads with no M-cycle and no effect.

(in-package :sys.gb)


(declaim (type u8 *boot-on* *svbk*) (type u32 *boot-size*))
(defparameter *boot-on* 0)              ; 1: the boot ROM is mapped
(defparameter *boot-size* 0)
(defparameter *svbk* 1)                 ; the Color's work RAM bank at $D000 (src/sys/gbc); 1 here

(defun gb-mcycle ()
  "one M-cycle of every device"
  (let ((dots (if (= *double* 1) 2 4)) (old *sys*))
    (declare (type u8 dots) (type u16 old))
    (setq *dots* (+ *dots* dots))
    (timer-tick)
    (serial-tick old *sys*)
    (dma-tick)
    (ppu-tick dots)
    (apu-tick dots)
    (when (= *cart-rtc* 1) (rtc-tick dots)))
  nil)

(defun boot-mapped-p (a)
  (declare (type u16 a))
  (and (= *boot-on* 1) (or (< a #x100) (and (> *boot-size* #x100) (>= a #x200) (< a *boot-size*)))))

(defun wram-at (a)
  "work RAM's guest address for bus address A ($C000-$DFFF)"
  (declare (type u16 a))
  (if (< a #xD000) (+ +wram+ (- a #xC000)) (+ +wram+ (* *svbk* #x1000) (- a #xD000))))

(defun io-read (a)
  (declare (type u16 a))
  (cond ((= a #xFF00) (joyp-read))
        ((= a #xFF01) *sb*)
        ((= a #xFF02) (sc-read))
        ((= a #xFF04) (ash *sys* -8))
        ((= a #xFF05) *tima*)
        ((= a #xFF06) *tma*)
        ((= a #xFF07) (logior *tac* #xF8))
        ((= a #xFF0F) (logior *if* #xE0))
        ((and (>= a #xFF10) (< a #xFF40)) (apu-read a))
        ((= a #xFF40) *lcdc*)
        ((= a #xFF41) (stat-read))
        ((= a #xFF42) *scy*)
        ((= a #xFF43) *scx*)
        ((= a #xFF44) (if (lcd-on-p) (ly-read) 0))
        ((= a #xFF45) *lyc*)
        ((= a #xFF46) *dma-reg*)
        ((= a #xFF47) *bgp*)
        ((= a #xFF48) *obp0*)
        ((= a #xFF49) *obp1*)
        ((= a #xFF4A) *wy*)
        ((= a #xFF4B) *wx*)
        (t (io-read-more a))))

(defun io-write (a v)
  (declare (type u16 a) (type u8 v))
  (cond ((= a #xFF00) (joyp-write v))
        ((= a #xFF01) (setq *sb* v))
        ((= a #xFF02) (sc-write v))
        ((= a #xFF04) (div-write))
        ((= a #xFF05) (tima-write v))
        ((= a #xFF06) (tma-write v))
        ((= a #xFF07) (tac-write v))
        ((= a #xFF0F) (setq *if* (logand v #x1F)))
        ((and (>= a #xFF10) (< a #xFF40)) (apu-write a v))
        ((= a #xFF40) (lcdc-write v))
        ((= a #xFF41) (stat-write v))
        ((= a #xFF42) (setq *scy* v))
        ((= a #xFF43) (setq *scx* v))
        ((= a #xFF45) (lyc-write v))
        ((= a #xFF46) (dma-write v))
        ((= a #xFF47) (setq *bgp* v))
        ((= a #xFF48) (setq *obp0* v))
        ((= a #xFF49) (setq *obp1* v))
        ((= a #xFF4A) (setq *wy* v))
        ((= a #xFF4B) (setq *wx* v))
        ((= a #xFF50) (when (/= v 0) (setq *boot-on* 0)))
        (t (io-write-more a v)))
  nil)

;; the Color's registers ($FF4C-$FF7F) answer here in its machine (src/sys/gbc); none on the Game Boy
(declaim (notinline io-read-more io-write-more))
(defun io-read-more (a) (declare (type u16 a) (ignore a)) #xFF)
(defun io-write-more (a v) (declare (type u16 a) (type u8 v) (ignore a v)) nil)

(defun dma-source-read (a)
  "what the OAM DMA reads at A: the memory itself, no blocking"
  (declare (type u16 a))
  (cond ((< a #x8000) (if (boot-mapped-p a) (mem-read 8 (+ +bootrom+ a)) (cart-read a)))
        ((< a #xA000) (mem-read 8 (+ +vram+ (* *vbk* #x2000) (- a #x8000))))
        ((< a #xC000) (cart-read a))
        ((< a #xE000) (mem-read 8 (wram-at a)))
        (t #xFF)))

(defun gb-read8 (a)
  "a read of bus address A, as the CPU's access sees it now"
  (declare (type u16 a))
  (cond ((and (= *dma-active* 1) (>= a #xFE00) (< a #xFF00)) #xFF)
        ((and (= *dma-active* 1) (dma-bus-p a)) *dma-byte*)
        ((< a #x8000) (if (boot-mapped-p a) (mem-read 8 (+ +bootrom+ a)) (cart-read a)))
        ((< a #xA000) (if (vram-blocked-p) #xFF (mem-read 8 (+ +vram+ (* *vbk* #x2000) (- a #x8000)))))
        ((< a #xC000) (cart-read a))
        ((< a #xE000) (mem-read 8 (wram-at a)))
        ((< a #xFE00) (mem-read 8 (wram-at (- a #x2000))))
        ((< a #xFEA0) (if (oam-blocked-p) #xFF (mem-read 8 (+ +oam+ (- a #xFE00)))))
        ((< a #xFF00) (if (oam-blocked-p) #xFF 0))
        ((< a #xFF80) (io-read a))
        ((< a #xFFFF) (mem-read 8 (+ +hram+ (- a #xFF80))))
        (t *ie*)))

(defun gb-write8 (a v)
  "a write of V at bus address A, as the CPU's access does it now"
  (declare (type u16 a) (type u8 v))
  (cond ((and (= *dma-active* 1) (or (and (>= a #xFE00) (< a #xFF00)) (dma-bus-p a))) nil)
        ((< a #x8000) (cart-write a v))
        ((< a #xA000) (unless (vram-blocked-p) (mem-write 8 (+ +vram+ (* *vbk* #x2000) (- a #x8000)) v)))
        ((< a #xC000) (cart-write a v))
        ((< a #xE000) (mem-write 8 (wram-at a) v))
        ((< a #xFE00) (mem-write 8 (wram-at (- a #x2000)) v))
        ((< a #xFEA0) (unless (oam-blocked-p) (mem-write 8 (+ +oam+ (- a #xFE00)) v)))
        ((< a #xFF00) nil)
        ((< a #xFF80) (io-write a v))
        ((< a #xFFFF) (mem-write 8 (+ +hram+ (- a #xFF80)) v))
        (t (setq *ie* v)))
  nil)

(defun gb-peek8 (a)
  "the byte at A with no M-cycle and no effect (the debugger's, the instruction read-ahead's)"
  (declare (type u16 a))
  (cond ((< a #xFE00) (dma-source-read (if (>= a #xE000) (- a #x2000) a)))
        ((< a #xFEA0) (mem-read 8 (+ +oam+ (- a #xFE00))))
        ((< a #xFF00) 0)
        ((< a #xFF80) #xFF)
        ((< a #xFFFF) (mem-read 8 (+ +hram+ (- a #xFF80))))
        (t *ie*)))

(defun gb-bus-read8 (a)
  "the CPU's read M-cycle: the access, then the devices"
  (declare (type u16 a))
  (let ((v (gb-read8 a)))
    (declare (type u8 v))
    (gb-mcycle)
    v))

(defun gb-bus-write8 (a v)
  "the CPU's write M-cycle: the access, then the devices"
  (declare (type u16 a) (type u8 v))
  (gb-write8 a v)
  (gb-mcycle)
  nil)

(defun gb-bus-idle ()
  "an M-cycle with no access (the CPU's internal ones)"
  (gb-mcycle)
  nil)
