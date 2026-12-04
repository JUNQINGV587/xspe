;;;; sound.lisp - the HLE ARM7's sound driver (PXI service 7): its command lists, its alarms, what it reports in the shared block; the sequence player and the channels not yet.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2016-2022 melonDS team
;;;; Copyright 2026 the ScarletNX contributors
;;;;
;;;; The protocol of [SCARLETNX-NDS] src/nds/hle/sound.c (melonDS's
;;;; HLE_Retail/Sound_Nitro.cpp of its melonHLE branch at b42e2f4,
;;;; GPL-3.0-or-later). The game's sound library sends the address of a
;;;; command list (a word of main memory, 02000000h on) and then 0 ("now");
;;;; the driver runs every list sent so far, now and at each of its ticks
;;;; (every 174592 bus cycles, 5.2 ms). A command is 24 bytes: the next
;;;; command's address (0 ends the list), its number, four arguments; at a
;;;; list's end the driver counts it in the shared block's first word, which
;;;; the library waits on. Command 1Dh names the shared block; 0Ah writes a
;;;; halfword of it; 12h sets an alarm (its delay, its repeat, its
;;;; parameter), 0Ch starts the alarms of a mask and 0Dh stops them: an alarm
;;;; due is answered over the FIFO (7 | (number | parameter << 8) << 6) and
;;;; set again by its repeat, in units of 64 bus cycles. Each tick the driver
;;;; reports which sequences (+04h), channels (+08h) and captures (+0Ah) play.
;;;;
;;;; SDK 2.0's early sound library numbers its commands another way (the
;;;; table of melonDS's cmd_trans_early), and its later builds three numbers
;;;; short from 2 on: the program's SDK version (card.lisp) says which, as
;;;; [SCARLETNX-NDS] reads it.
;;;;
;;;; Not described yet (said once each, counted): the sequence player
;;;; (commands 0-9: the sequences, their tracks and their channels, which
;;;; therefore report as not playing), the channels' and captures' setup and
;;;; their parameters (0Eh-11h, 14h-19h), the sound hardware itself (the
;;;; registers at 04000400h; the ARM9 cannot reach them) and its output.

(in-package :sys.nds)

(declaim (type (simple-array u32 (64)) *snd-queue*) (type (simple-array u64 (8)) *alarm-due*)
         (type (simple-array u32 (8)) *alarm-delay* *alarm-repeat*) (type (simple-array u8 (8)) *alarm-param* *alarm-on*)
         (type u32 *snd-queued* *snd-shared* *snd-counter*) (type u8 *snd-version*)
         (type u64 *snd-lists* *snd-commands* *snd-gap*))
