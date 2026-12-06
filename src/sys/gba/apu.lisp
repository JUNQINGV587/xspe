;;;; apu.lisp - the sound: the Game Boy's four channels, the two DMA FIFOs, the mixer, out to the host.
;;;; SPDX-License-Identifier: GPL-3.0-or-later AND BSD-2-Clause
;;;; Copyright 2026 Mireille Meyer, Gloria Goertz
;;;;
;;;; A port of [NBA] Sources/HW/APU (APU.cc, PSG/*.cc, Registers.cc,
;;;; PSG/FIFO.hh; its BSD-2-Clause notice below), the registers 060h-0A7h
;;;; (GBATEK "GBA Sound Controller" *(unverified)*):
;;;;
;;;; - The PSG: two square channels (the first with its sweep), the wave
;;;;   channel (two banks of 32 4-bit samples; the bank not playing at
;;;;   090h-09Fh), the noise channel (a 15- or 7-bit LFSR). Each makes a
;;;;   new sample at its own interval (a square's 16 x (2048 - f) cycles, the
;;;;   wave's 8 x (2048 - f), the noise's (64 << s) x r, half for r 0),
;;;;   brought to the mixer's time when it samples them (PSG-CATCH-UP). The
;;;;   frame sequencer steps every 32768 cycles (512 Hz): the length counters
;;;;   at even steps, the sweep at 2 and 6, the envelopes at 7.
;;;; - The two FIFOs (seven words and a word being played), written at 0A0h
;;;;   and 0A4h: at an overflow of the timer SOUNDCNT_H names, the FIFO asks
;;;;   its DMA for more when it holds 3 words or fewer and plays its next
;;;;   byte (TIMER-FIFO).
;;;; - The mixer samples at 32768 << SOUNDBIAS's resolution Hz: the PSG's sum
;;;;   at its volume (25%, 50%, 100%) and each side's master volume, the
;;;;   FIFOs' latched samples at 50% or 100%, plus the bias, clamped to 0-3FFh
;;;;   and centred: 10 bits a side. SOUNDCNT_X's bit 7 off: silence, the
;;;;   registers but SOUNDCNT_X, SOUNDBIAS and wave RAM ignore writes.
;;;; - Out to the host's 48 kHz blocks (host-audio-block, as the DS's sound
;;;;   is): each mixed sample repeated as the rates' ratio says (the nearest).
;;;;
;;;; Not described: the console's analog filter, the sweep's second overflow
;;;; check at its start ([NBA]'s TODO), the BIOS's sound driver (bios/).
;;;;
;;;; NanoBoyAdvance's notice: Redistribution and use in source and binary
;;;; forms, with or without modification, are permitted provided that the
;;;; following conditions are met: 1. Redistributions of source code must
;;;; retain the above copyright notice, this list of conditions and the
;;;; following disclaimer. 2. Redistributions in binary form must reproduce
;;;; the above copyright notice, this list of conditions and the following
;;;; disclaimer in the documentation and/or other materials provided with the
;;;; distribution. THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND
;;;; CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT
;;;; NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
;;;; A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
;;;; HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
;;;; SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED
;;;; TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
;;;; PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
;;;; LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
;;;; NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
;;;; SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

(in-package :sys.gba)

;; host audio (src/lib/hosts.lisp): a block of 256 stereo frames, f32, to the platform's sink
(defhost host-audio-block ((port u32) (ea u32) (channels u32) (level u32)) nil nil)
(defhost host-audio-period ((counter u64)) nil nil)

(defconstant +seq-cycles+ 32768)         ; the frame sequencer's step: 512 Hz
(defconstant +ps-never+ #xFFFFFFFFFFFFFFFF)

(defmacro def4 (name type init) `(defparameter ,name (make-array 4 :element-type ',type :initial-element ,init)))

;; the four channels (0, 1 the squares, 2 the wave, 3 the noise): what IChannel, its length counter,
;; envelope and sweep hold
(declaim (type (simple-array u8 (4)) *ps-on* *ps-step* *len-on* *env-dir* *env-init* *env-div* *env-step* *env-vol*
               *env-active* *ps-dac* *ps-duty* *ps-phase*)
         (type (simple-array u16 (4)) *ps-len* *ps-freq*) (type (simple-array s32 (4)) *ps-sample*)
         (type (simple-array u64 (4)) *ps-next*))
(def4 *ps-on* u8 0)                      ; the channel enabled (IChannel's m_enabled)
(def4 *ps-step* u8 0)                    ; its frame sequencer's step, 0-7
(def4 *len-on* u8 0)
(def4 *ps-len* u16 0)
(def4 *env-dir* u8 0)                    ; 1 up
(def4 *env-init* u8 0)
(def4 *env-div* u8 0)
(def4 *env-step* u8 0)
(def4 *env-vol* u8 0)
(def4 *env-active* u8 0)
(def4 *ps-dac* u8 0)                     ; the squares' and the noise's: the envelope's top 5 bits not 0
(def4 *ps-duty* u8 0)
(def4 *ps-phase* u8 0)
(def4 *ps-freq* u16 0)                   ; the squares' (the sweep's current) and the wave's
(def4 *ps-sample* s32 0)
(def4 *ps-next* u64 +ps-never+)          ; the cycle of the channel's next sample

;; the sweep (channel 0)
(declaim (type u8 *sw-dir* *sw-div* *sw-shift* *sw-step* *sw-active*) (type u16 *sw-shadow*))
(defparameter *sw-dir* 0)                ; 1 down
(defparameter *sw-div* 0)
(defparameter *sw-shift* 0)
(defparameter *sw-step* 0)
(defparameter *sw-active* 0)
(defparameter *sw-shadow* 0)

;; the wave channel
(declaim (type u8 *wv-playing* *wv-force* *wv-volume* *wv-dim* *wv-bank*) (type (simple-array u8 (32)) *wv-ram*))
(defparameter *wv-playing* 0)
(defparameter *wv-force* 0)
(defparameter *wv-volume* 0)
(defparameter *wv-dim* 0)
(defparameter *wv-bank* 0)
(defparameter *wv-ram* (make-array 32 :element-type 'u8 :initial-element 0))   ; bank 0, then bank 1

;; the noise channel
(declaim (type u16 *nz-lfsr*) (type u8 *nz-ratio* *nz-shift* *nz-width*))
(defparameter *nz-lfsr* 0)
(defparameter *nz-ratio* 0)
(defparameter *nz-shift* 0)
(defparameter *nz-width* 0)

;; SOUNDCNT, SOUNDBIAS
(declaim (type u8 *snd-master* *psg-vol* *psg-left* *psg-right* *psg-enables* *dma-ctl* *dma-vols* *bias-res*)
         (type u16 *bias-level*))
(defparameter *snd-master* 0)            ; SOUNDCNT_X bit 7
(defparameter *psg-right* 0)             ; SOUNDCNT_L bits 0-2
(defparameter *psg-left* 0)              ; bits 4-6
(defparameter *psg-enables* 0)           ; bits 8-15: the channels right (0-3), left (4-7)
(defparameter *psg-vol* 0)               ; SOUNDCNT_H bits 0-1
(defparameter *dma-vols* 0)              ; bits 2-3
(defparameter *dma-ctl* 0)               ; bits 8-15 but the resets: A right, left, timer, B right, left, timer
(defparameter *bias-level* #x200)
(defparameter *bias-res* 0)

;; the FIFOs: seven words each, the word being played (its bytes left), the sample latched
(declaim (type (simple-array u32 (14)) *ff-data*) (type (simple-array u8 (2)) *ff-read* *ff-write* *ff-count* *ff-left*)
         (type (simple-array u32 (2)) *ff-word*) (type (simple-array s32 (2)) *ff-latch*))
(defparameter *ff-data* (make-array 14 :element-type 'u32 :initial-element 0))
(defparameter *ff-read* (make-array 2 :element-type 'u8 :initial-element 0))
(defparameter *ff-write* (make-array 2 :element-type 'u8 :initial-element 0))
(defparameter *ff-count* (make-array 2 :element-type 'u8 :initial-element 0))
(defparameter *ff-left* (make-array 2 :element-type 'u8 :initial-element 0))
(defparameter *ff-word* (make-array 2 :element-type 'u32 :initial-element 0))
(defparameter *ff-latch* (make-array 2 :element-type 's32 :initial-element 0))

;; the mixer's output: a block of 256 stereo frames in staging, the 16.16 frames each mixed sample is worth
(declaim (type u32 *snd-out-buf* *snd-out-n* *snd-acc*) (type u64 *snd-samples* *snd-periods*))
(defparameter *snd-out-buf* 0)
(defparameter *snd-out-n* 0)
(defparameter *snd-acc* 0)
(defparameter *snd-samples* 0)
(defparameter *snd-periods* 0)

(defmacro snd-interval () `(ash 512 (- *bias-res*)))

;;; ---- the channels' parts ------------------------------------------------------------------------------

(defun ps-interval (i)
  "the cycles between channel I's samples"
  (declare (type u8 i))
  (case i
    ((0 1) (* 16 (- 2048 (aref *ps-freq* i))))
    (2 (* 8 (- 2048 (aref *ps-freq* 2))))
    (t (let ((n (ash 64 *nz-shift*))) (declare (type u32 n)) (if (= *nz-ratio* 0) (ash n -1) (* n *nz-ratio*))))))

(defun env-tick (i)
  (declare (type u8 i))
  (if (= (aref *env-step* i) 1)
      (progn
        (setf (aref *env-step* i) (aref *env-div* i))
        (when (and (= (aref *env-active* i) 1) (/= (aref *env-div* i) 0))
          (if (= (aref *env-dir* i) 1)
              (if (/= (aref *env-vol* i) 15)
                  (setf (aref *env-vol* i) (+ (aref *env-vol* i) 1))
                  (setf (aref *env-active* i) 0))
              (if (/= (aref *env-vol* i) 0)
                  (setf (aref *env-vol* i) (- (aref *env-vol* i) 1))
                  (setf (aref *env-active* i) 0)))))
      (setf (aref *env-step* i) (logand (- (+ (aref *env-step* i) 8) 1) 7)))
  nil)

(defun len-tick (i)
  "channel I's length counter steps -> 0 when it ran out"
  (declare (type u8 i))
  (if (= (aref *len-on* i) 1)
      (progn (setf (aref *ps-len* i) (wrap 16 (- (aref *ps-len* i) 1))) (if (> (aref *ps-len* i) 0) 1 0))
      1))

(defun sweep-tick ()
  "the sweep steps -> 0 when the frequency would pass 2047"
  (if (= *sw-active* 0)
      1
      (progn
        (setq *sw-step* (wrap 8 (- *sw-step* 1)))
        (if (/= *sw-step* 0)
            1
            (let* ((offset (ash *sw-shadow* (- *sw-shift*)))
                   (new (if (= *sw-dir* 0) (+ *sw-shadow* offset) (- *sw-shadow* offset))))
              (declare (type u32 offset) (type s32 new))
              (setq *sw-step* *sw-div*)
              (cond ((>= new 2048) 0)
                    (t (when (/= *sw-shift* 0) (setq *sw-shadow* new) (setf (aref *ps-freq* 0) new)) 1)))))))

(defun ps-enabled-p (i)
  "channel I sounds (the wave channel's playing bit too)"
  (declare (type u8 i))
  (and (= (aref *ps-on* i) 1) (or (/= i 2) (= *wv-playing* 1))))

(defun ps-restart (i)
  "channel I started: its length (the default when 0), sweep, envelope, step"
  (declare (type u8 i))
  (when (= (aref *ps-len* i) 0) (setf (aref *ps-len* i) (if (= i 2) 256 64)))
  (when (= i 0)
    (setq *sw-shadow* (aref *ps-freq* 0) *sw-step* *sw-div*
          *sw-active* (if (or (/= *sw-shift* 0) (/= *sw-div* 0)) 1 0)))
  (unless (= i 2)
    (setf (aref *env-step* i) (aref *env-div* i) (aref *env-vol* i) (aref *env-init* i) (aref *env-active* i) 1))
  (setf (aref *ps-on* i) 1 (aref *ps-step* i) 0)
  nil)

(defun ps-generate (i)
  "channel I's next sample, at *PS-NEXT*; the one after scheduled, or none"
  (declare (type u8 i))
  (let ((at (aref *ps-next* i)))
    (declare (type u64 at))
    (case i
      ((0 1)
       (if (not (ps-enabled-p i))
           (setf (aref *ps-sample* i) 0 (aref *ps-next* i) +ps-never+)
           (let ((high (case (aref *ps-duty* i) (0 1) (1 2) (2 4) (t 6))))
             (declare (type u8 high))
             (setf (aref *ps-sample* i)
                   (if (= (aref *ps-dac* i) 1)
                       (sext 8 (wrap 8 (* (if (< (aref *ps-phase* i) high) 8 -8) (aref *env-vol* i))))
                       0)
                   (aref *ps-phase* i) (logand (+ (aref *ps-phase* i) 1) 7)
                   (aref *ps-next* i) (+ at (ps-interval i))))))
      (2
       (if (not (ps-enabled-p 2))
           (setf (aref *ps-sample* 2) 0 (aref *ps-next* 2) (if (= (aref *ps-on* 2) 1) (+ at (ps-interval 2)) +ps-never+))
           (let* ((byte (aref *wv-ram* (+ (* 16 *wv-bank*) (ash (aref *ps-phase* 2) -1))))
                  (s (if (= (logand (aref *ps-phase* 2) 1) 0) (ash byte -4) (logand byte 15))))
             (declare (type u8 byte s))
             (setf (aref *ps-sample* 2)
                   (sext 8 (wrap 8 (* (- s 8) 4 (if (= *wv-force* 1) 3 (case *wv-volume* (0 0) (1 4) (2 2) (t 1)))))))
             (setf (aref *ps-phase* 2) (+ (aref *ps-phase* 2) 1))
             (when (= (aref *ps-phase* 2) 32)
               (setf (aref *ps-phase* 2) 0)
               (when (= *wv-dim* 1) (setq *wv-bank* (logxor *wv-bank* 1))))
             (setf (aref *ps-next* 2) (+ at (ps-interval 2))))))
      (t
       (if (not (ps-enabled-p 3))
           (setf (aref *ps-sample* 3) 0 (aref *ps-next* 3) +ps-never+)
           (let ((carry (logand *nz-lfsr* 1)))
             (declare (type u16 carry))
             (setq *nz-lfsr* (ash *nz-lfsr* -1))
             (when (= carry 1) (setq *nz-lfsr* (logxor *nz-lfsr* (if (= *nz-width* 0) #x6000 #x60))))
             (setf (aref *ps-sample* 3)
                   (if (= (aref *ps-dac* 3) 1) (* (if (= carry 1) 8 -8) (aref *env-vol* 3)) 0)
                   (aref *ps-next* 3) (+ at (ps-interval 3))))))))
  nil)

(defun psg-catch-up (now)
  "every channel's samples up to cycle NOW"
  (declare (type u64 now))
  (dotimes (i 4)
    (loop while (<= (aref *ps-next* i) now) do (ps-generate i)))
  nil)

(defun ps-trigger (i)
  "channel I's start bit written (its DAC on): its samples from now if it was silent, its wave from the start"
  (declare (type u8 i))
  (unless (= (aref *ps-on* i) 1) (setf (aref *ps-next* i) (+ *cycles* (ps-interval i))))
  (setf (aref *ps-phase* i) 0)
  (when (and (= i 2) (= *wv-dim* 1)) (setq *wv-bank* 0))
  (when (= i 3) (setq *nz-lfsr* (if (= *nz-width* 0) #x4000 #x40)))
  (ps-restart i)
  nil)

(defun ps-reset (i)
  (declare (type u8 i))
  (setf (aref *ps-on* i) 0 (aref *ps-step* i) 0 (aref *len-on* i) 0 (aref *ps-len* i) 0 (aref *env-dir* i) 0
        (aref *env-init* i) 0 (aref *env-div* i) 0 (aref *env-step* i) 0 (aref *env-vol* i) 0 (aref *env-active* i) 0
        (aref *ps-dac* i) 0 (aref *ps-duty* i) 0 (aref *ps-phase* i) 0 (aref *ps-freq* i) 0 (aref *ps-sample* i) 0
        (aref *ps-next* i) +ps-never+)
  (case i
    (0 (setq *sw-dir* 0 *sw-div* 0 *sw-shift* 0 *sw-step* 0 *sw-active* 0 *sw-shadow* 0))
    (2 (setq *wv-playing* 0 *wv-force* 0 *wv-volume* 0 *wv-dim* 0 *wv-bank* 0))
    (3 (setq *nz-lfsr* 0 *nz-ratio* 0 *nz-shift* 0 *nz-width* 0))
    (t nil))
  nil)

;;; ---- the FIFOs ------------------------------------------------------------------------------------------

(defun ff-reset (f)
  (declare (type u8 f))
  (setf (aref *ff-read* f) 0 (aref *ff-write* f) 0 (aref *ff-count* f) 0)
  (dotimes (k 7) (setf (aref *ff-data* (+ (* 7 f) k)) 0))
  nil)

(defun ff-write-word (f v)
  "a word into FIFO F; a full FIFO is emptied"
  (declare (type u8 f) (type u32 v))
  (if (< (aref *ff-count* f) 7)
      (setf (aref *ff-data* (+ (* 7 f) (aref *ff-write* f))) v
            (aref *ff-write* f) (if (= (aref *ff-write* f) 6) 0 (+ (aref *ff-write* f) 1))
            (aref *ff-count* f) (+ (aref *ff-count* f) 1))
      (ff-reset f))
  nil)

(defun ff-write (f lane width v)
  "WIDTH bits of V at byte LANE of FIFO F's register: the word being written, then pushed"
  (declare (type u8 f lane width) (type u32 v))
  (let* ((old (aref *ff-data* (+ (* 7 f) (aref *ff-write* f)))) (mask (if (= width 8) #xFF #xFFFF))
         (sh (* 8 lane)))
    (declare (type u32 old mask sh))
    (ff-write-word f (if (= width 32) v (logior (logand old (lognot (ash mask sh))) (wrap 32 (ash (logand v mask) sh))))))
  nil)

(defun ff-read-word (f)
  (declare (type u8 f))
  (let ((v (aref *ff-data* (+ (* 7 f) (aref *ff-read* f)))))
    (declare (type u32 v))
    (when (> (aref *ff-count* f) 0)
      (setf (aref *ff-read* f) (if (= (aref *ff-read* f) 6) 0 (+ (aref *ff-read* f) 1))
            (aref *ff-count* f) (- (aref *ff-count* f) 1)))
    v))

(defun timer-fifo (i)
  "timer I (0 or 1) overflowed: each FIFO it drives asks its DMA for more (3 words or fewer) and plays a byte"
  (declare (type u8 i))
  (when (= *snd-master* 1)
    (dotimes (f 2)
      (when (= (bit-at *dma-ctl* (+ 2 (* 4 f))) i)
        (when (<= (aref *ff-count* f) 3) (dma-trigger (if (= f 0) +dma-fifo-a+ +dma-fifo-b+)))
        (when (and (= (aref *ff-left* f) 0) (> (aref *ff-count* f) 0))
          (setf (aref *ff-word* f) (ff-read-word f) (aref *ff-left* f) 4))
        (setf (aref *ff-latch* f) (sext 8 (logand (aref *ff-word* f) #xFF)))
        (when (> (aref *ff-left* f) 0)
          (setf (aref *ff-word* f) (ash (aref *ff-word* f) -8) (aref *ff-left* f) (- (aref *ff-left* f) 1))))))
  nil)

;;; ---- the sequencer and the mixer ----------------------------------------------------------------------

(defun sound-seq-event (at)
  "the frame sequencer's step at cycle AT: the length counters, the sweep, the envelopes"
  (declare (type u64 at))
  (psg-catch-up at)
  (dotimes (i 4)
    (let ((step (aref *ps-step* i)))
      (declare (type u8 step))
      (when (and (= (logand step 1) 0) (= (len-tick i) 0)) (setf (aref *ps-on* i) 0))
      (when (and (= i 0) (= (logand step 3) 2) (= (sweep-tick) 0)) (setf (aref *ps-on* i) 0))
      (when (and (= step 7) (/= i 2)) (env-tick i))
      (setf (aref *ps-step* i) (logand (+ step 1) 7))))
  (board-schedule +ev-sound-seq+ (+ at +seq-cycles+))
  nil)

(defun sound-out (l r)
  "a mixed sample (-200h to 1FFh each side) to the host's 48 kHz blocks"
  (declare (type s32 l r))
  (setq *snd-acc* (+ *snd-acc* (floor (* 48000 65536 (snd-interval)) +cpu-hz+)))
  (loop while (>= *snd-acc* #x10000)
        do (setq *snd-acc* (- *snd-acc* #x10000))
           (let ((ea (+ *snd-out-buf* (* 8 *snd-out-n*))))
             (mem-write 32 ea (f32-bits (/ (float l 1.0) 512.0)))
             (mem-write 32 (+ ea 4) (f32-bits (/ (float r 1.0) 512.0))))
           (setq *snd-out-n* (+ *snd-out-n* 1))
           (when (>= *snd-out-n* 256)
             (host-audio-block 0 *snd-out-buf* 2 #x3F800000)
             (host-audio-period *snd-periods*)
             (setq *snd-periods* (+ *snd-periods* 1) *snd-out-n* 0)))
  nil)

(defun mix-side (side)
  "the sample of SIDE (0 right, 1 left): -200h to 1FFh"
  (declare (type u8 side))
  (let ((psg 0) (s 0))
    (declare (type s32 psg s))
    (dotimes (i 4)
      (when (= (bit-at *psg-enables* (+ i (* 4 side))) 1) (setq psg (+ psg (aref *ps-sample* i)))))
    (setq s (ash (* psg (case *psg-vol* (0 1) (1 2) (2 4) (t 0)) (+ (if (= side 0) *psg-right* *psg-left*) 1)) -5))
    (dotimes (f 2)
      (when (= (bit-at *dma-ctl* (+ side (* 4 f))) 1)
        (setq s (+ s (* (aref *ff-latch* f) (if (= (bit-at *dma-vols* f) 1) 4 2))))))
    (- (min #x3FF (max 0 (+ s *bias-level*))) #x200)))

(defun sound-mix-event (at)
  "the mixer's sample at cycle AT"
  (declare (type u64 at))
  (psg-catch-up at)
  (setq *snd-samples* (+ *snd-samples* 1))
  (if (= *snd-master* 1) (sound-out (mix-side 1) (mix-side 0)) (sound-out 0 0))
  (board-schedule +ev-sound-mix+ (+ at (snd-interval)))
  nil)

;;; ---- the registers ------------------------------------------------------------------------------------

(defun env-byte (i)
  (declare (type u8 i))
  (logior (aref *env-div* i) (ash (aref *env-dir* i) 3) (ash (aref *env-init* i) 4)))

(defun env-write (i v)
  (declare (type u8 i v))
  (setf (aref *env-div* i) (logand v 7) (aref *env-dir* i) (bit-at v 3) (aref *env-init* i) (ash v -4)
        (aref *ps-dac* i) (if (/= (ash v -3) 0) 1 0))
  (when (= (aref *ps-dac* i) 0) (setf (aref *ps-on* i) 0))
  nil)

(defun apu-read8 (byte)
  "the sound's register byte at BYTE (060h-0A7h)"
  (declare (type u32 byte))
  (case byte
    (#x60 (logior *sw-shift* (ash *sw-dir* 3) (ash *sw-div* 4)))
    (#x62 (ash (aref *ps-duty* 0) 6))
    (#x63 (env-byte 0))
    (#x65 (ash (aref *len-on* 0) 6))
    (#x68 (ash (aref *ps-duty* 1) 6))
    (#x69 (env-byte 1))
    (#x6D (ash (aref *len-on* 1) 6))
    (#x70 (logior (ash *wv-dim* 5) (ash *wv-bank* 6) (ash *wv-playing* 7)))
    (#x73 (logior (ash *wv-volume* 5) (ash *wv-force* 7)))
    (#x75 (ash (aref *len-on* 2) 6))
    (#x79 (env-byte 3))
    (#x7C (logior *nz-ratio* (ash *nz-width* 3) (ash *nz-shift* 4)))
    (#x7D (ash (aref *len-on* 3) 6))
    (#x80 (logior *psg-right* (ash *psg-left* 4)))
    (#x81 *psg-enables*)
    (#x82 (logior *psg-vol* (ash *dma-vols* 2)))
    (#x83 *dma-ctl*)
    (#x84 (logior (if (ps-enabled-p 0) 1 0) (if (ps-enabled-p 1) 2 0) (if (ps-enabled-p 2) 4 0) (if (ps-enabled-p 3) 8 0)
                  (ash *snd-master* 7)))
    (#x88 (logand *bias-level* #xFF))
    (#x89 (logior (logand (ash *bias-level* -8) 3) (ash *bias-res* 6)))
    (t (if (and (>= byte #x90) (< byte #xA0)) (aref *wv-ram* (+ (* 16 (logxor *wv-bank* 1)) (- byte #x90))) 0))))

(defun apu-read (byte)
  "the sound's register halfword at BYTE"
  (declare (type u32 byte))
  (logior (apu-read8 byte) (ash (apu-read8 (+ byte 1)) 8)))

(defun apu-write8 (byte v)
  "the byte V written to the sound's register at BYTE (060h-09Fh): ignored with the sound off, but SOUNDCNT_X,
   SOUNDBIAS and wave RAM"
  (declare (type u32 byte) (type u8 v))
  (psg-catch-up *cycles*)
  (cond ((and (>= byte #x90) (< byte #xA0)) (setf (aref *wv-ram* (+ (* 16 (logxor *wv-bank* 1)) (- byte #x90))) v))
        ((= byte #x84)
         (let ((was *snd-master*))
           (setq *snd-master* (bit-at v 7))
           (when (and (= was 1) (= *snd-master* 0))
             (setq *psg-right* 0 *psg-left* 0 *psg-enables* 0)
             (dotimes (i 4) (ps-reset i))
             (ff-reset 0) (ff-reset 1))))
        ((= byte #x88) (setq *bias-level* (logior (logand *bias-level* #x300) (logand v #xFE))))
        ((= byte #x89) (setq *bias-level* (logior (logand *bias-level* #xFF) (ash (logand v 3) 8)) *bias-res* (ash v -6)))
        ((= *snd-master* 0) nil)
        (t (case byte
             (#x60 (setq *sw-shift* (logand v 7) *sw-dir* (bit-at v 3) *sw-div* (bit-field v 4 3)))
             ((#x62 #x68) (let ((i (if (= byte #x62) 0 1)))
                            (setf (aref *ps-len* i) (- 64 (logand v 63)) (aref *ps-duty* i) (ash v -6))))
             (#x63 (env-write 0 v))
             (#x69 (env-write 1 v))
             ((#x64 #x6C) (let ((i (if (= byte #x64) 0 1)))
                            (setf (aref *ps-freq* i) (logior (logand (aref *ps-freq* i) #x700) v))))
             ((#x65 #x6D) (let ((i (if (= byte #x65) 0 1)))
                            (setf (aref *ps-freq* i) (logior (logand (aref *ps-freq* i) #xFF) (ash (logand v 7) 8))
                                  (aref *len-on* i) (bit-at v 6))
                            (when (and (= (aref *ps-dac* i) 1) (= (bit-at v 7) 1)) (ps-trigger i))))
             (#x70 (setq *wv-dim* (bit-at v 5) *wv-bank* (bit-at v 6) *wv-playing* (bit-at v 7)))
             (#x72 (setf (aref *ps-len* 2) (- 256 v)))
             (#x73 (setq *wv-volume* (bit-field v 5 2) *wv-force* (bit-at v 7)))
             (#x74 (setf (aref *ps-freq* 2) (logior (logand (aref *ps-freq* 2) #x700) v)))
             (#x75 (setf (aref *ps-freq* 2) (logior (logand (aref *ps-freq* 2) #xFF) (ash (logand v 7) 8))
                         (aref *len-on* 2) (bit-at v 6))
                   (when (and (= *wv-playing* 1) (= (bit-at v 7) 1)) (ps-trigger 2)))
             (#x78 (setf (aref *ps-len* 3) (- 64 (logand v 63))))
             (#x79 (env-write 3 v))
             (#x7C (setq *nz-ratio* (logand v 7) *nz-width* (bit-at v 3) *nz-shift* (ash v -4)))
             (#x7D (setf (aref *len-on* 3) (bit-at v 6))
                   (when (and (= (aref *ps-dac* 3) 1) (= (bit-at v 7) 1)) (ps-trigger 3)))
             (#x80 (setq *psg-right* (logand v 7) *psg-left* (bit-field v 4 3)))
             (#x81 (setq *psg-enables* v))
             (#x82 (setq *psg-vol* (logand v 3) *dma-vols* (bit-field v 2 2)))
             (#x83 (setq *dma-ctl* (logand v #x77))
                   (when (= (bit-at v 3) 1) (ff-reset 0))
                   (when (= (bit-at v 7) 1) (ff-reset 1)))
             (t nil))))
  nil)

(defun apu-write (byte v mask)
  "the bits MASK selects of V written to the sound's register halfword at BYTE (060h-09Eh), each byte apart"
  (declare (type u32 byte) (type u16 v mask))
  (when (/= (logand mask #xFF) 0) (apu-write8 byte (logand v #xFF)))
  (when (/= (logand mask #xFF00) 0) (apu-write8 (+ byte 1) (ash v -8)))
  nil)

(defun apu-fifo-write (byte width v)
  "WIDTH bits of V written at BYTE (0A0h-0A7h, the FIFOs' registers), the sound on"
  (declare (type u32 byte v) (type u8 width))
  (when (= *snd-master* 1) (ff-write (if (< byte #xA4) 0 1) (logand byte 3) width v))
  nil)

(defun apu-reset ()
  (dotimes (i 4) (ps-reset i))
  (dotimes (k 32) (setf (aref *wv-ram* k) 0))
  (ff-reset 0) (ff-reset 1)
  (dotimes (f 2) (setf (aref *ff-left* f) 0 (aref *ff-word* f) 0 (aref *ff-latch* f) 0))
  (setq *snd-master* 0 *psg-vol* 0 *psg-left* 0 *psg-right* 0 *psg-enables* 0 *dma-ctl* 0 *dma-vols* 0
        *bias-level* #x200 *bias-res* 0 *snd-out-n* 0 *snd-acc* 0 *snd-samples* 0)
  (when (= *snd-out-buf* 0) (setq *snd-out-buf* (stage-alloc 2048)))
  (board-schedule +ev-sound-mix+ (+ *cycles* (snd-interval)))
  (board-schedule +ev-sound-seq+ (+ *cycles* +seq-cycles+))
  nil)
