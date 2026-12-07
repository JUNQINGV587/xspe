;;;; bus.lisp - the GBSM83's machine: its bus, its interrupt lines and STOP, defined again over the Game Boy's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The functions of src/isa/gbsm83/bus.lisp, the Game Boy's: each access is one
;;;; M-cycle, the devices moved after it (mem.lisp's GB-BUS-READ8, -WRITE8,
;;;; -IDLE); the interrupt requests are IE and IF's low five bits; taking one
;;;; clears its IF bit [PANDOCS "Interrupts"].
;;;;
;;;; STOP [PANDOCS "Reducing Power Consumption", "Timer and Divider Registers"]:
;;;; DIV is reset, and the CPU stays halted until a button is pressed (the
;;;; joypad's lines low); the Color's speed switch, when KEY1 asks for it, is its
;;;; machine's (src/sys/gbc). Here STOP halts the CPU with DIV cleared until a
;;;; selected button line is low, looked at once a frame with the pad (loop.lisp);
;;;; the devices go on meanwhile (the low power mode's stopped clocks are not
;;;; described).

(in-package :sys.gb)

(declaim (type gbsm83 *cpu*) (type u8 *stopped*))
(defvar *cpu* (make-gbsm83))
(defparameter *stopped* 0)              ; 1: STOP ran; a button wakes the CPU

(defun gbsm83-bus-read8 (a)
  (declare (type u32 a))
  (gb-bus-read8 (logand a #xFFFF)))

(defun gbsm83-bus-write8 (a v)
  (declare (type u32 a) (type (unsigned-byte 8) v))
  (gb-bus-write8 (logand a #xFFFF) v)
  nil)

(defun gbsm83-bus-idle ()
  (gb-bus-idle)
  nil)

(defun gbsm83-irq-pending ()
  (logand *ie* *if* #x1F))

(defun gbsm83-irq-ack (n)
  (declare (type (unsigned-byte 3) n))
  (setq *if* (logand *if* (lognot (ash 1 n)) #x1F))
  nil)

(defun gbsm83-stop (cpu)
  (declare (type gbsm83 cpu))
  (gb-stop-insn cpu)
  nil)

;; the Color's speed switch answers here in its machine (src/sys/gbc)
(declaim (notinline gb-stop-insn))
(defun gb-stop-insn (cpu)
  "STOP on the Game Boy: DIV cleared, the CPU halted until a button's press"
  (declare (type gbsm83 cpu))
  (div-write)
  (setf (gbsm83-halt cpu) 1)
  (setq *stopped* 1)
  nil)

(defun gb-cpu-start (checksum)
  "the CPU where the boot ROM leaves it, at $0100 [PANDOCS \"Power-Up Sequence\"]: on the Game Boy A $01, F Z
   set and H and C set when the header's checksum CHECKSUM is not 0, BC $0013, DE $00D8, HL $014D; on the Color
   in its own mode A $11, F $80, BC $0000, DE $FF56, HL $000D, in the Game Boy's DE $0008, HL $007C; SP $FFFE"
  (declare (type u8 checksum))
  (let ((c *cpu*))
    (gbsm83-reset c #x0100)
    (if (= +gb-color+ 1)
        (setf (gbsm83-a c) #x11 (gbsm83-f c) #x80 (gbsm83-b c) #x00 (gbsm83-c c) #x00
              (gbsm83-d c) (if (= *cgb* 1) #xFF #x00) (gbsm83-e c) (if (= *cgb* 1) #x56 #x08)
              (gbsm83-h c) #x00 (gbsm83-l c) (if (= *cgb* 1) #x0D #x7C) (gbsm83-sp c) #xFFFE)
        (setf (gbsm83-a c) #x01 (gbsm83-f c) (if (= checksum 0) #x80 #xB0) (gbsm83-b c) #x00 (gbsm83-c c) #x13
              (gbsm83-d c) #x00 (gbsm83-e c) #xD8 (gbsm83-h c) #x01 (gbsm83-l c) #x4D (gbsm83-sp c) #xFFFE)))
  nil)