(defparameter *snd-queue* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *snd-queued* 0)
(defparameter *snd-shared* 0)
(defparameter *snd-counter* 0)
(defparameter *snd-version* 0)           ; 0 regular, 1 early (SM64DS's), 2 three short
(defparameter *alarm-due* (make-array 8 :element-type 'u64 :initial-element +ev-never+))
(defparameter *alarm-delay* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *alarm-repeat* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *alarm-param* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *alarm-on* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *snd-lists* 0)
(defparameter *snd-commands* 0)
(defparameter *snd-gap* 0)               ; commands of the parts not described yet

(defconstant +snd-tick+ 174592)

(defun alarm-set (n at)
  (declare (type u32 n) (type u64 at))
  (setf (aref *alarm-due* (logand n 7)) at)
  (let ((first +ev-never+))
    (declare (type u64 first))
    (dotimes (i 8) (when (< (aref *alarm-due* i) first) (setq first (aref *alarm-due* i))))
    (nds-schedule +ev-arm7-alarm+ first))
  nil)

(defun early-command (cmd)
  "the early library's number CMD as the regular one's (melonDS's cmd_trans_early), FFFFFFFFh past its table"
  (declare (type u32 cmd))
  (if (>= cmd 30)
      #xFFFFFFFF
      (case cmd
        ((0 1) cmd) (2 4) (3 6) (21 #x19) (22 #x1A) (23 #x1B) (24 #x1C) (25 #x1D) (26 #x21) (27 #x1E) (28 #x1F) (29 #x20)
        (t (+ cmd 4)))))

(defun snd-gap-say (cmd)
  (declare (type u32 cmd))
  (setq *snd-gap* (+ *snd-gap* 1))
  (if (<= cmd 9)
      (when (once 50) (say 0 "arm7 sound: the sequence player is not described yet: sequences play silent and end at once"))
      (when (once 51) (say 0 "arm7 sound: the channels, captures and the sound hardware are not described yet: no sound")))
  nil)

(defun snd-command (cmd a0 a1 a2 a3)
  (declare (type u32 cmd a0 a1 a2 a3) (ignorable a3))
  (setq *snd-commands* (+ *snd-commands* 1))
  (cond ((or (and (<= cmd 9) (>= (logand a0 #xFFFFFF) 16)) (and (= cmd #xE) (>= (logand a0 #xFFFF) 16))
             (and (or (= cmd #xF) (= cmd #x10)) (>= a0 16)) (and (= cmd #x12) (>= a0 8)))
         (when (once 52) (say 1 "arm7 sound: command " (hex cmd 2) " names no sequence, channel or alarm")))
        ((= cmd 1)
         (snd-gap-say cmd)
         (unless (= *snd-shared* 0)
           (dma-write 32 (+ *snd-shared* 4) (logand (dma-read 32 (+ *snd-shared* 4)) (lognot (ash 1 a0))))))
        ((<= cmd 9) (snd-gap-say cmd))
        ((= cmd #xA)
         (unless (= *snd-shared* 0)
           (dma-write 16 (wrap 32 (+ *snd-shared* (* a0 #x24) (* a1 2) #x20)) (logand a2 #xFFFF))))
        ((= cmd #xC)
         (unless (= a0 0) (snd-gap-say cmd))
         (dotimes (i 8)
           (when (logbitp i a2)
             (setf (aref *alarm-on* i) 1)
             (let ((delay (if (/= (aref *alarm-repeat* i) 0) (aref *alarm-repeat* i) (aref *alarm-delay* i))))
               (alarm-set i (+ *cycles* (* delay 64)))))))
        ((= cmd #xD)
         (dotimes (i 8)
           (when (logbitp i a2) (setf (aref *alarm-on* i) 0) (alarm-set i +ev-never+))))
        ((= cmd #x12)
         (let ((n (logand a0 7)))
           (setf (aref *alarm-delay* n) a1 (aref *alarm-repeat* n) a2 (aref *alarm-param* n) (logand a3 #xFF)
                 (aref *alarm-on* n) 0)))
        ((= cmd #x1D) (setq *snd-shared* a0))
        (t (snd-gap-say cmd)))
  nil)

(defun snd-process-commands ()
  (let ((qi 0))
    (declare (type u32 qi))
    (loop while (< qi *snd-queued*)
          do (let ((list (aref *snd-queue* qi)) (n 0))
               (declare (type u32 list n))
               (setq *snd-lists* (+ *snd-lists* 1))
               ;; a list of more than 4096 commands is one that loops: it ends there
               (loop while (and (/= list 0) (< n 4096))
                     do (let ((next (dma-read 32 list)) (cmd (dma-read 32 (+ list 4))))
                          (declare (type u32 next cmd))
                          (case *snd-version*
                            (1 (setq cmd (early-command cmd)))
                            (2 (when (>= cmd 2) (setq cmd (+ cmd 3))))
                            (t nil))
                          (snd-command cmd (dma-read 32 (+ list 8)) (dma-read 32 (+ list 12)) (dma-read 32 (+ list 16))
                                       (dma-read 32 (+ list 20)))
                          (setq list next n (+ n 1))))
               (unless (= *snd-shared* 0) (dma-write 32 *snd-shared* (wrap 32 (+ (dma-read 32 *snd-shared*) 1)))))
             (setq qi (+ qi 1)))
    (setq *snd-queued* 0))
  nil)

(defun snd-process ()
  (snd-process-commands)
  (unless (= *snd-shared* 0)
    ;; no sequence, channel or capture plays (the player and the hardware not described yet)
    (dma-write 32 (+ *snd-shared* 4) 0)
    (dma-write 16 (+ *snd-shared* 8) 0)
    (dma-write 16 (+ *snd-shared* #xA) 0))
  (setq *snd-counter* (wrap 32 (+ (* *snd-counter* #x19660D) #x3C6EF35F)))
  nil)

(defun sound-request (data)
  "a word of service 7: a command list's address, or 0 to run those sent"
  (declare (type u32 data))
  (cond ((= data 0) (snd-process))
        ((and (>= data #x02000000) (< *snd-queued* 64))
         (setf (aref *snd-queue* *snd-queued*) data)
         (setq *snd-queued* (+ *snd-queued* 1))))
  nil)

(defun arm7-tick ()
  (nds-schedule +ev-arm7-tick+ (+ *cycles* +snd-tick+))
  (snd-process)
  nil)

(defun arm7-alarm ()
  (dotimes (i 8)
    (when (<= (aref *alarm-due* i) *cycles*)
      (if (= (aref *alarm-on* i) 0)
          (setf (aref *alarm-due* i) +ev-never+)
          (progn
            (pxi-reply +pxi-sound+ (logior i (ash (aref *alarm-param* i) 8)) 0)
            (if (= (aref *alarm-repeat* i) 0)
                (setf (aref *alarm-on* i) 0 (aref *alarm-due* i) +ev-never+)
                (setf (aref *alarm-due* i) (+ (aref *alarm-due* i) (* (aref *alarm-repeat* i) 64))))))))
  (alarm-set 0 (aref *alarm-due* 0))
  nil)

(defun sound-reset ()
  (setq *snd-queued* 0 *snd-shared* 0 *snd-counter* 0 *snd-lists* 0 *snd-commands* 0 *snd-gap* 0)
  (dotimes (i 8)
    (setf (aref *alarm-due* i) +ev-never+ (aref *alarm-delay* i) 0 (aref *alarm-repeat* i) 0 (aref *alarm-param* i) 0
          (aref *alarm-on* i) 0))
  (nds-schedule +ev-arm7-alarm+ +ev-never+)
  (setq *snd-version* (if (and (/= *sdk-version* 0) (<= (ash *sdk-version* -16) #x0200))
                          (if (< (logand *sdk-version* #xFFFF) #x4000) 1 2)
                          0))
  (nds-schedule +ev-arm7-tick+ (+ *cycles* +snd-tick+))
  nil)

(defun sound-say-summary ()
  (say 1 "arm7 sound: lists " (udec *snd-lists*) ", commands " (udec *snd-commands*) " (not described: "
       (udec *snd-gap*) "), library version " (udec *snd-version*))
  nil)
