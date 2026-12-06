;;;; sound.lisp - the HLE ARM7's sound driver (PXI service 7): its command lists, its alarms, its tick, what it reports in the shared block.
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
;;;; the library waits on. The commands: the sequences (0 play, 1 stop, 2
;;;; prepare, 3 start, 4 pause, 6 and 7 a sequence's and its tracks' parameters, 9 the
;;;; tracks' channels: seq.lisp), 0Ah a variable of the shared block, 0Ch and
;;;; 0Dh start and stop channels, captures and alarms, 0Eh-10h a channel's
;;;; setup (wave, square, noise), 11h a capture's, 12h an alarm's, 14h-19h
;;;; the channels' volume and pan, the surround, the master volume and pan,
;;;; the mixer's outputs, 1Ah-1Bh the channels the game locks, 1Dh the shared
;;;; block, 1Eh-20h the memory a game frees. An alarm due is answered over
;;;; the FIFO (7 | (number | parameter << 8) << 6) and set again by its
;;;; repeat, in units of 64 bus cycles. Each tick: the channels set up on the
;;;; hardware, the lists run, the sequences ticked, the channels' envelopes,
;;;; and which channels (+08h) and captures (+0Ah) play reported.
;;;;
;;;; SDK 2.0's early sound library numbers its commands another way (melonDS's
;;;; table cmd_trans_early), and its later builds three numbers short from 2
;;;; on: the program's SDK version (card.lisp) says which, as [SCARLETNX-NDS]
;;;; reads it. Its last builds, from step 7532h, are two numbers short from 2
;;;; on: the trace shows the shared block's command as 1Bh there (Castlevania
;;;; DoS and Advance Wars DS at 7532h, Meteos at 7533h) and as 1Ah up to 7531h
;;;; (Kirby Canvas Curse; WarioWare Touched! at 4EEBh) *(unverified: no
;;;; reference has this split; a library build between 7531h and 7532h may lie
;;;; elsewhere)*. Without it such a game never learns the shared block, counts
;;;; no list, and hangs once its eight lists are in flight.

(in-package :sys.nds)

(declaim (type (simple-array u32 (64)) *snd-queue*) (type (simple-array u64 (8)) *alarm-due*)
         (type (simple-array u32 (8)) *alarm-delay* *alarm-repeat*) (type (simple-array u8 (8)) *alarm-param* *alarm-on*)
         (type u32 *snd-queued*) (type u64 *snd-lists* *snd-commands* *snd-unknown*))
