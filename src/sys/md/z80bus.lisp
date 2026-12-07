;;;; z80bus.lisp - the Mega Drive's Z80 sound CPU: its memory map, bank register, VBlank IRQ and catch-up.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GENSOFT] "Z80", [PLUTIEDEV] "Z80": the Z80 runs at a fifteenth of the
;;;; master clock (3.579545 MHz NTSC, 3.546895 MHz PAL). Its 16-bit space:
;;;;
;;;;   0000h-3FFFh  8 KiB Z80 RAM at +ZRAM+ (mirrored at 2000h-3FFFh)
;;;;   4000h-5FFFh  YM2612 ports (ym.lisp)
;;;;   6000h-60FFh  9-bit serial bank register: each write shifts right and
;;;;                loads bit 0 into bit 8, selecting bits 23-15 of the
;;;;                68000 space in 8000h-FFFFh
;;;;   7F11h-7F17h  SN76489 PSG (odd bytes)
;;;;   8000h-FFFFh  32 KiB window into the 68000's space (ROM/RAM)
;;;;
;;;; The VDP asserts the Z80's INT line at VBlank's start for one scanline
;;;; (vdp.lisp). When the 68000 holds reset or requests the bus, the Z80 does
;;;; not run and its clock tracks *NOW*.

(in-package :sys.md)

(defconstant +z80-clocks+ 15)           ; master clocks per Z80 T-state

(declaim (type z80 *z80*))
(defvar *z80* (make-z80))

(declaim (type u64 *z80-master* *z80-insns*) (type u16 *z80-bank*))
(defparameter *z80-master* 0)           ; master clock Z80 has caught up to
(defparameter *z80-insns* 0)            ; Z80 instructions executed
(defparameter *z80-bank* 0)             ; 9-bit 68000 bank register (A23..A15)

(defun z80-bank-write (v)
  (declare (type u8 v))
  (setq *z80-bank* (logior (ash *z80-bank* -1) (ash (logand v 1) 8)))
  nil)

(defun z80-running-p ()
  (and (= *z80-reset* 0) (= *z80-busreq* 0)))

(defun z80-catch-up ()
  "run the Z80 up to *NOW* while it is out of reset and owns its bus"
  (if (not (z80-running-p))
      (setq *z80-master* *now*)
      (let ((cpu *z80*) (target *now*))
        (declare (type z80 cpu) (type u64 target))
        (loop while (< *z80-master* target) do
          (setq *now* *z80-master*)
          (let ((before (z80-cycles cpu)))
            (declare (type u64 before))
            (z80-step cpu)
            (setq *z80-insns* (wrap 64 (+ *z80-insns* 1))
                  *z80-master* (+ *z80-master* (* (- (z80-cycles cpu) before) +z80-clocks+)))))
        (setq *now* target)))
  nil)

(defun z80-power-on ()
  (z80-reset *z80*)
  (setq *z80-master* 0 *z80-insns* 0 *z80-bank* 0)
  nil)

;;; ---- Z80 bus functions (redefining src/isa/z80/bus.lisp) ------------------------------------------

(defun z80-bus-read8 (a)
  (declare (type u32 a))
  (let ((z (logand a #xFFFF)))
    (declare (type u32 z))
    (cond ((< z #x4000) (mem-read 8 (+ +zram+ (logand z #x1FFF))))
          ((< z #x6000) (ym-read z))
          ((>= z #x8000)
           (let ((m68 (logior (ash *z80-bank* 15) (logand z #x7FFF))))
             (declare (type u32 m68))
             ;; Z80 cannot access its own window in 68000 space
             (if (and (>= m68 #xA00000) (< m68 #xA10000)) #xFF (md-read8 m68))))
          (t #xFF))))

(defun z80-bus-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (let ((z (logand a #xFFFF)))
    (declare (type u32 z))
    (cond ((< z #x4000) (mem-write 8 (+ +zram+ (logand z #x1FFF)) v))
          ((< z #x6000) (ym-write z v))
          ((< z #x6100) (z80-bank-write v))
          ((and (>= z #x7F00) (< z #x8000) (= (logand z #x19) #x11)) (psg-write v))
          ((>= z #x8000)
           (let ((m68 (logior (ash *z80-bank* 15) (logand z #x7FFF))))
             (declare (type u32 m68))
             (unless (and (>= m68 #xA00000) (< m68 #xA10000))
               (md-write8 m68 v))))
          (t nil)))
  nil)

(defun z80-io-read8 (port)
  (declare (type u32 port) (ignore port))
  #xFF)

(defun z80-io-write8 (port v)
  (declare (type u32 port) (type u8 v) (ignore port v))
  nil)
