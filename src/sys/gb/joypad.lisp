;;;; joypad.lisp - the Game Boy's buttons: JOYP's matrix and the joypad interrupt.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PANDOCS "Joypad Input", "Interrupt Sources" (INT $60)]. JOYP's bits 5 and 4
;;;; select the action buttons (A, B, Select, Start) and the d-pad (Right, Left,
;;;; Up, Down) onto its low nibble, a pressed button 0; neither selected reads $F.
;;;; Bits 7 and 6 read 1. The interrupt is requested when a bit of the low nibble
;;;; goes from 1 to 0, by a press or by a write that selects a held button.
;;;;
;;;; The host's pad (docs/run.md, "Window, pad and audio"), as the DS's: circle A,
;;;; cross B, select, start, the d-pad [src/sys/nds/io.lisp]. It is read once a
;;;; frame, at the frame's end (loop.lisp), as a program reads JOYP a few times a
;;;; frame.

(in-package :sys.gb)

(declaim (type u8 *pad* *joyp-sel* *joyp-low*))
(defparameter *pad* 0)                  ; pressed: bits 0-3 A B Select Start, 4-7 Right Left Up Down
(defparameter *joyp-sel* #x30)          ; JOYP's bits 5 and 4 as written
(defparameter *joyp-low* #x0F)          ; the low nibble the matrix gives now

(defun joyp-nibble ()
  "the low nibble the selected rows give: a pressed button 0"
  (let ((n 0))
    (declare (type u8 n))
    (unless (logbitp 5 *joyp-sel*) (setq n (logior n (logand *pad* #x0F))))
    (unless (logbitp 4 *joyp-sel*) (setq n (logior n (logand (ash *pad* -4) #x0F))))
    (logxor n #x0F)))

(defun joyp-update ()
  "the matrix again: a bit gone from 1 to 0 requests the interrupt"
  (let ((now (joyp-nibble)))
    (declare (type u8 now))
    (when (/= (logand *joyp-low* (lognot now)) 0)
      (irq-request +irq-joypad+))
    (setq *joyp-low* now))
  nil)

(defun joyp-read () (logior #xC0 *joyp-sel* *joyp-low*))

(defun joyp-write (v)
  (declare (type u8 v))
  (setq *joyp-sel* (logand v #x30))
  (joyp-update))

(defun pad-set (digital)
  "the host pad's digital bits (src/lib/hosts.lisp's layout) onto the eight buttons"
  (declare (type u32 digital))
  (setq *pad* (logior (if (logbitp 13 digital) 1 0)       ; circle: A
                      (if (logbitp 14 digital) 2 0)       ; cross: B
                      (if (logbitp 0 digital) 4 0)        ; select
                      (if (logbitp 3 digital) 8 0)        ; start
                      (if (logbitp 5 digital) #x10 0)     ; right
                      (if (logbitp 7 digital) #x20 0)     ; left
                      (if (logbitp 4 digital) #x40 0)     ; up
                      (if (logbitp 6 digital) #x80 0)))   ; down
  (joyp-update))