(defparameter *snd-queue* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *snd-queued* 0)
(defparameter *alarm-due* (make-array 8 :element-type 'u64 :initial-element +ev-never+))
(defparameter *alarm-delay* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *alarm-repeat* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *alarm-param* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *alarm-on* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *snd-lists* 0)
(defparameter *snd-commands* 0)
(defparameter *snd-unknown* 0)

(defconstant +snd-tick+ 174592)

(defun alarm-set (n at)
  (declare (type u32 n) (type u64 at))
  (setf (aref *alarm-due* (logand n 7)) at)
  (let ((first +ev-never+))
    (declare (type u64 first))
    (dotimes (i 8) (when (< (aref *alarm-due* i) first) (setq first (aref *alarm-due* i))))
    (board-schedule +ev-arm7-alarm+ first))
  nil)

(defun early-command (cmd)
  "the early library's number CMD as the regular one's (melonDS's cmd_trans_early), FFFFFFFFh past its table"
  (declare (type u32 cmd))
  (cond ((>= cmd 30) #xFFFFFFFF)
        ((< cmd 2) cmd)
        ((= cmd 2) 4)
        ((<= cmd 20) (+ cmd 3))
        (t (case cmd (21 #x19) (22 #x1A) (23 #x1B) (24 #x1C) (25 #x1D) (26 #x21) (27 #x1E) (28 #x1F) (t #x20)))))

(defun report-hardware ()
  (unless (= *snd-shared* 0)
    (let ((chans 0) (caps 0))
      (declare (type u32 chans caps))
      (dotimes (i 16) (when (channel-playing-p i) (setq chans (logior chans (ash 1 i)))))
      (when (logbitp 7 (spu-read 8 #x04000508)) (setq caps 1))
      (when (logbitp 7 (spu-read 8 #x04000509)) (setq caps (logior caps 2)))
      (snd-wr16 (+ *snd-shared* 8) chans)
      (snd-wr16 (+ *snd-shared* #xA) caps)))
  nil)

(defun snd-say-unknown (cmd)
  (declare (type u32 cmd))
  (setq *snd-unknown* (+ *snd-unknown* 1))
  (when (once 52) (say 1 "arm7 sound: command " (hex cmd 2) " is not described: skipped (counted)"))
  nil)

(defun seq-data (sq)
  "the note data sequence SQ reads (its first track's), 0 when none"
  (declare (type u32 sq))
  (let ((tr (seq-track sq 0))) (declare (type s32 tr)) (if (< tr 0) 0 (aref *t-notebuf* tr))))

(defun snd-command (cmd a0 a1 a2 a3)
  (declare (type u32 cmd a0 a1 a2 a3))
  (setq *snd-commands* (+ *snd-commands* 1))
  (cond ((or (and (<= cmd 9) (>= (logand a0 #xFFFFFF) 16)) (and (= cmd #xE) (>= (logand a0 #xFFFF) 16))
             (and (or (= cmd #xF) (= cmd #x10)) (>= a0 16)) (and (= cmd #x12) (>= a0 8)))
         (when (once 55) (say 1 "arm7 sound: command " (hex cmd 2) " names no sequence, channel or alarm: skipped")))
        (t
         (case cmd
           (0 (prepare-sequence a0 a1 a2 a3) (setf (aref *q-flags* a0) (logior (aref *q-flags* a0) 2)))
           (1 (when (logbitp 0 (aref *q-flags* a0))
                (finish-sequence a0)
                (unless (= *snd-shared* 0)
                  (snd-wr32 (+ *snd-shared* 4) (logand (snd-rd32 (+ *snd-shared* 4)) (lognot (ash 1 a0)))))))
           (2 (prepare-sequence a0 a1 a2 a3))
           (3 (setf (aref *q-flags* a0) (logior (aref *q-flags* a0) 2)))
           ;; 4: sequence A0 paused (A1 1) or going on (0): its tracks' notes end, its ticks stop *(unverified)*
           (4 (if (= (logand a1 1) 1)
                  (progn (setf (aref *q-flags* a0) (logior (aref *q-flags* a0) 4))
                         (dotimes (i 16)
                           (let ((tr (seq-track a0 i)))
                             (declare (type s32 tr))
                             (when (>= tr 0) (finish-track tr a0 -1)))))
                  (setf (aref *q-flags* a0) (logand (aref *q-flags* a0) (lognot 4)))))
           (6 (case (logior (ash a3 8) a1)
                (#x104 (setf (aref *q-pan* a0) (u8! a2)))
                (#x105 (setf (aref *q-vol* a0) (u8! a2)))
                (#x206 (setf (aref *q-unk06* a0) (s16! a2)))
                (#x218 (setf (aref *q-tempo* a0) (u16! a2)))
                (#x21A (setf (aref *q-unk1a* a0) (u16! a2)))
                (#x21C (setf (aref *q-tick* a0) (u16! a2)))
                (t (snd-say-unknown cmd))))
           (7 (let ((sq (logand a0 #xFFFFFF)) (key (logior (ash (ash a0 -24) 8) a2)))
                (declare (type u32 sq key))
                (dotimes (i 16)
                  (when (logbitp i a1)
                    (let ((tr (seq-track sq i)))
                      (declare (type s32 tr))
                      (when (>= tr 0)
                        (case key
                          (#x104 (setf (aref *t-vol* tr) (u8! a3)))
                          (#x105 (setf (aref *t-expr* tr) (u8! a3)))
                          (#x106 (setf (aref *t-bend* tr) (s8! a3)))
                          (#x107 (setf (aref *t-bendrange* tr) (u8! a3)))
                          (#x108 (setf (aref *t-pan* tr) (s8! a3)))
                          (#x109 (setf (aref *t-unk09* tr) (s8! a3)))
                          (#x20A (setf (aref *t-unk0a* tr) (s16! a3)))
                          (#x20C (setf (aref *t-freq* tr) (s16! a3)))
                          (t (snd-say-unknown cmd)))))))))
           (9 (dotimes (i 16)
                (when (logbitp i a1)
                  (let ((tr (seq-track a0 i)))
                    (declare (type s32 tr))
                    (when (>= tr 0)
                      (setf (aref *t-chanmask* tr) (u16! a2) (aref *t-flags* tr) (logior (aref *t-flags* tr) #x80)))))))
           (#xA (unless (= *snd-shared* 0) (snd-wr16 (wrap 32 (+ *snd-shared* (* a0 #x24) (* a1 2) #x20)) a2)))
           (#xC (dotimes (i 16)
                  (when (logbitp i a0) (spu-write 8 (chan-reg i 3) (logior (spu-read 8 (chan-reg i 3)) #x80))))
                (case (logand a1 3)
                  (3 (spu-write 16 #x04000508 (logior (spu-read 16 #x04000508) #x8080)))
                  (1 (spu-write 8 #x04000508 (logior (spu-read 8 #x04000508) #x80)))
                  (2 (spu-write 8 #x04000509 (logior (spu-read 8 #x04000509) #x80)))
                  (t nil))
                (dotimes (i 8)
                  (when (logbitp i a2)
                    (setf (aref *alarm-on* i) 1)
                    (let ((delay (if (/= (aref *alarm-repeat* i) 0) (aref *alarm-repeat* i) (aref *alarm-delay* i))))
                      (alarm-set i (+ *cycles* (* delay 64))))))
                (report-hardware))
           (#xD (dotimes (i 8)
                  (when (logbitp i a2) (setf (aref *alarm-on* i) 0) (alarm-set i +ev-never+)))
                (dotimes (i 16) (when (logbitp i a0) (stop-channel i (if (/= a3 0) 1 0))))
                (when (logbitp 0 a1) (spu-write 8 #x04000508 0))
                (when (logbitp 1 a1) (spu-write 8 #x04000509 0))
                (report-hardware))
           (#xE (setup-channel-wave (logand a0 #xFFFF) (logand a1 #x07FFFFFF) (ldb (byte 2 24) a3) (ldb (byte 2 26) a3)
                                    (logand a3 #xFFFF) (logand a2 #x3FFFFF) (ldb (byte 7 24) a2) (ldb (byte 2 22) a2)
                                    (ash a0 -16) (ldb (byte 7 16) a3)))
           (#xF (setup-channel-psg a0 a3 (logand a1 #x7F) (ldb (byte 2 8) a1) (ldb (byte 16 8) a2) (logand a2 #x7F)))
           (#x10 (setup-channel-noise a0 (logand a1 #x7F) (ldb (byte 2 8) a1) (ldb (byte 16 8) a2) (logand a2 #x7F)))
           (#x11 (let ((num (ldb (byte 1 31) a2))
                       (cnt (logior (ash (ldb (byte 1 30) a2) 3) (if (logbitp 29 a2) 0 4) (ash (ldb (byte 1 28) a2) 1)
                                    (ldb (byte 1 27) a2))))
                   (spu-write 8 (+ #x04000508 num) cnt)
                   (spu-write 32 (+ #x04000510 (* num 8)) a0)
                   (spu-write 16 (+ #x04000514 (* num 8)) (logand a1 #xFFFF))))
           (#x12 (let ((n (logand a0 7)))
                   (setf (aref *alarm-delay* n) a1 (aref *alarm-repeat* n) a2 (aref *alarm-param* n) (logand a3 #xFF)
                         (aref *alarm-on* n) 0)))
           (#x14 (dotimes (i 16) (when (logbitp i a0) (set-channel-volume i (sext 32 a1) a2))))
           (#x15 (dotimes (i 16) (when (logbitp i a0) (set-channel-pan i (sext 32 a1)))))
           (#x16 (setq *surround-decay* (sext 32 a0))
                 (dotimes (i 16)
                   (unless (or (= i 1) (= i 3))
                     (spu-write 8 (chan-reg i 0)
                                (u8! (surround-volume (aref *chan-volume* i) (spu-read 8 (chan-reg i 2))))))))
           (#x17 (spu-write 8 #x04000500 (logand a0 #xFF)))
           (#x18 (setq *master-pan* (sext 32 a0))
                 (dotimes (i 16)
                   (spu-write 8 (chan-reg i 2) (if (>= *master-pan* 0) (u8! *master-pan*) (aref *chan-pan* i)))))
           (#x19 (spu-write 8 #x04000501 (logior (logand (spu-read 8 #x04000501) #x80) (logand a0 3) (ash (logand a1 3) 2)
                                                 (ash (logand a2 1) 4) (ash (logand a3 1) 5))))
           ;; 1Ah and 1Bh: the channels of mask A0 locked for the game's own use, and unlocked (the SDK's
           ;; SND_LockChannel and SND_UnlockChannel *(unverified)*: neither melonDS nor [SCARLETNX-NDS]
           ;; describes them; the three games tried lock 0Ah, the channels 1 and 3 the captures use): a
           ;; sequence's note on a channel locked ends, and the sequences take no locked channel
           (#x1A (setq *snd-locked* (logand (logior *snd-locked* a0) #xFFFF))
                 (dotimes (i 16)
                   (when (and (logbitp i a0) (logbitp 0 (aref *c-flags* i)))
                     (stop-channel i 0)
                     (channel-gone i))))
           (#x1B (setq *snd-locked* (logand *snd-locked* (lognot a0))))
           (#x1D (setq *snd-shared* a0))
           ;; 1Eh-20h: the game frees the memory from A0 to A1 that held a sequence's data, a bank, waves:
           ;; the sequences that read it end, the channels that play from it stop *(unverified)*: the
           ;; bounds are melonDS's reading of 20h; the games send each before their next sequence
           ((#x1E #x1F)
            (dotimes (i 16)
              (when (logbitp 0 (aref *q-flags* i))
                (let ((at (if (= cmd #x1F) (aref *q-sbnk* i) (seq-data i))))
                  (declare (type u32 at))
                  (when (and (>= at a0) (< at a1)) (finish-sequence i))))))
           (#x20 (dotimes (i 16)
                   (when (and (logbitp 0 (aref *c-flags* i)) (= (aref *c-type* i) 0)
                              (>= (aref *c-addr* i) a0) (< (aref *c-addr* i) a1))
                     (stop-channel i 0)
                     (channel-gone i))))
           (t (snd-say-unknown cmd)))))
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
                     do (let ((next (snd-rd32 list)) (cmd (snd-rd32 (+ list 4))))
                          (declare (type u32 next cmd))
                          (case *snd-version*
                            (1 (setq cmd (early-command cmd)))
                            (2 (when (>= cmd 2) (setq cmd (+ cmd 3))))
                            (3 (when (>= cmd 2) (setq cmd (+ cmd 2))))
                            (t nil))
                          (say 2 "arm7 sound: command " (hex cmd 2) " " (hex (snd-rd32 (+ list 8)) 8) " "
                               (hex (snd-rd32 (+ list 12)) 8) " " (hex (snd-rd32 (+ list 16)) 8) " "
                               (hex (snd-rd32 (+ list 20)) 8))
                          (snd-command cmd (snd-rd32 (+ list 8)) (snd-rd32 (+ list 12)) (snd-rd32 (+ list 16))
                                       (snd-rd32 (+ list 20)))
                          (setq list next n (+ n 1))))
               (unless (= *snd-shared* 0) (snd-wr32 *snd-shared* (wrap 32 (+ (snd-rd32 *snd-shared*) 1)))))
             (setq qi (+ qi 1)))
    (setq *snd-queued* 0))
  nil)

(defun snd-process (update)
  "the driver's turn: UPDATE 1 at its tick (the sequences and envelopes step), 0 when the game asks now"
  (declare (type u8 update))
  (update-hardware-channels)
  (snd-process-commands)
  (process-sequences update)
  (update-channels update)
  (report-hardware)
  (snd-counter-next)
  nil)

(defun sound-request (data)
  "a word of service 7: a command list's address, or 0 to run those sent"
  (declare (type u32 data))
  (cond ((= data 0) (snd-process 0))
        ((and (>= data #x02000000) (< *snd-queued* 64))
         (setf (aref *snd-queue* *snd-queued*) data)
         (setq *snd-queued* (+ *snd-queued* 1))))
  nil)

(defun arm7-tick ()
  (board-schedule +ev-arm7-tick+ (+ *cycles* +snd-tick+))
  (snd-process 1)
  (spu-run)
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
  (snd-state-reset)
  (setq *snd-locked* 0)
  (setq *snd-queued* 0 *snd-lists* 0 *snd-commands* 0 *snd-unknown* 0)
  (dotimes (i 8)
    (setf (aref *alarm-due* i) +ev-never+ (aref *alarm-delay* i) 0 (aref *alarm-repeat* i) 0 (aref *alarm-param* i) 0
          (aref *alarm-on* i) 0))
  (board-schedule +ev-arm7-alarm+ +ev-never+)
  (setq *snd-version* (if (and (/= *sdk-version* 0) (<= (ash *sdk-version* -16) #x0200))
                          (let ((step (logand *sdk-version* #xFFFF)))
                            (cond ((< step #x4000) 1) ((< step #x7532) 2) (t 3)))
                          0))
  (dotimes (i 16) (setf (aref *c-flags* i) 0))
  (spu-write 16 #x04000500 #x807F)
  (board-schedule +ev-arm7-tick+ (+ *cycles* +snd-tick+))
  nil)

(defun sound-say-summary ()
  (let ((on 0))
    (declare (type u32 on))
    (dotimes (i 16) (when (logbitp 0 (aref *q-flags* i)) (setq on (+ on 1))))
    (say 1 "arm7 sound: lists " (udec *snd-lists*) ", commands " (udec *snd-commands*) " (not described: "
         (udec *snd-unknown*) "), library version " (udec *snd-version*) ", sequences playing " (udec on)
         "; mixed samples " (udec *spu-samples*)))
  nil)
