;;;; audrdsp.lisp - the audio renderer's voices: their wave buffers used up at their pitch and rate, a frame each 5 ms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/audren_dsp.c ([SCARLETNX], as
;;;; commit 370c8620 has it: update_voice, take_wave, voice_prepare,
;;;; voice_channel, end_wave and audren_frame's walk of the voices), which is
;;;; ported from Eden (src/audio_core/renderer/voice/voice_info.cpp,
;;;; renderer/behavior/info_updater.cpp,
;;;; renderer/command/data_source/decode.cpp,
;;;; renderer/command/resample/resample.cpp):
;;;; SPDX-FileCopyrightText: Copyright 2025-2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2019-2022 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The state of each renderer's voices and voice channels, which
;;;; RequestUpdate sets (audio.lisp's AUDREN-UPDATE calls ARD-VOICE-UPDATE)
;;;; and each audio frame moves (AUDREN-TICK calls ARD-FRAME):
;;;;
;;;;   * A renderer has a slot (8 at most, ScarletNX's SNX_AUDREN_MAX), and a
;;;;     slot has room for 0x400 voices and 0x400 voice channels, the most
;;;;     that OpenAudioRenderer takes. A renderer has as many voice channels
;;;;     as voices.
;;;;   * The update: a new voice (is_new) starts over, stopped, with no wave
;;;;     buffer. A voice in use takes its play state (a stop of a voice that
;;;;     plays is "stopping" until the next frame), format, rate, channels
;;;;     (1 to 6), pitch, quality, wave buffer count and index, ADPCM
;;;;     coefficients, flush count, flags and channel resources. It takes
;;;;     each wave buffer that the program has not yet sent, when its start
;;;;     and end lie in its size (Eden's VoiceInfo::UpdateWaveBuffer).
;;;;   * A voice's out: the played sample count and the consumed wave
;;;;     buffers of its first channel. A voice that no frame has played
;;;;     since it was new reads 0.
;;;;   * A frame of a started renderer, for each voice in use with wave
;;;;     buffers (Eden's VoiceInfo::UpdateParametersForCommandGeneration): a
;;;;     flush drops buffers from the wave buffer index; a started voice
;;;;     gives its new buffers to its channels; a stopping voice consumes
;;;;     each buffer that it holds and starts its channels again. Then each
;;;;     channel of a started voice with a buffer reads the samples of a
;;;;     frame at its ratio (its rate over the renderer's, times its pitch,
;;;;     in Q15) from its buffers in ring order. A buffer that ends is
;;;;     consumed. A looping buffer starts again at its loop start until its
;;;;     loop count runs out. A buffer of PCM16 or float holds the samples
;;;;     that its start, end and size allow, and one of ADPCM the 8-byte
;;;;     frames that its size holds. Another format reads nothing (said one
;;;;     time).
;;;;   * The kit decodes no sample yet: a frame moves the counts as the
;;;;     console's does, and its output is silence.

(in-package :sys.horizon.service)

(defconstant ard-slots 8)                ; renderers open at once (ScarletNX's SNX_AUDREN_MAX)
(defconstant ard-voices #x400)           ; the voices (and voice channels) of a slot
(defconstant ard-waves 4)                ; wave buffers a voice
(defconstant ard-chans 6)                ; channels a voice
(defconstant ard-temp #x4000)            ; the samples that one voice channel reads in a frame, at most
(defconstant ard-started 0)              ; a voice's play state (ScarletNX's SNX_AUDREN_*)
(defconstant ard-stopped 1)
(defconstant ard-paused 2)
(defconstant ard-stopping 3)
(defconstant ard-pcm16 2)                ; sample formats
(defconstant ard-pcmf32 5)
(defconstant ard-adpcm 6)

(defmacro ard-r16 (a) `(wmem-read 16 (ldb (byte +aspace-bits+ 0) ,a)))
(defmacro ard-s32 (a) `(sext 32 (wr32 ,a)))

(defmacro ard-table (type n &rest names)
  `(progn (declaim (type (simple-array ,type (,n)) ,@names))
          ,@(mapcar (lambda (x)
                      `(defparameter ,x (make-array ,n :element-type ',type
                                                       :initial-element ,(if (eq type 'single-float) 0.0 0))))
                    names)))

;; each slot: in use, and its renderer's rate, samples a frame and voices
(ard-table u8 8 *ard-on*)
(ard-table u32 8 *ard-rate* *ard-frame* *ard-nvoices*)
;; each voice, by slot * 0x400 + its number
(ard-table u8 8192 *av-in-use* *av-fresh* *av-format* *av-quality* *av-channels* *av-flags* *av-play*
  *av-last-play*)
(ard-table u32 8192 *av-rate* *av-wave-count* *av-wave-index* *av-flush* *av-mix* *av-splitter*)
(ard-table single-float 8192 *av-pitch* *av-volume*)
(ard-table u64 8192 *av-data* *av-data-size*)  ; the ADPCM coefficients
(ard-table u32 49152 *av-res*)                  ; a channel resource for each channel
;; each wave buffer, by voice * 4 + its number. sent: given to the channels, and the program's slot free again
(ard-table u64 32768 *aw-addr* *aw-size* *aw-ctx* *aw-ctx-size*)
(ard-table s32 32768 *aw-start* *aw-end* *aw-loop-start* *aw-loop-end* *aw-loop-count*)
(ard-table u8 32768 *aw-loop* *aw-ended* *aw-sent*)
;; each voice channel, by slot * 0x400 + its number: the buffers it may read (by channel * 4 + buffer), the one
;; it reads, those it consumed, where in it, the samples played, the resampler's fraction (Q15) and the loops
(ard-table u8 32768 *ac-valid*)
(ard-table u32 8192 *ac-index* *ac-consumed* *ac-offset*)
(ard-table u64 8192 *ac-played*)
(ard-table s64 8192 *ac-fraction*)
(ard-table s32 8192 *ac-loop-count*)

(defun ard-reset ()
  "no slot in use"
  (dotimes (k ard-slots) (setf (aref *ard-on* k) 0))
  nil)

(defun ard-open (rate frame voices)
  "a slot for a renderer of VOICES voices, its voices and channels zero -> the slot, or ARD-SLOTS when none is free"
  (declare (type u32 rate frame voices))
  (let ((k ard-slots))
    (declare (type u32 k))
    (dotimes (i ard-slots)
      (when (and (= k ard-slots) (= (aref *ard-on* i) 0)) (setq k i)))
    (when (< k ard-slots)
      (setf (aref *ard-on* k) 1 (aref *ard-rate* k) rate (aref *ard-frame* k) frame (aref *ard-nvoices* k) voices)
      (dotimes (i ard-voices)
        (ard-voice-zero (+ (* k ard-voices) i))
        (ard-chan-zero (+ (* k ard-voices) i))))
    k))

(defun ard-close (k)
  (declare (type u32 k))
  (when (< k ard-slots) (setf (aref *ard-on* k) 0))
  nil)

(defun ard-voice-zero (v)
  (declare (type u32 v))
  (setf (aref *av-in-use* v) 0 (aref *av-fresh* v) 0 (aref *av-format* v) 0 (aref *av-quality* v) 0
        (aref *av-channels* v) 0 (aref *av-flags* v) 0 (aref *av-play* v) 0 (aref *av-last-play* v) 0
        (aref *av-rate* v) 0 (aref *av-wave-count* v) 0 (aref *av-wave-index* v) 0 (aref *av-flush* v) 0
        (aref *av-mix* v) 0 (aref *av-splitter* v) 0 (aref *av-pitch* v) 0.0 (aref *av-volume* v) 0.0
        (aref *av-data* v) 0 (aref *av-data-size* v) 0)
  (dotimes (c ard-chans) (setf (aref *av-res* (+ (* v ard-chans) c)) 0))
  (dotimes (w ard-waves)
    (let ((x (+ (* v ard-waves) w)))
      (declare (type u32 x))
      (setf (aref *aw-addr* x) 0 (aref *aw-size* x) 0 (aref *aw-ctx* x) 0 (aref *aw-ctx-size* x) 0
            (aref *aw-start* x) 0 (aref *aw-end* x) 0 (aref *aw-loop-start* x) 0 (aref *aw-loop-end* x) 0
            (aref *aw-loop-count* x) 0 (aref *aw-loop* x) 0 (aref *aw-ended* x) 0 (aref *aw-sent* x) 0)))
  nil)

(defun ard-chan-zero (c)
  (declare (type u32 c))
  (dotimes (w ard-waves) (setf (aref *ac-valid* (+ (* c ard-waves) w)) 0))
  (setf (aref *ac-index* c) 0 (aref *ac-consumed* c) 0 (aref *ac-offset* c) 0 (aref *ac-played* c) 0
        (aref *ac-fraction* c) 0 (aref *ac-loop-count* c) 0)
  nil)

;;; ---- the update (ScarletNX's update_voice and take_wave) ----------------------------------------------

(defun ard-adpcm-bytes (n)
  "the bytes of ADPCM that hold sample N: 8 a frame of 14, a header byte, 2 samples a byte"
  (declare (type u32 n))
  (let ((r (mod n 14)))
    (declare (type u32 r))
    (+ (* (floor n 14) 8) (if (= r 0) 0 (+ (floor r 2) 1 (mod r 2))))))

(defun ard-take-wave (x wb format)
  "wave buffer X from the WaveBuffer at WB, when its start and end lie in its size"
  (declare (type u32 x format) (type u64 wb))
  (let ((st (ard-s32 (+ wb #x10))) (en (ard-s32 (+ wb #x14))) (size (wr64 (+ wb 8))))
    (declare (type s32 st en) (type u64 size))
    (when (and (>= st 0) (>= en 0)
               (if (= format ard-adpcm)
                   (and (<= (ard-adpcm-bytes st) size) (<= (ard-adpcm-bytes en) size))
                   (let ((bytes (if (= format ard-pcmf32) 4 2)))
                     (declare (type u32 bytes))
                     (and (<= (* st bytes) size) (<= (* en bytes) size)))))
      (setf (aref *aw-addr* x) (wr64 wb) (aref *aw-size* x) size (aref *aw-start* x) st (aref *aw-end* x) en
            (aref *aw-loop* x) (wr8 (+ wb #x18)) (aref *aw-ended* x) (wr8 (+ wb #x19))
            (aref *aw-loop-count* x) (ard-s32 (+ wb #x1C))
            (aref *aw-ctx* x) (wr64 (+ wb #x20)) (aref *aw-ctx-size* x) (wr64 (+ wb #x28))
            (aref *aw-loop-start* x) (ard-s32 (+ wb #x30)) (aref *aw-loop-end* x) (ard-s32 (+ wb #x34))
            (aref *aw-sent* x) 0)))
  nil)

(defun ard-voice-update (k i vi vo v2)
  "voice I of slot K from the VoiceInParameter at VI (V2: revision 15's, 0x18 bytes longer), its VoiceOutStatus
   written at VO. VoiceIn: is_new 8, in_use 9, play state 0xA, format 0xB, rate 0xC, channels 0x18, pitch 0x1C,
   volume 0x20; then, 0x18 further on with V2: wave buffer count 0x3C and index 0x40, data 0x48 and size 0x50, mix
   0x58, splitter 0x5C, wave buffers 0x60 (0x38 each), channel resources 0x140, flush count 0x159, flags 0x15C,
   quality 0x15E"
  (declare (type u32 k i v2) (type u64 vi vo))
  (let ((v (+ (* k ard-voices) i)) (base (* k ard-voices)))
    (declare (type u32 v base))
    (when (/= (wr8 (+ vi 8)) 0)
      (ard-voice-zero v)
      (setf (aref *av-fresh* v) 1 (aref *av-play* v) ard-stopped)
      (dotimes (w ard-waves) (setf (aref *aw-sent* (+ (* v ard-waves) w)) 1)))
    (setf (aref *av-in-use* v) (wr8 (+ vi 9)))
    (when (/= (aref *av-in-use* v) 0)
      (setf (aref *av-last-play* v) (aref *av-play* v))
      (case (wr8 (+ vi #xA))
        (0 (setf (aref *av-play* v) ard-started))
        (1 (when (/= (aref *av-play* v) ard-stopped) (setf (aref *av-play* v) ard-stopping)))
        (2 (setf (aref *av-play* v) ard-paused)))
      (setf (aref *av-format* v) (wr8 (+ vi #xB)) (aref *av-rate* v) (wr32 (+ vi #xC))
            (aref *av-channels* v) (max 1 (min ard-chans (wr32 (+ vi #x18))))
            (aref *av-pitch* v) (bits-f32 (wr32 (+ vi #x1C))) (aref *av-volume* v) (bits-f32 (wr32 (+ vi #x20))))
      (let ((p (+ vi (if (= v2 1) #x18 0))))
        (declare (type u64 p))
        (when (<= (wr8 (+ p #x15E)) 2) (setf (aref *av-quality* v) (wr8 (+ p #x15E))))
        (setf (aref *av-wave-count* v) (wr32 (+ p #x3C)) (aref *av-wave-index* v) (mod (ard-r16 (+ p #x40)) ard-waves)
              (aref *av-data* v) (wr64 (+ p #x48)) (aref *av-data-size* v) (wr64 (+ p #x50))
              (aref *av-flush* v) (wrap 32 (+ (aref *av-flush* v) (wr8 (+ p #x159))))
              (aref *av-mix* v) (wr32 (+ p #x58)) (aref *av-splitter* v) (wr32 (+ p #x5C))
              (aref *av-flags* v) (wr8 (+ p #x15C)))
        (dotimes (c ard-chans) (setf (aref *av-res* (+ (* v ard-chans) c)) (wr32 (+ p #x140 (* c 4)))))
        (dotimes (w ard-waves)
          (let ((wb (+ p #x60 (* w #x38))))
            (declare (type u64 wb))
            (when (= (wr8 (+ wb #x1A)) 0) (ard-take-wave (+ (* v ard-waves) w) wb (aref *av-format* v)))))))
    ;; the out: its first channel's played samples and consumed buffers, 0 until a frame played it
    (let ((r (aref *av-res* (* v ard-chans))))
      (declare (type u32 r))
      (when (and (= (aref *av-fresh* v) 0) (< r (aref *ard-nvoices* k)))
        (ww64 vo (aref *ac-played* (+ base r)))
        (ww32 (+ vo 8) (aref *ac-consumed* (+ base r))))))
  nil)

;;; ---- a frame (ScarletNX's voice_prepare, voice_channel and end_wave) --------------------------------

(defun ard-chan (k v ch)
  "the voice channel of channel CH of voice V (an index) in slot K"
  (declare (type u32 k v ch))
  (+ (* k ard-voices) (aref *av-res* (+ (* v ard-chans) ch))))

(defun ard-next (c)
  "voice channel C past the buffer it reads, which is consumed"
  (declare (type u32 c))
  (setf (aref *ac-index* c) (mod (+ (aref *ac-index* c) 1) ard-waves)
        (aref *ac-consumed* c) (wrap 32 (+ (aref *ac-consumed* c) 1)))
  nil)

(defun ard-prepare (k v)
  "the flush and the play state of voice V (an index) of slot K -> T when it has a buffer to play this frame"
  (declare (type u32 k v))
  (let ((n (aref *av-channels* v)) (ok t))
    (declare (type u32 n))
    (dotimes (ch n)
      (when (>= (aref *av-res* (+ (* v ard-chans) ch)) (aref *ard-nvoices* k)) (setq ok nil)))
    (when ok
      ;; the first frame since it was new: its channels start clean
      (when (/= (aref *av-fresh* v) 0)
        (dotimes (ch n) (ard-chan-zero (ard-chan k v ch)))
        (setf (aref *av-fresh* v) 0))
      ;; a flush drops buffers from the wave buffer index on
      (when (/= (aref *av-flush* v) 0)
        (let ((w (aref *av-wave-index* v)))
          (declare (type u32 w))
          (dotimes (i (min (aref *av-flush* v) ard-waves))
            (setf (aref *aw-sent* (+ (* v ard-waves) w)) 1)
            (dotimes (ch n)
              (let ((c (ard-chan k v ch)))
                (declare (type u32 c))
                (when (= (aref *ac-index* c) w) (ard-next c))
                (setf (aref *ac-valid* (+ (* c ard-waves) w)) 0)))
            (setq w (mod (+ w 1) ard-waves))))
        (setf (aref *av-flush* v) 0))
      (case (aref *av-play* v)
        (0                                              ; started: its new buffers to its channels
         (dotimes (w ard-waves)
           (when (= (aref *aw-sent* (+ (* v ard-waves) w)) 0)
             (dotimes (ch n) (setf (aref *ac-valid* (+ (* (ard-chan k v ch) ard-waves) w)) 1))
             (setf (aref *aw-sent* (+ (* v ard-waves) w)) 1)))
         (let ((c (ard-chan k v 0)) (any nil))
           (declare (type u32 c))
           (dotimes (w ard-waves) (when (/= (aref *ac-valid* (+ (* c ard-waves) w)) 0) (setq any t)))
           (setq ok any)))
        (3                                              ; stopping: each buffer consumed, the channels again
         (dotimes (w ard-waves)
           (setf (aref *aw-sent* (+ (* v ard-waves) w)) 1)
           (dotimes (ch n)
             (let ((c (ard-chan k v ch)))
               (declare (type u32 c))
               (when (/= (aref *ac-valid* (+ (* c ard-waves) w)) 0) (ard-next c))
               (setf (aref *ac-valid* (+ (* c ard-waves) w)) 0))))
         (dotimes (ch n)
           (let ((c (ard-chan k v ch)))
             (declare (type u32 c))
             (setf (aref *ac-offset* c) 0 (aref *ac-played* c) 0 (aref *ac-fraction* c) 0)))
         (setf (aref *av-play* v) ard-stopped)
         (setq ok nil))
        (t (setq ok nil))))
    ok))

(defun ard-pcm-count (v x ch st en offset want)
  "the samples of PCM16 or float that channel CH of voice V reads from wave buffer X, from OFFSET past ST, before
   EN, WANT at most (ScarletNX's decode_pcm)"
  (declare (type u32 v x ch offset want) (type s32 st en))
  (if (or (= (aref *aw-addr* x) 0) (= (aref *aw-size* x) 0) (>= st en))
      0
      (let* ((n (min want (wrap 32 (- (- en st) offset))))
             (bytes (if (= (aref *av-format* v) ard-pcmf32) 4 2))
             (chans (aref *av-channels* v))
             (first (wrap 64 (* (wrap 64 (sext 32 (wrap 32 (+ st offset)))) chans bytes))))
        (declare (type u32 n bytes chans) (type u64 first) (ignorable ch))
        (if (> (wrap 64 (+ first (* n chans bytes))) (aref *aw-size* x)) 0 n))))

(defun ard-adpcm-count (v x st en offset want)
  "the samples of ADPCM that voice V reads from wave buffer X, from OFFSET past ST, before EN, WANT at most: as many
   as its bytes hold (ScarletNX's decode_adpcm)"
  (declare (type u32 v x offset want) (type s32 st en))
  (if (or (= (aref *aw-addr* x) 0) (= (aref *aw-size* x) 0) (< en st) (< (aref *av-data-size* v) 32)
          (= (aref *av-data* v) 0))
      0
      (let ((end (+ (mod en 14) (* 16 (floor en 14)) (if (= (mod en 14) 0) 1 3)))
            (start (wrap 32 (+ st offset))))
        (declare (type u32 end start))
        (if (or (< (aref *aw-size* x) (floor end 2)) (<= en start))
            0
            (let* ((left (min want (- en start)))
                   (in-frame (mod start 14))
                   (pos (wrap 32 (+ (* (floor start 14) 16) in-frame (if (= in-frame 0) 0 2))))
                   (avail (wrap 64 (- (aref *aw-size* x) (floor pos 2))))
                   (ri 0) (got 0))
              (declare (type u32 left in-frame pos got) (type u64 avail ri))
              (tagbody
               top
                 (when (= left 0) (go done))
                 (when (= (mod pos 16) 0)                  ; a frame's header, and its 14 samples when all are there
                   (when (>= ri avail) (go done))
                   (setq ri (+ ri 1) pos (wrap 32 (+ pos 2)))
                   (when (and (>= left 14) (<= (+ ri 7) avail))
                     (setq got (+ got 14) ri (+ ri 7) pos (wrap 32 (+ pos 14)) left (- left 14))
                     (go top)))
                 (when (>= ri avail) (go done))
                 (when (logbitp 0 pos) (setq ri (+ ri 1)))
                 (setq got (+ got 1) pos (wrap 32 (+ pos 1)) left (- left 1))
                 (go top)
               done)
              got)))))

(defun ard-end-wave (c x)
  "voice channel C past wave buffer X, which ended: consumed, its loops 0, and the played count 0 at a stream's end"
  (declare (type u32 c x))
  (setf (aref *ac-valid* (+ (* c ard-waves) (aref *ac-index* c))) 0 (aref *ac-loop-count* c) 0)
  (when (/= (aref *aw-ended* x) 0) (setf (aref *ac-played* c) 0))
  (ard-next c))

(defun ard-ratio (k v)
  "voice V's step through its samples for each sample of slot K's renderer, in Q15: its rate over the renderer's,
   times its pitch (a rate past 192 kHz or 0 is the renderer's, a pitch outside (0, 8] is 1)"
  (declare (type u32 k v))
  (let* ((p (aref *av-pitch* v)) (pitch (if (and (> p 0.0) (<= p 8.0)) p 1.0))
         (r (aref *av-rate* v)) (rate (if (and (/= r 0) (<= r 192000)) r (aref *ard-rate* k)))
         (ratio (truncate (* (* (/ (float rate 1.0) (float (aref *ard-rate* k) 1.0)) pitch) 32768.0))))
    (declare (type single-float p pitch) (type u32 r rate) (type s64 ratio))
    (if (<= ratio 0) #x8000 ratio)))

(defun ard-channel (k v ch)
  "channel CH of voice V (an index) of slot K for a frame: the samples that it reads from its wave buffers in ring
   order from the one it reads (ScarletNX's voice_channel, its decode only counted)"
  (declare (type u32 k v ch))
  (let* ((c (ard-chan k v ch))
         (n (aref *ard-frame* k))
         (taps (if (= (aref *av-quality* v) 1) 8 4))
         (ratio (ard-ratio k v))
         (need (ash (+ (aref *ac-fraction* c) (* n ratio)) -15))
         (read 0))
    (declare (type u32 c n taps read) (type s64 ratio need))
    (when (<= (+ need taps) ard-temp)                 ; else the frame of this channel is silent, its state kept
      (tagbody
       top
         (when (>= read need) (go done))
         (when (= (aref *ac-valid* (+ (* c ard-waves) (aref *ac-index* c))) 0) (go done)) ; starved
         (let* ((x (+ (* v ard-waves) (aref *ac-index* c)))
                (looped (and (/= (aref *aw-loop* x) 0) (> (aref *ac-loop-count* c) 0)
                             (< (aref *aw-loop-start* x) (aref *aw-loop-end* x))))
                (st (if looped (aref *aw-loop-start* x) (aref *aw-start* x)))
                (en (if looped (aref *aw-loop-end* x) (aref *aw-end* x)))
                (format (aref *av-format* v))
                (want (- need read))
                (got (cond ((or (= format ard-pcm16) (= format ard-pcmf32))
                            (ard-pcm-count v x ch st en (aref *ac-offset* c) want))
                           ((= format ard-adpcm) (ard-adpcm-count v x st en (aref *ac-offset* c) want))
                           (t (when (ipc-say-once #x41520002)
                                (ipc-say 1 "audren: voice sample format " (udec format)
                                         " is not decoded: the voice is silent"))
                              0))))
           (declare (type u32 x format want got) (type s32 st en))
           (setf (aref *ac-played* c) (wrap 64 (+ (aref *ac-played* c) got))
                 (aref *ac-offset* c) (wrap 32 (+ (aref *ac-offset* c) got)))
           (setq read (+ read got))
           (when (and (/= got 0) (< (aref *ac-offset* c) (wrap 32 (- en st)))) (go top))
           (setf (aref *ac-offset* c) 0)
           (if (/= (aref *aw-loop* x) 0)
               (progn
                 (setf (aref *ac-loop-count* c) (sext 32 (+ (aref *ac-loop-count* c) 1)))
                 (when (and (>= (aref *aw-loop-count* x) 0)
                            (or (> (aref *ac-loop-count* c) (aref *aw-loop-count* x)) (= got 0)))
                   (ard-end-wave c x))
                 (when (= got 0) (go done))
                 (when (logbitp 0 (aref *av-flags* v)) (setf (aref *ac-played* c) 0))) ; played from the loop
               (ard-end-wave c x)))
         (go top)
       done)
      ;; the resampler's fraction past the frame's samples
      (setf (aref *ac-fraction* c) (logand (+ (aref *ac-fraction* c) (* n ratio)) #x7FFF))))
  nil)

;; a frame of the renderer in slot K (ScarletNX's audren_frame): each voice in use with wave buffers, prepared, and
;; each of its channels played when it has a buffer
(defun ard-frame (k)
  (declare (type u32 k))
  (dotimes (i (aref *ard-nvoices* k))
    (let ((v (+ (* k ard-voices) i)))
      (declare (type u32 v))
      (when (and (/= (aref *av-in-use* v) 0) (/= (aref *av-wave-count* v) 0) (ard-prepare k v))
        (dotimes (ch (aref *av-channels* v)) (ard-channel k v ch)))))
  nil)
