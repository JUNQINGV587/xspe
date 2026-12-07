;;;; audrdsp.lisp - the audio renderer's DSP: voices, mixes, splitters and sinks, a frame each 5 ms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/audren_dsp.c ([SCARLETNX], as
;;;; commit 370c8620 has it: update_voice, take_wave, voice_prepare,
;;;; voice_channel, end_wave, decode_pcm, decode_adpcm, make_lut, resample,
;;;; the voice biquads, play_voice, send_ramp, update_splitters, sort_mixes,
;;;; mix_to_splitter, sink_frame, audren_frame, update_stateful, mix_effects,
;;;; aux_ring, effect_aux, capture_write, effect_capture, effect_mix, q14,
;;;; effect_biquad, recip_estimate and effect_limiter), which is ported from
;;;; Eden
;;;; (src/audio_core/renderer/voice/voice_info.cpp,
;;;; renderer/behavior/info_updater.cpp,
;;;; renderer/command/data_source/decode.cpp,
;;;; renderer/command/resample/resample.cpp,
;;;; renderer/command/effect/biquad_filter.cpp, aux_.cpp, capture.cpp,
;;;; light_limiter.cpp,
;;;; renderer/effect/, renderer/command/mix/,
;;;; renderer/command/sink/, renderer/mix/mix_context.cpp,
;;;; renderer/splitter/, renderer/sink/):
;;;; SPDX-FileCopyrightText: Copyright 2025-2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2019-2022 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The renderer's DSP, ScarletNX's (audren_dsp.c at 370c8620): the state
;;;; that RequestUpdate sets (audio.lisp's AUDREN-UPDATE calls ARD-BEGIN,
;;;; ARD-VOICE-UPDATE and the other updates here) and the frame of 5 ms that
;;;; each started renderer renders (AUDREN-TICK calls ARD-FRAME):
;;;;
;;;;   * A renderer has a slot (8 at most, ScarletNX's SNX_AUDREN_MAX), and a
;;;;     slot has room for 0x400 voices and voice channels, 0x101 mixes and
;;;;     0x40 sinks, the most that OpenAudioRenderer takes. A renderer has as
;;;;     many voice channels as voices. Its splitters and their destinations
;;;;     (0x1000 and 0x4000 at most, as ScarletNX clamps them) come from one
;;;;     pool of each that the slots share. A renderer whose splitters do
;;;;     not fit in what is free has none (said one time).
;;;;   * The update: a new voice (is_new) starts over, stopped, with no wave
;;;;     buffer. A voice in use takes its play state (a stop of a voice that
;;;;     plays is "stopping" until the next frame), format, rate, channels
;;;;     (1 to 6), pitch, volume, biquads, quality, wave buffer count and
;;;;     index, ADPCM coefficients, flush count, flags, mix, splitter and
;;;;     channel resources. It takes each wave buffer that the program has
;;;;     not yet sent, when its start and end lie in its size (Eden's
;;;;     VoiceInfo::UpdateWaveBuffer). The update also takes each channel
;;;;     resource's send volumes, each mix's volume, buffers, matrix and
;;;;     destination, each sink's parameters and the splitters.
;;;;   * A voice's out: the played sample count and the consumed wave
;;;;     buffers of its first channel. A voice that no frame has played
;;;;     since it was new reads 0. A circular buffer sink's out: where it
;;;;     wrote two frames before.
;;;;   * A frame, as Eden's command generator orders it: the mixes sorted
;;;;     from the farthest from the final mix to it, each with its offset in
;;;;     the mix buffers. Then each voice in use with wave buffers, prepared
;;;;     (a flush drops buffers from the wave buffer index; a started voice
;;;;     gives its new buffers to its channels; a stopping voice consumes
;;;;     each buffer that it holds and starts its channels again). Each
;;;;     channel of a started voice with a buffer decodes the samples of a
;;;;     frame at its ratio (its rate over the renderer's, times its pitch,
;;;;     in Q15) from its buffers in ring order. A buffer that ends is
;;;;     consumed. A looping buffer starts again at its loop start until its
;;;;     loop count runs out. The samples are resampled (4 taps, 8 at high
;;;;     quality, the nearest at low), go through the voice's biquads and
;;;;     its volume ramp, and go to its mix's buffers (or through its
;;;;     splitter) with each send ramped from the last frame's volume. Then
;;;;     each submix goes to its destination through its matrix (or through
;;;;     its splitter), the final mix takes its volume, and the device sinks
;;;;     and the circular buffer sinks take the final mix's buffers.
;;;;   * The formats decoded: PCM16, float and DSP-ADPCM. Another format
;;;;     reads nothing and consumes its buffers (said one time), as
;;;;     ScarletNX and Eden do: neither decodes PCM8.
;;;;   * The effects: an update takes each effect's type, state, mix, process
;;;;     order and parameters (a delay or a reverb as Eden's DelayInfo::Update
;;;;     takes them; another type in a slot starts from nothing). In a frame,
;;;;     each mix that is mixed runs its effects in their process order before
;;;;     it goes to its destination. An aux effect writes its inputs to its
;;;;     send ring and reads its outputs from its return ring, a capture writes
;;;;     its inputs to its ring, each in guest memory with the DSP's offsets
;;;;     beside it. A buffer mixer adds its inputs to its outputs at their
;;;;     volumes. A biquad filter copies its inputs to its outputs and filters
;;;;     them there, as the voices' biquads do. A light limiter takes a gain
;;;;     from a detector of each channel's level, applied to the samples of a
;;;;     look-ahead line. Its lines come from one pool of 0x100000 samples that
;;;;     the renderers share. A limiter that does not fit passes its input
;;;;     (said one time). The other effects are not rendered yet: their
;;;;     buffers stay as they are (said one time for each type).
;;;;   * The first device sink of a renderer at 48 kHz goes to the host
;;;;     (lib's AUDIO-PUT), all such renderers summed. A renderer at another
;;;;     rate is not played (said one time).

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
(defconstant ard-mixes #x101)            ; mixes a slot: 0x100 submixes and the final mix
(defconstant ard-sinks #x40)             ; sinks a slot
(defconstant ard-outs 24)                ; destination buffers of a voice channel or a mix (SNX_AUDREN_MIX_OUTS)
(defconstant ard-history 8)              ; samples a resampler keeps from the frame before
(defconstant ard-split-max #x1000)       ; splitters and destinations of a renderer, and of the pools
(defconstant ard-dest-max #x4000)
(defconstant ard-unused-mix #x7FFFFFFF)  ; a voice or mix that sends through a splitter
(defconstant ard-sink-device 1)
(defconstant ard-sink-circular 2)
(defconstant ard-effects #x100)          ; effects a slot
(defconstant ard-fx-p #xA0)              ; the bytes of an effect's own parameters
(defconstant ard-fx-mix 1)               ; effect types (ScarletNX's SNX_AUDREN_EFFECT_*)
(defconstant ard-fx-aux 2)
(defconstant ard-fx-delay 3)
(defconstant ard-fx-reverb 4)
(defconstant ard-fx-i3dl2 5)
(defconstant ard-fx-biquad 6)
(defconstant ard-fx-limiter 7)
(defconstant ard-fx-capture 8)
(defconstant ard-fx-compressor 9)
(defconstant ard-param-initialized 0)    ; an effect's parameter state: the program sets it, a frame makes it updated
(defconstant ard-param-updating 1)
(defconstant ard-param-updated 2)
(defconstant ard-fx-bq #x4000)           ; the first biquad state of the effects, past the voice channels' (#x2000 * 2)
(defconstant ard-look-max #x100000)      ; the light limiters' look-ahead samples, all renderers together

(defmacro ard-r16 (a) `(wmem-read 16 (ldb (byte +aspace-bits+ 0) ,a)))
(defmacro ard-s32 (a) `(sext 32 (wr32 ,a)))

(defmacro ard-table (type n &rest names)
  `(progn (declaim (type (simple-array ,type (,n)) ,@names))
          ,@(mapcar (lambda (x)
                      `(defparameter ,x (make-array ,n :element-type ',type
                                                       :initial-element ,(if (eq type 'single-float) 0.0 0))))
                    names)))

;; each slot: in use, and its renderer's rate, samples a frame, mix buffers, voices, mixes and sinks, the revision
;; of its last update, and its splitters and destinations in their pools
(ard-table u8 8 *ard-on*)
(ard-table u32 8 *ard-rate* *ard-frame* *ard-buffers* *ard-nvoices* *ard-nmix* *ard-nsinks* *ard-neffects* *ard-rev*
  *ard-sbase* *ard-nsplit* *ard-dbase* *ard-ndest*)
;; each voice, by slot * 0x400 + its number
(ard-table u8 8192 *av-in-use* *av-fresh* *av-format* *av-quality* *av-channels* *av-flags* *av-play*
  *av-last-play*)
(ard-table u32 8192 *av-rate* *av-wave-count* *av-wave-index* *av-flush* *av-mix* *av-splitter*)
(ard-table single-float 8192 *av-pitch* *av-volume* *av-prev-volume*)
(ard-table u8 16384 *av-bq-on* *av-bq-was-on*)  ; its two biquads, by voice * 2 + filter
(ard-table single-float 49152 *av-bq-b*)        ; their b, by voice * 6 + filter * 3, and a, by voice * 4 + filter
(ard-table single-float 32768 *av-bq-a*)        ; * 2: the feedback ones added, Q14 over 16384 before revision 15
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
;; and its resource's in use and send volumes, the last frame's volumes (by channel * 24 + buffer), the ADPCM
;; decoder's header and last two samples, the resampler's last samples (by channel * 8) and its biquads' states
;; (by channel * 2 + filter: the last two inputs and outputs in float, two accumulators in Q14)
(ard-table u8 8192 *ac-in-use*)
(ard-table single-float 196608 *ac-mix* *ac-prev-mix*)
(ard-table u16 8192 *ac-adpcm-header*)
(ard-table s16 8192 *ac-yn0* *ac-yn1*)
(ard-table s16 65536 *ac-history*)
;; then the biquad filter effects' states, from ARD-FX-BQ by effect * 6 + channel
(ard-table double-float 28672 *ac-bq-x1* *ac-bq-x2* *ac-bq-y1* *ac-bq-y2*)
(ard-table s64 28672 *ac-bq-s0* *ac-bq-s1*)
;; each mix, by slot * 0x101 + its id: in use, volume, buffers, destination mix and splitter, its distance from
;; the final mix this frame (-1: not mixed), its first buffer, and its matrix (by mix * 576 + buffer * 24 + out)
(ard-table u8 2056 *am-in-use*)
(ard-table single-float 2056 *am-volume*)
(ard-table u32 2056 *am-buffers* *am-dest* *am-dest-split* *am-offset*)
(ard-table s32 2056 *am-distance*)
(ard-table single-float 1184256 *am-vol*)
;; each sink, by slot * 0x40 + its number: type, in use, its parameters as the program wrote them (0x120 bytes a
;; sink), and a circular buffer's write position and where it was one and two frames before
(ard-table u8 512 *ak-type* *ak-in-use*)
(ard-table u8 147456 *ak-p*)
(ard-table u32 512 *ak-pos* *ak-last* *ak-last2*)
;; each effect, by slot * 0x100 + its number: type, enabled, new since its last frame (fresh), its mix and process
;; order, and its own parameters as the program wrote them (0xA0 bytes an effect)
(ard-table u8 2048 *ae-type* *ae-on* *ae-fresh*)
(ard-table u32 2048 *ae-mix* *ae-order*)
(ard-table u8 327680 *ae-p*)
;; the first sample of an effect's lines in their pool, their samples (0: none) and a channel's; and the light
;; limiter's detector and gain (by effect * 6 + channel), and where each channel's look-ahead line is
(ard-table u32 2048 *ae-line* *ae-line-n* *ae-each*)
(ard-table single-float 12288 *ae-avg* *ae-gain*)
(ard-table u32 12288 *ae-look-pos*)
(ard-table single-float 1048576 *ard-look*)
;; the pools of splitters (their first destination, -1 for none, and their count) and of destinations (send
;; volumes and the last frame's, by destination * 24; the mix; the next of its splitter, -1 at the end; in use; a
;; voice sent through it this frame)
(ard-table s32 4096 *asp-head*)
(ard-table u32 4096 *asp-count*)
(ard-table single-float 393216 *ad-vol* *ad-prev*)
(ard-table u32 16384 *ad-mix*)
(ard-table s32 16384 *ad-next*)
(ard-table u8 16384 *ad-in-use* *ad-need*)
;; a frame's work: the mix buffers, then one for each channel of the voice it plays ((0x400 + 6) x 1024), the
;; decoded samples of a voice channel, the mixes in their order, the mix sort's search and each mix's state in it,
;; then the edges of the one it searches
(ard-table single-float 1054720 *ard-buf*)
(ard-table s16 16392 *ard-temp*)
(ard-table u32 257 *ard-order*)
(ard-table u32 66306 *ard-stack*)
(ard-table u8 514 *ard-seen*)
;; each slot's device sink in its last frame (1 when it wrote), and that frame in stereo (by slot * 2048); the
;; host's frame, all renderers at 48 kHz summed
(ard-table u8 8 *ard-device*)
(ard-table s16 16384 *ard-stereo*)
(ard-table single-float 2048 *ard-host*)

(defun ard-reset ()
  "no slot in use"
  (dotimes (k ard-slots) (setf (aref *ard-on* k) 0))
  nil)

(defun ard-pool-at (k n dests)
  "the first index of N free splitters (DESTS 0) or destinations (DESTS 1) for slot K in their pool -> it, or
   the pool's size when they do not fit"
  (declare (type u32 k n dests))
  (let* ((cap (if (= dests 1) ard-dest-max ard-split-max)) (at cap))
    (declare (type u32 cap at))
    (dotimes (j (+ ard-slots 1))                    ; the candidates: 0, and the end of each slot's range
      (let ((c (if (= j ard-slots) 0
                   (if (and (/= j k) (/= (aref *ard-on* j) 0))
                       (if (= dests 1) (+ (aref *ard-dbase* j) (aref *ard-ndest* j))
                           (+ (aref *ard-sbase* j) (aref *ard-nsplit* j)))
                       cap)))
            (free t))
        (declare (type u32 c))
        (when (> (+ c n) cap) (setq free nil))
        (dotimes (o ard-slots)
          (when (and free (/= o k) (/= (aref *ard-on* o) 0))
            (let ((b (if (= dests 1) (aref *ard-dbase* o) (aref *ard-sbase* o)))
                  (m (if (= dests 1) (aref *ard-ndest* o) (aref *ard-nsplit* o))))
              (declare (type u32 b m))
              (when (and (/= m 0) (< c (+ b m)) (< b (+ c n))) (setq free nil)))))
        (when (and free (< c at)) (setq at c))))
    at))

(defun ard-open (rate frame buffers submixes voices sinks effects splitters dests)
  "a slot for a renderer of these counts, its state zero -> the slot, or ARD-SLOTS when none is free"
  (declare (type u32 rate frame buffers submixes voices sinks effects splitters dests))
  (let ((k ard-slots))
    (declare (type u32 k))
    (dotimes (i ard-slots)
      (when (and (= k ard-slots) (= (aref *ard-on* i) 0)) (setq k i)))
    (when (< k ard-slots)
      (setf (aref *ard-rate* k) rate (aref *ard-frame* k) frame (aref *ard-buffers* k) buffers
            (aref *ard-nvoices* k) voices (aref *ard-nmix* k) (+ submixes 1) (aref *ard-nsinks* k) sinks
            (aref *ard-neffects* k) (min effects ard-effects)
            (aref *ard-rev* k) 0 (aref *ard-device* k) 0 (aref *ard-nsplit* k) 0 (aref *ard-ndest* k) 0)
      ;; without both, no splitter is used
      (when (and (/= splitters 0) (/= dests 0))
        (let* ((ns (min splitters ard-split-max)) (nd (min dests ard-dest-max))
               (sb (ard-pool-at k ns 0)) (db (ard-pool-at k nd 1)))
          (declare (type u32 ns nd sb db))
          (if (or (= sb ard-split-max) (= db ard-dest-max))
              (ipc-say 1 "audren: no room for " (udec ns) " splitters and " (udec nd)
                       " destinations: the renderer has none")
              (setf (aref *ard-sbase* k) sb (aref *ard-nsplit* k) ns (aref *ard-dbase* k) db (aref *ard-ndest* k) nd))))
      (setf (aref *ard-on* k) 1)
      (dotimes (i ard-voices)
        (ard-voice-zero (+ (* k ard-voices) i))
        (ard-chan-zero (+ (* k ard-voices) i)))
      (dotimes (i ard-mixes)
        (let ((m (+ (* k ard-mixes) i)))
          (declare (type u32 m))
          (setf (aref *am-in-use* m) 0 (aref *am-volume* m) 0.0 (aref *am-buffers* m) 0 (aref *am-dest* m) 0
                (aref *am-dest-split* m) 0 (aref *am-offset* m) 0 (aref *am-distance* m) 0)
          (dotimes (j 576) (setf (aref *am-vol* (+ (* m 576) j)) 0.0))))
      (dotimes (i ard-effects) (ard-effect-zero (+ (* k ard-effects) i)))
      (dotimes (i ard-sinks)
        (let ((x (+ (* k ard-sinks) i)))
          (declare (type u32 x))
          (setf (aref *ak-type* x) 0 (aref *ak-in-use* x) 0 (aref *ak-pos* x) 0 (aref *ak-last* x) 0
                (aref *ak-last2* x) 0)
          (dotimes (j #x120) (setf (aref *ak-p* (+ (* x #x120) j)) 0))))
      (dotimes (i (aref *ard-nsplit* k))
        (setf (aref *asp-head* (+ (aref *ard-sbase* k) i)) -1 (aref *asp-count* (+ (aref *ard-sbase* k) i)) 0))
      (dotimes (i (aref *ard-ndest* k))
        (let ((d (+ (aref *ard-dbase* k) i)))
          (declare (type u32 d))
          (setf (aref *ad-mix* d) ard-unused-mix (aref *ad-next* d) -1 (aref *ad-in-use* d) 0 (aref *ad-need* d) 0)
          (dotimes (j ard-outs)
            (setf (aref *ad-vol* (+ (* d ard-outs) j)) 0.0 (aref *ad-prev* (+ (* d ard-outs) j)) 0.0)))))
    k))

(defun ard-effect-zero (e)
  "effect E (an index) as a new renderer has it: no type, its state zero"
  (declare (type u32 e))
  (setf (aref *ae-type* e) 0 (aref *ae-on* e) 0 (aref *ae-fresh* e) 0 (aref *ae-mix* e) 0 (aref *ae-order* e) 0
        (aref *ae-line* e) 0 (aref *ae-line-n* e) 0 (aref *ae-each* e) 0)
  (dotimes (j ard-fx-p) (setf (aref *ae-p* (+ (* e ard-fx-p) j)) 0))
  (ard-fx-bq-zero e)
  nil)

(defun ard-fx-bq-zero (e)
  "the biquad states of effect E zero"
  (declare (type u32 e))
  (dotimes (ch ard-chans)
    (let ((b (+ ard-fx-bq (* e ard-chans) ch)))
      (declare (type u32 b))
      (setf (aref *ac-bq-x1* b) 0d0 (aref *ac-bq-x2* b) 0d0 (aref *ac-bq-y1* b) 0d0 (aref *ac-bq-y2* b) 0d0
            (aref *ac-bq-s0* b) 0 (aref *ac-bq-s1* b) 0)))
  nil)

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
        (aref *av-data* v) 0 (aref *av-data-size* v) 0 (aref *av-prev-volume* v) 0.0)
  (dotimes (c ard-chans) (setf (aref *av-res* (+ (* v ard-chans) c)) 0))
  (dotimes (f 2) (setf (aref *av-bq-on* (+ (* v 2) f)) 0 (aref *av-bq-was-on* (+ (* v 2) f)) 0))
  (dotimes (j 6) (setf (aref *av-bq-b* (+ (* v 6) j)) 0.0))
  (dotimes (j 4) (setf (aref *av-bq-a* (+ (* v 4) j)) 0.0))
  (dotimes (w ard-waves)
    (let ((x (+ (* v ard-waves) w)))
      (declare (type u32 x))
      (setf (aref *aw-addr* x) 0 (aref *aw-size* x) 0 (aref *aw-ctx* x) 0 (aref *aw-ctx-size* x) 0
            (aref *aw-start* x) 0 (aref *aw-end* x) 0 (aref *aw-loop-start* x) 0 (aref *aw-loop-end* x) 0
            (aref *aw-loop-count* x) 0 (aref *aw-loop* x) 0 (aref *aw-ended* x) 0 (aref *aw-sent* x) 0)))
  nil)

(defun ard-chan-clean (c)
  "voice channel C as at the first frame of its voice: what the DSP keeps of it zero, its send volumes kept and the
   last frame's the same, so they do not ramp"
  (declare (type u32 c))
  (dotimes (w ard-waves) (setf (aref *ac-valid* (+ (* c ard-waves) w)) 0))
  (setf (aref *ac-index* c) 0 (aref *ac-consumed* c) 0 (aref *ac-offset* c) 0 (aref *ac-played* c) 0
        (aref *ac-fraction* c) 0 (aref *ac-loop-count* c) 0 (aref *ac-adpcm-header* c) 0 (aref *ac-yn0* c) 0
        (aref *ac-yn1* c) 0)
  (dotimes (j ard-history) (setf (aref *ac-history* (+ (* c ard-history) j)) 0))
  (dotimes (f 2)
    (let ((b (+ (* c 2) f)))
      (declare (type u32 b))
      (setf (aref *ac-bq-x1* b) 0d0 (aref *ac-bq-x2* b) 0d0 (aref *ac-bq-y1* b) 0d0 (aref *ac-bq-y2* b) 0d0
            (aref *ac-bq-s0* b) 0 (aref *ac-bq-s1* b) 0)))
  (dotimes (j ard-outs) (setf (aref *ac-prev-mix* (+ (* c ard-outs) j)) (aref *ac-mix* (+ (* c ard-outs) j))))
  nil)

(defun ard-chan-zero (c)
  (declare (type u32 c))
  (setf (aref *ac-in-use* c) 0)
  (dotimes (j ard-outs) (setf (aref *ac-mix* (+ (* c ard-outs) j)) 0.0))
  (ard-chan-clean c))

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
      ;; the biquads: enabled 0, Q14 b 2 and a 8; V2's floats b 4 and a 0x10
      (dotimes (f 2)
        (let ((bq (+ vi #x24 (* f (if (= v2 1) #x18 #xC)))))
          (declare (type u64 bq))
          (setf (aref *av-bq-on* (+ (* v 2) f)) (wr8 bq))
          (dotimes (j 3)
            (setf (aref *av-bq-b* (+ (* v 6) (* f 3) j))
                  (if (= v2 1) (bits-f32 (wr32 (+ bq 4 (* j 4))))
                      (/ (float (sext 16 (ard-r16 (+ bq 2 (* j 2)))) 1.0) 16384.0))))
          (dotimes (j 2)
            (setf (aref *av-bq-a* (+ (* v 4) (* f 2) j))
                  (if (= v2 1) (bits-f32 (wr32 (+ bq #x10 (* j 4))))
                      (/ (float (sext 16 (ard-r16 (+ bq 8 (* j 2)))) 1.0) 16384.0))))))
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

;;; ---- the rest of the update (ScarletNX's audren_state_update and update_splitters) ------------------

(defun ard-splitters (k p size revn)
  "slot K's splitters from the section at P of SIZE bytes: a header 'SNDH', infos 'SNDI', destinations 'SNDD'"
  (declare (type u32 k size revn) (type u64 p))
  (let ((nsplit (aref *ard-nsplit* k)) (ndest (aref *ard-ndest* k))
        (sb (aref *ard-sbase* k)) (db (aref *ard-dbase* k)) (off #x20))
    (declare (type u32 nsplit ndest sb db) (type u64 off))
    (when (and (/= nsplit 0) (>= revn 2) (>= size #x20) (= (wr32 p) #x48444E53))
      (let ((ninfo (wr32 (+ p 4))) (ndata (wr32 (+ p 8))))
        (declare (type u32 ninfo ndata))
        (block infos
          (dotimes (i ninfo)
            (when (or (> (+ off #x10) size) (/= (wr32 (+ p off)) #x49444E53)) (return-from infos))
            (let* ((id (wr32 (+ p off 4))) (listed (wr32 (+ p off #xC))) (n listed) (last -1))
              (declare (type u32 id listed n) (type s32 last))
              (when (or (>= id nsplit) (> (+ off #x1C (* listed 4)) size)) (return-from infos))
              ;; the old chain undone
              (let ((sp (+ sb id)))
                (declare (type u32 sp))
                (dotimes (j ndest)
                  (when (>= (aref *asp-head* sp) 0)
                    (let ((h (+ db (aref *asp-head* sp))))
                      (declare (type u32 h))
                      (setf (aref *asp-head* sp) (aref *ad-next* h) (aref *ad-next* h) -1))))
                (setf (aref *asp-head* sp) -1 (aref *asp-count* sp) 0)
                (when (and (< revn 5) (> n (floor ndest nsplit))) (setq n (floor ndest nsplit))) ; fixed in REV5
                (block dests
                  (dotimes (j n)
                    (let ((d (wr32 (+ p off #x10 (* j 4)))))
                      (declare (type u32 d))
                      (when (>= d ndest) (return-from dests))
                      (if (< last 0)
                          (setf (aref *asp-head* sp) d)
                          (setf (aref *ad-next* (+ db last)) d))
                      (setf (aref *ad-next* (+ db d)) -1 last d
                            (aref *asp-count* sp) (+ (aref *asp-count* sp) 1))))))
              (setq off (+ off #x1C (* listed 4))))))
        (let* ((dsize (cond ((>= revn 15) #xA8) ((>= revn 12) #x90) (t #x70)))
               (use (cond ((>= revn 15) #x9C) ((>= revn 12) #x84) (t #x6C))))
          (declare (type u32 dsize use))
          (block datas
            (dotimes (i ndata)
              (when (or (> (+ off dsize) size) (/= (wr32 (+ p off)) #x44444E53)) (return-from datas))
              (let ((id (wr32 (+ p off 4))))
                (declare (type u32 id))
                (when (>= id ndest) (return-from datas))
                (let ((d (+ db id)) (on (wr8 (+ p off use))))
                  (declare (type u32 d on))
                  (setf (aref *ad-mix* d) (wr32 (+ p off #x68)))
                  (dotimes (j ard-outs)
                    (setf (aref *ad-vol* (+ (* d ard-outs) j)) (bits-f32 (wr32 (+ p off 8 (* j 4))))))
                  (when (and (= (aref *ad-in-use* d) 0) (/= on 0)) ; newly in use: no ramp
                    (dotimes (j ard-outs)
                      (setf (aref *ad-prev* (+ (* d ard-outs) j)) (aref *ad-vol* (+ (* d ard-outs) j))))
                    (setf (aref *ad-need* d) 0))
                  (setf (aref *ad-in-use* d) on)))
              (setq off (+ off dsize))))))))
  nil)

(defun ard-begin (k rev splitters size)
  "the start of an update of slot K that fits its output: its revision, and its splitters from the section at
   SPLITTERS of SIZE bytes"
  (declare (type u32 k rev size) (type u64 splitters))
  (setf (aref *ard-rev* k) rev)
  (ard-splitters k splitters size (ard-rev-number rev))
  nil)

(defun ard-rev-number (rev)
  "the number in a revision, 'REV' and '0' + n, 0 below '0'"
  (declare (type u32 rev))
  (let ((c (ldb (byte 8 24) rev))) (declare (type u32 c)) (if (< c #x30) 0 (- c #x30))))

(defun ard-res-update (k i r)
  "voice channel resource I of slot K from the VoiceChannelResource at R: in use 0x64, send volumes 4"
  (declare (type u32 k i) (type u64 r))
  (let ((c (+ (* k ard-voices) i)))
    (declare (type u32 c))
    (setf (aref *ac-in-use* c) (wr8 (+ r #x64)))
    (when (/= (aref *ac-in-use* c) 0)
      (dotimes (j ard-outs) (setf (aref *ac-mix* (+ (* c ard-outs) j)) (bits-f32 (wr32 (+ r 4 (* j 4))))))))
  nil)

(defun ard-mix-update (k id mi)
  "mix ID of slot K from the MixInParameter at MI: volume 0, buffers 8, in use 0xC, matrix 0x24, destination
   0x924 and its splitter 0x928"
  (declare (type u32 k id) (type u64 mi))
  (let ((m (+ (* k ard-mixes) id)))
    (declare (type u32 m))
    (setf (aref *am-in-use* m) (wr8 (+ mi #xC)) (aref *am-volume* m) (bits-f32 (wr32 mi))
          (aref *am-buffers* m) (min ard-outs (wr32 (+ mi 8)))
          (aref *am-dest* m) (wr32 (+ mi #x924)) (aref *am-dest-split* m) (wr32 (+ mi #x928)))
    (dotimes (j 576) (setf (aref *am-vol* (+ (* m 576) j)) (bits-f32 (wr32 (+ mi #x24 (* j 4)))))))
  nil)

(defun ard-mixes-update (k mixes size revn)
  "slot K's mixes from the section at MIXES of SIZE bytes (checked): before REV7 entry i is mix i, from it a header
   of 32 bytes with the count, and each entry names its mix (one past the opened ones is skipped)"
  (declare (type u32 k size revn) (type u64 mixes))
  (let ((n (if (>= revn 7) (wr32 (+ mixes 4)) (floor size #x930))) (at (if (>= revn 7) (+ mixes #x20) mixes)))
    (declare (type u32 n) (type u64 at))
    (when (and (> n (aref *ard-nmix* k)) (ipc-say-once #x41520003))
      (ipc-say 1 "audren: an update holds " (udec n) " mixes, the renderer opened " (udec (aref *ard-nmix* k))))
    (dotimes (i n)
      (let* ((mi (+ at (* i #x930))) (id (if (>= revn 7) (wr32 (+ mi #x10)) i)))
        (declare (type u64 mi) (type u32 id))
        (if (< id (aref *ard-nmix* k))
            (ard-mix-update k id mi)
            (when (and (>= revn 7) (ipc-say-once #x41520004))
              (ipc-say 1 "audren: the update of mix " (udec id) " is skipped: the renderer opened "
                       (udec (aref *ard-nmix* k)) " mixes"))))))
  nil)

(defun ard-sink-update (k i si so)
  "sink I of slot K from the SinkInParameter at SI: type 0, in use 1, its parameters from 0x20. Its out at SO: a
   circular buffer's write offset two frames before"
  (declare (type u32 k i) (type u64 si so))
  (let ((x (+ (* k ard-sinks) i)))
    (declare (type u32 x))
    (setf (aref *ak-type* x) (wr8 si) (aref *ak-in-use* x) (wr8 (+ si 1)))
    (dotimes (j #x120) (setf (aref *ak-p* (+ (* x #x120) j)) (wr8 (+ si #x20 j))))
    (ww32 so (aref *ak-last2* x)))
  nil)

(defmacro ard-fx (e o) `(aref *ae-p* (+ (* ,e ard-fx-p) ,o)))
(defmacro ard-fx16 (e o) `(logior (ard-fx ,e ,o) (ash (ard-fx ,e (+ ,o 1)) 8)))
(defmacro ard-fx32 (e o)
  `(logior (ard-fx ,e ,o) (ash (ard-fx ,e (+ ,o 1)) 8) (ash (ard-fx ,e (+ ,o 2)) 16) (ash (ard-fx ,e (+ ,o 3)) 24)))
(defmacro ard-fx64 (e o) `(logior (ard-fx32 ,e ,o) (ash (ard-fx32 ,e (+ ,o 4)) 32)))

(defun ard-channels-ok (c)
  "C is a channel count that a delay or a reverb takes"
  (declare (type u32 c))
  (or (= c 1) (= c 2) (= c 4) (= c 6)))

(defun ard-stateful-at (type)
  "where an effect of TYPE keeps its parameter state, for the types that take it as Eden's DelayInfo::Update does,
   else 0"
  (declare (type u32 type))
  (cond ((= type ard-fx-delay) #x34) ((= type ard-fx-reverb) #x40) ((= type ard-fx-i3dl2) #x48) (t 0)))

(defun ard-effect-stateful (e ei at)
  "effect E (a delay or a reverb) from the EffectInParameter at EI, its parameter state at AT: an invalid input
   channel count takes nothing, an invalid output count takes the input count and keeps the state, and a state
   that is not updated is kept (Eden's DelayInfo::Update)"
  (declare (type u32 e at) (type u64 ei))
  (let ((in (+ ei #x20)))
    (declare (type u64 in))
    (when (ard-channels-ok (ard-r16 (+ in #xC)))
      (let ((old (ard-fx e at)) (count-ok (ard-channels-ok (ard-r16 (+ in #xE)))))
        (declare (type u32 old))
        (setf (aref *ae-on* e) (wr8 (+ ei 2)) (aref *ae-mix* e) (wr32 (+ ei 4)) (aref *ae-order* e) (wr32 (+ ei #x18)))
        (dotimes (j ard-fx-p) (setf (ard-fx e j) (wr8 (+ in j))))
        (unless count-ok (setf (ard-fx e #xE) (wr8 (+ in #xC)) (ard-fx e #xF) (wr8 (+ in #xD))))
        (when (or (not count-ok) (/= old ard-param-updated)) (setf (ard-fx e at) old))
        (when (/= (wr8 (+ ei 1)) 0) (setf (ard-fx e at) ard-param-initialized)))))
  nil)

(defun ard-effect-update (k i ei revn)
  "effect I of slot K from the EffectInParameter at EI: type 0, is_new 1, enabled 2, mix 4, process order 0x18, its
   own parameters from 0x20. Another type in the slot starts from nothing (Eden's ResetEffect). A compressor before
   revision 9 takes no update, as in Eden"
  (declare (type u32 k i revn) (type u64 ei))
  (when (< i (aref *ard-neffects* k))
    (let* ((e (+ (* k ard-effects) i)) (type (wr8 ei)) (at (ard-stateful-at type)))
      (declare (type u32 e type at))
      (when (/= (aref *ae-type* e) type)
        (dotimes (j ard-fx-p) (setf (ard-fx e j) 0))
        (setf (aref *ae-on* e) 0 (aref *ae-mix* e) ard-unused-mix (aref *ae-line-n* e) 0 (aref *ae-each* e) 0)
        (ard-fx-bq-zero e))
      (when (or (/= (wr8 (+ ei 1)) 0) (/= (aref *ae-type* e) type)) (setf (aref *ae-fresh* e) 1))
      (setf (aref *ae-type* e) type)
      (cond ((/= at 0) (ard-effect-stateful e ei at))
            ((and (= type ard-fx-compressor) (< revn 9)) nil)
            (t
             (setf (aref *ae-on* e) (wr8 (+ ei 2)) (aref *ae-mix* e) (wr32 (+ ei 4))
                   (aref *ae-order* e) (wr32 (+ ei #x18)))
             (dotimes (j ard-fx-p) (setf (ard-fx e j) (wr8 (+ ei #x20 j))))))))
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
        (dotimes (ch n) (ard-chan-clean (ard-chan k v ch)))
        (setf (aref *av-prev-volume* v) (aref *av-volume* v) (aref *av-fresh* v) 0))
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
             (setf (aref *ac-offset* c) 0 (aref *ac-played* c) 0 (aref *ac-fraction* c) 0
                   (aref *ac-adpcm-header* c) 0 (aref *ac-yn0* c) 0 (aref *ac-yn1* c) 0)
             (dotimes (j ard-history) (setf (aref *ac-history* (+ (* c ard-history) j)) 0))))
         (setf (aref *av-play* v) ard-stopped)
         (setq ok nil))
        (t (setq ok nil))))
    ok))


;;; ---- decode (ScarletNX's decode_pcm and decode_adpcm) -------------------------------------------------

(defmacro ard-w16 (a v) `(wmem-write 16 (ldb (byte +aspace-bits+ 0) ,a) ,v))

(defun ard-rint (x)
  "X to the nearest integer, a tie to the even one (lrintf in the default rounding)"
  (declare (type single-float x))
  (let* ((f (floor x)) (d (- x (float f 1.0))))
    (declare (type s64 f) (type single-float d))
    (cond ((> d 0.5) (+ f 1)) ((< d 0.5) f) ((= (logand f 1) 0) f) (t (+ f 1)))))

(defun ard-sat16 (x)
  "X as a 16-bit sample, rounded and saturated"
  (declare (type single-float x))
  (cond ((>= x 32767.0) 32767) ((<= x -32768.0) -32768) (t (ard-rint x))))

(defun ard-sat32 (x)
  (declare (type single-float x))
  (cond ((>= x 2147483520.0) 2147483647) ((<= x -2147483648.0) -2147483648) (t (ard-rint x))))

(defun ard-pcm (v x ch st en offset want at)
  "channel CH of voice V's samples of PCM16 or float from wave buffer X, from OFFSET past ST, before EN, WANT at
   most, into the decoded samples at AT -> how many"
  (declare (type u32 v x ch offset want at) (type s32 st en))
  (if (or (= (aref *aw-addr* x) 0) (= (aref *aw-size* x) 0) (>= st en))
      0
      (let* ((n (min want (wrap 32 (- (- en st) offset))))
             (f32 (= (aref *av-format* v) ard-pcmf32))
             (bytes (if f32 4 2))
             (chans (aref *av-channels* v))
             (first (wrap 64 (* (wrap 64 (sext 32 (wrap 32 (+ st offset)))) chans bytes))))
        (declare (type u32 n bytes chans) (type u64 first))
        (if (> (wrap 64 (+ first (* n chans bytes))) (aref *aw-size* x))
            0
            (let ((src (wrap 64 (+ (aref *aw-addr* x) first))))
              (declare (type u64 src))
              (dotimes (i n)
                (let ((a (wrap 64 (+ src (* (+ (* i chans) ch) bytes)))))
                  (declare (type u64 a))
                  (setf (aref *ard-temp* (+ at i))
                        (if f32
                            (ard-sat16 (* (bits-f32 (wr32 a)) 32767.0))
                            (sext 16 (ard-r16 a))))))
              n)))))

(defun ard-adpcm (v c x st en offset want at)
  "voice V's samples of DSP-ADPCM from wave buffer X for voice channel C (its decoder's header and last two
   samples), from OFFSET past ST, before EN, WANT at most, into the decoded samples at AT -> how many. 8-byte
   frames: a header (scale, coefficient pair) and 14 four-bit codes, predicted from the last two samples with the
   voice's 8 coefficient pairs"
  (declare (type u32 v c x offset want at) (type s32 st en))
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
                   (wb (wrap 64 (+ (aref *aw-addr* x) (floor pos 2))))
                   (coef (aref *av-data* v))
                   (header (aref *ac-adpcm-header* c))
                   (scale (logand header #xF))
                   (ci (logand (ash header -4) 7))
                   (c0 (sext 16 (ard-r16 (+ coef (* ci 4)))))
                   (c1 (sext 16 (ard-r16 (+ coef (* ci 4) 2))))
                   (yn0 (aref *ac-yn0* c)) (yn1 (aref *ac-yn1* c))
                   (ri 0) (wi 0))
              (declare (type u32 left in-frame pos header scale ci wi) (type u64 avail wb coef ri)
                       (type s32 c0 c1 yn0 yn1))
              (macrolet ((sample (code)
                           `(let ((smp (ash (+ (* (* ,code (ash 1 scale)) 2048) #x400 (* c0 yn0) (* c1 yn1)) -11)))
                              (declare (type s64 smp))
                              (setq smp (max -32768 (min 32767 smp)) yn1 yn0 yn0 smp)
                              (setf (aref *ard-temp* (+ at wi)) smp)
                              (setq wi (+ wi 1))))
                         (nib (x) `(let ((b ,x)) (declare (type u32 b)) (if (logbitp 3 b) (- b 16) b))))
                (tagbody
                 top
                   (when (= left 0) (go done))
                   (when (= (mod pos 16) 0)                ; a frame's header, then its 14 samples when all are there
                     (when (>= ri avail) (go done))
                     (setq header (wr8 (+ wb ri)) ri (+ ri 1))
                     (setq scale (logand header #xF) ci (logand (ash header -4) 7)
                           c0 (sext 16 (ard-r16 (+ coef (* ci 4)))) c1 (sext 16 (ard-r16 (+ coef (* ci 4) 2)))
                           pos (wrap 32 (+ pos 2)))
                     (when (and (>= left 14) (<= (+ ri 7) avail))
                       (dotimes (j 7)
                         (let ((b (wr8 (+ wb ri j))))
                           (declare (type u32 b))
                           (sample (nib (ash b -4)))
                           (sample (nib (logand b #xF)))))
                       (setq ri (+ ri 7) pos (wrap 32 (+ pos 14)) left (- left 14))
                       (go top)))
                   (when (>= ri avail) (go done))
                   (let ((code (wr8 (+ wb ri))))
                     (declare (type u32 code))
                     (if (logbitp 0 pos)
                         (setq code (logand code #xF) ri (+ ri 1))
                         (setq code (ash code -4)))
                     (sample (nib code)))
                   (setq pos (wrap 32 (+ pos 1)) left (- left 1))
                   (go top)
                 done))
              (setf (aref *ac-adpcm-header* c) header (aref *ac-yn0* c) yn0 (aref *ac-yn1* c) yn1)
              wi)))))

;;; ---- the resampler (ScarletNX's make_lut and resample) -----------------------------------------------

;; the polyphase tables in Q15, made when this file expands: 128 phases of 4 taps (default quality) or 8 (high
;; quality). Row p, tap k is sample n = 128 k + 127 - p of a windowed sinc of 128 * taps points. Each table is a
;; cutoff, a gain and a window, Hamming (0.54) or Kaiser (beta), fitted by ScarletNX to the console's tables as
;; Eden carries them
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ard-bessel-i0 (x)
    (let ((sum 1d0) (term 1d0))
      (loop for k from 1 below 64 while (> term (* 1d-17 sum))
            do (setq term (* term (/ (* (/ x 2) (/ x 2)) (* (float k 1d0) k))) sum (+ sum term)))
      sum))
  (defun ard-make-lut (taps cutoff gain hamming beta)
    (let ((n-all (* 128 taps)) (pi-d 3.14159265358979323846d0))
      (loop for p below 128
            append (loop for k below taps
                         collect (let* ((n (+ (* 128 k) (- 127 p)))
                                        (tt (/ (- n (/ (- n-all 1) 2d0)) 128d0))
                                        (x (* (* pi-d cutoff) tt))
                                        (u (- (/ (* 2d0 n) (- n-all 1)) 1d0))
                                        (w (if (> hamming 0)
                                               (- hamming (* (- 1 hamming) (cos (/ (* (* 2 pi-d) n) (- n-all 1)))))
                                               (/ (ard-bessel-i0 (* beta (sqrt (max 0d0 (- 1 (* u u))))))
                                                  (ard-bessel-i0 beta)))))
                                   (round (* (* (* gain cutoff) (if (= x 0) 1d0 (/ (sin x) x))) w))))))))

(defmacro ard-define-luts ()
  `(progn
     (declaim (type (simple-array s32 (1536)) *ard-lut4*) (type (simple-array s32 (3072)) *ard-lut8*))
     ;; ratios over 1.3, up to 1 (the pass-through one), between
     (defparameter *ard-lut4*
       (make-array 1536 :element-type 's32
                        :initial-contents ',(append (ard-make-lut 4 0.499991d0 38852.97d0 0.54d0 0d0)
                                                    (ard-make-lut 4 0.999998d0 32640.38d0 0.54d0 0d0)
                                                    (ard-make-lut 4 0.752909d0 34914.86d0 0d0 7.02743d0))))
     ;; the cutoffs 0.5, 0.75 and 1 (up to 1) times 1024 / 1023
     (defparameter *ard-lut8*
       (make-array 3072 :element-type 's32
                        :initial-contents ',(append (ard-make-lut 8 (/ (* 0.5d0 1024) 1023) 32740.59d0 0d0 5.9d0)
                                                    (ard-make-lut 8 (/ (* 0.75d0 1024) 1023) 32787.99d0 0d0 5.9d0)
                                                    (ard-make-lut 8 (/ 1024d0 1023) 32735.86d0 0d0 5.9d0))))))
(ard-define-luts)

(defmacro ard-tap (table i) `(/ (float (aref ,table ,i) 1.0) 32768.0))

(defun ard-resample (out ratio c n quality)
  "N samples at OUT of the frame's buffers from the decoded samples, stepping RATIO (Q15) from voice channel C's
   fraction, which moves: 4 taps (a default quality), 8 (high quality, 1) or the nearest sample (low, 2). A ratio up
   to 1 takes the pass-through table"
  (declare (type u32 out c n quality) (type s64 ratio))
  (let ((ri 0) (f (aref *ac-fraction* c)))
    (declare (type u32 ri) (type s64 f))
    (dotimes (i n)
      (setf (aref *ard-buf* (+ out i))
            (cond ((= quality 2)
                   (float (aref *ard-temp* (+ ri (if (>= f #x4000) 1 0))) 1.0))
                  ((= quality 1)
                   (let ((tb (cond ((<= ratio #x8000) 2048) ((< ratio 42598) 1024) (t 0)))
                         (acc 0.0))
                     (declare (type u32 tb) (type single-float acc))
                     (let ((kk (+ tb (logand (ash (ash f -8) 3) 1023))))
                       (declare (type u32 kk))
                       (dotimes (j 8)
                         (setq acc (+ acc (* (float (aref *ard-temp* (+ ri j)) 1.0) (ard-tap *ard-lut8* (+ kk j)))))))
                     (float (floor acc) 1.0)))
                  (t
                   (let* ((tb (cond ((<= ratio #x8000) 512) ((< ratio 42598) 1024) (t 0)))
                          (kk (+ tb (logand (ash (ash f -8) 2) 511))))
                     (declare (type u32 tb kk))
                     (float (floor (+ (+ (+ (* (float (aref *ard-temp* ri) 1.0) (ard-tap *ard-lut4* kk))
                                            (* (float (aref *ard-temp* (+ ri 1)) 1.0) (ard-tap *ard-lut4* (+ kk 1))))
                                         (* (float (aref *ard-temp* (+ ri 2)) 1.0) (ard-tap *ard-lut4* (+ kk 2))))
                                      (* (float (aref *ard-temp* (+ ri 3)) 1.0) (ard-tap *ard-lut4* (+ kk 3)))))
                            1.0)))))
      (setq f (+ f ratio) ri (+ ri (ash f -15)) f (logand f #x7FFF)))
    (setf (aref *ac-fraction* c) f))
  nil)

;;; ---- a voice in a frame (ScarletNX's voice_channel, end_wave, biquad and play_voice) ---------------------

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

(defun ard-channel (k v ch out)
  "channel CH of voice V (an index) of slot K for a frame, into the frame's buffers at OUT: the samples that it
   reads from its wave buffers in ring order from the one it reads, decoded and resampled to the renderer's rate
   (ScarletNX's voice_channel, Eden's DecodeFromWaveBuffers)"
  (declare (type u32 k v ch out))
  (let* ((c (ard-chan k v ch))
         (n (aref *ard-frame* k))
         (taps (if (= (aref *av-quality* v) 1) 8 4))
         (ratio (ard-ratio k v))
         (need (ash (+ (aref *ac-fraction* c) (* n ratio)) -15))
         (pos taps)
         (read 0))
    (declare (type u32 c n taps pos read) (type s64 ratio need))
    (if (> (+ need taps) ard-temp)                    ; more than a frame can decode: silence, the state kept
        (dotimes (i n) (setf (aref *ard-buf* (+ out i)) 0.0))
        (progn
          (dotimes (j taps) (setf (aref *ard-temp* j) (aref *ac-history* (+ (* c ard-history) j))))
          (tagbody
           top
             (when (>= read need) (go done))
             (when (= (aref *ac-valid* (+ (* c ard-waves) (aref *ac-index* c))) 0) (go done)) ; starved
             (let* ((x (+ (* v ard-waves) (aref *ac-index* c)))
                    (format (aref *av-format* v)))
               (declare (type u32 x format))
               ;; an ADPCM buffer's context at its start: the header and the last two samples
               (when (and (= (aref *ac-offset* c) 0) (= format ard-adpcm) (/= (aref *aw-ctx* x) 0)
                          (>= (aref *aw-ctx-size* x) 6))
                 (setf (aref *ac-adpcm-header* c) (ard-r16 (aref *aw-ctx* x))
                       (aref *ac-yn0* c) (sext 16 (ard-r16 (+ (aref *aw-ctx* x) 2)))
                       (aref *ac-yn1* c) (sext 16 (ard-r16 (+ (aref *aw-ctx* x) 4)))))
               (let* ((looped (and (/= (aref *aw-loop* x) 0) (> (aref *ac-loop-count* c) 0)
                                   (< (aref *aw-loop-start* x) (aref *aw-loop-end* x))))
                      (st (if looped (aref *aw-loop-start* x) (aref *aw-start* x)))
                      (en (if looped (aref *aw-loop-end* x) (aref *aw-end* x)))
                      (want (- need read))
                      (got (cond ((or (= format ard-pcm16) (= format ard-pcmf32))
                                  (ard-pcm v x ch st en (aref *ac-offset* c) want pos))
                                 ((= format ard-adpcm) (ard-adpcm v c x st en (aref *ac-offset* c) want pos))
                                 (t (when (ipc-say-once #x41520002)
                                      (ipc-say 1 "audren: voice sample format " (udec format)
                                               " is not decoded: the voice is silent"))
                                    0))))
                 (declare (type u32 want got) (type s32 st en))
                 (setf (aref *ac-played* c) (wrap 64 (+ (aref *ac-played* c) got))
                       (aref *ac-offset* c) (wrap 32 (+ (aref *ac-offset* c) got)))
                 (setq read (+ read got) pos (+ pos got))
                 (when (and (/= got 0) (< (aref *ac-offset* c) (wrap 32 (- en st)))) (go top))
                 (setf (aref *ac-offset* c) 0)
                 (if (/= (aref *aw-loop* x) 0)
                     (progn
                       (setf (aref *ac-loop-count* c) (sext 32 (+ (aref *ac-loop-count* c) 1)))
                       (when (and (>= (aref *aw-loop-count* x) 0)
                                  (or (> (aref *ac-loop-count* c) (aref *aw-loop-count* x)) (= got 0)))
                         (ard-end-wave c x))
                       (when (= got 0) (go done))
                       (when (logbitp 0 (aref *av-flags* v)) (setf (aref *ac-played* c) 0))) ; from the loop
                     (ard-end-wave c x))))
             (go top)
           done)
          ;; the samples the buffers did not give are 0; the resampler's last samples kept for the next frame
          (loop for j from pos below (+ taps need) do (setf (aref *ard-temp* j) 0))
          (ard-resample out ratio c n (aref *av-quality* v))
          (dotimes (j taps) (setf (aref *ac-history* (+ (* c ard-history) j)) (aref *ard-temp* (+ need j)))))))
  nil)

(defun ard-biquad (out n b0 b1 b2 a0 a1 b float-processing)
  "the N samples at OUT through a biquad of coefficients B0 B1 B2 A0 A1, with the state B: in doubles from revision
   7, else in Q14 rounded at bit 14 (Eden's BiquadFilterCommand)"
  (declare (type u32 out n b float-processing) (type single-float b0 b1 b2 a0 a1))
  (progn
    (if (= float-processing 1)
        (let ((db0 (float b0 1d0)) (db1 (float b1 1d0)) (db2 (float b2 1d0)) (da0 (float a0 1d0))
              (da1 (float a1 1d0)))
          (declare (type double-float db0 db1 db2 da0 da1))
          (dotimes (i n)
            (let* ((in (float (aref *ard-buf* (+ out i)) 1d0))
                   (y (+ (+ (+ (+ (* in db0) (* (aref *ac-bq-x1* b) db1)) (* (aref *ac-bq-x2* b) db2))
                            (* (aref *ac-bq-y1* b) da0))
                         (* (aref *ac-bq-y2* b) da1))))
              (declare (type double-float in y))
              (setf (aref *ard-buf* (+ out i))
                    (float (truncate (cond ((>= y 2147483647d0) 2147483647d0) ((<= y -2147483648d0) -2147483648d0)
                                           (t y)))
                           1.0)
                    (aref *ac-bq-x2* b) (aref *ac-bq-x1* b) (aref *ac-bq-x1* b) in
                    (aref *ac-bq-y2* b) (aref *ac-bq-y1* b) (aref *ac-bq-y1* b) y))))
        (let ((qb0 (truncate (* b0 16384.0))) (qb1 (truncate (* b1 16384.0))) (qb2 (truncate (* b2 16384.0)))
              (qa0 (truncate (* a0 16384.0))) (qa1 (truncate (* a1 16384.0))))
          (declare (type s64 qb0 qb1 qb2 qa0 qa1))
          (dotimes (i n)
            (let* ((in (ard-sat32 (aref *ard-buf* (+ out i))))
                   (acc (sext 64 (+ (* in qb0) (aref *ac-bq-s0* b))))
                   (y (max -2147483648 (min 2147483647 (ash (+ acc 8192) -14)))))
              (declare (type s64 in acc y))
              (setf (aref *ard-buf* (+ out i)) (float y 1.0)
                    (aref *ac-bq-s0* b) (sext 64 (+ (aref *ac-bq-s1* b) (* qb1 in) (* qa0 y)))
                    (aref *ac-bq-s1* b) (sext 64 (+ (* qb2 in) (* qa1 y)))))))))
  nil)

(defun ard-mix (k id) (declare (type u32 k id)) (+ (* k ard-mixes) id))

(defun ard-split-dest (k sp i)
  "destination I of splitter SP of slot K -> its index in the pool, or -1 past the last"
  (declare (type u32 k sp i))
  (if (or (>= sp (aref *ard-nsplit* k)) (>= i (aref *asp-count* (+ (aref *ard-sbase* k) sp))))
      -1
      (let ((d (aref *asp-head* (+ (aref *ard-sbase* k) sp))))
        (declare (type s32 d))
        (dotimes (j i) (when (>= d 0) (setq d (aref *ad-next* (+ (aref *ard-dbase* k) d)))))
        (if (>= d 0) (+ (aref *ard-dbase* k) d) -1))))

(defmacro ard-each-dest ((d j k sp start step) &body body)
  "BODY for each destination D (in the pool) of splitter SP of slot K, J its number from START by STEP"
  `(let* ((,j ,start) (,d (ard-split-dest ,k ,sp ,j)))
     (declare (type u32 ,j) (type s32 ,d))
     (loop while (>= ,d 0)
           do (progn ,@body)
              (setq ,j (+ ,j ,step) ,d (ard-split-dest ,k ,sp ,j)))))

(defun ard-dest-mix (k d)
  "the mix that destination D (in the pool) sends to -> its index, or -1 when D is not in use or that mix is not
   mixed this frame"
  (declare (type u32 k) (type s32 d))
  (if (or (< d 0) (= (aref *ad-in-use* d) 0) (>= (aref *ad-mix* d) (aref *ard-nmix* k)))
      -1
      (let ((m (ard-mix k (aref *ad-mix* d))))
        (declare (type u32 m))
        (if (>= (aref *am-distance* m) 0) m -1))))

(defun ard-splitters-on (k)
  "the renderer opened splitters, and the revision has them (2)"
  (declare (type u32 k))
  (and (/= (aref *ard-nsplit* k) 0) (>= (ard-rev-number (aref *ard-rev* k)) 2)))

(defun ard-send (k m tmp prev vol prev-tab)
  "the voice channel's frame at TMP into mix M's buffers, each send ramped from its last frame's volume to its new
   one: those at PREV and VOL of the channels' tables (PREV-TAB 0) or the destinations' (1)"
  (declare (type u32 k m tmp prev vol prev-tab))
  (let ((n (aref *ard-frame* k)))
    (declare (type u32 n))
    (dotimes (j (aref *am-buffers* m))
      (let* ((g (if (= prev-tab 0) (aref *ac-prev-mix* (+ prev j)) (aref *ad-prev* (+ prev j))))
             (to (if (= prev-tab 0) (aref *ac-mix* (+ vol j)) (aref *ad-vol* (+ vol j))))
             (dg (/ (- to g) (float n 1.0)))
             (dst (* (+ (aref *am-offset* m) j) n)))
        (declare (type single-float g to dg) (type u32 dst))
        (unless (and (= g 0.0) (= dg 0.0))
          (dotimes (i n)
            (setf (aref *ard-buf* (+ dst i))
                  (+ (aref *ard-buf* (+ dst i)) (* (aref *ard-buf* (+ tmp i)) (+ g (* dg (float i 1.0)))))))))))
  nil)

(defun ard-play (k v)
  "voice V (an index) of slot K for a frame: each channel decoded, through its biquads and the volume's ramp, and
   sent to its mix or through its splitter (Eden's GenerateVoiceCommand)"
  (declare (type u32 k v))
  (let* ((n (aref *ard-frame* k))
         (mid (aref *av-mix* v))
         (m (if (< mid (aref *ard-nmix* k)) (ard-mix k mid) ard-unused-mix))
         (split (and (= mid ard-unused-mix) (< (aref *av-splitter* v) (aref *ard-nsplit* k)) (ard-splitters-on k)))
         (sent nil))
    (declare (type u32 n mid m))
    (dotimes (ch (aref *av-channels* v))
      (let ((tmp (* (+ (aref *ard-buffers* k) ch) n)))
        (declare (type u32 tmp))
        (ard-channel k v ch tmp)
        (when (or split (and (/= m ard-unused-mix) (>= (aref *am-distance* m) 0)))
          (let ((c (ard-chan k v ch)))
            (declare (type u32 c))
            (setq sent t)
            (dotimes (f 2)
              (when (/= (aref *av-bq-on* (+ (* v 2) f)) 0)
                (let ((b (+ (* c 2) f)))
                  (declare (type u32 b))
                  (when (= (aref *av-bq-was-on* (+ (* v 2) f)) 0)
                    (setf (aref *ac-bq-x1* b) 0d0 (aref *ac-bq-x2* b) 0d0 (aref *ac-bq-y1* b) 0d0
                          (aref *ac-bq-y2* b) 0d0 (aref *ac-bq-s0* b) 0 (aref *ac-bq-s1* b) 0))
                  (ard-biquad tmp n (aref *av-bq-b* (+ (* v 6) (* f 3))) (aref *av-bq-b* (+ (* v 6) (* f 3) 1))
                              (aref *av-bq-b* (+ (* v 6) (* f 3) 2)) (aref *av-bq-a* (+ (* v 4) (* f 2)))
                              (aref *av-bq-a* (+ (* v 4) (* f 2) 1)) b
                              (if (>= (ard-rev-number (aref *ard-rev* k)) 7) 1 0)))))
            (let* ((vol (aref *av-prev-volume* v)) (dv (/ (- (aref *av-volume* v) vol) (float n 1.0))))
              (declare (type single-float vol dv))
              (dotimes (i n)
                (setf (aref *ard-buf* (+ tmp i)) (* (aref *ard-buf* (+ tmp i)) (+ vol (* dv (float i 1.0)))))))
            (if split
                (ard-each-dest (d j k (aref *av-splitter* v) ch (aref *av-channels* v))
                  (let ((dm (ard-dest-mix k d)))
                    (declare (type s32 dm))
                    (when (>= dm 0)
                      (ard-send k dm tmp (* d ard-outs) (* d ard-outs) 1)
                      (setf (aref *ad-need* d) 1))))
                (progn
                  (ard-send k m tmp (* c ard-outs) (* c ard-outs) 0)
                  (dotimes (j ard-outs)
                    (setf (aref *ac-prev-mix* (+ (* c ard-outs) j)) (aref *ac-mix* (+ (* c ard-outs) j))))))))))
    (when sent
      (dotimes (f 2) (setf (aref *av-bq-was-on* (+ (* v 2) f)) (aref *av-bq-on* (+ (* v 2) f)))))
    (setf (aref *av-prev-volume* v) (aref *av-volume* v)))
  nil)

;;; ---- the effects in a frame (ScarletNX's effect_*, from Eden's renderer/command/effect) ---------------------

(defun ard-effect-said (type)
  "an effect of TYPE that is not rendered: said one time, its buffers stay as they are"
  (declare (type u32 type))
  (when (ipc-say-once (+ #x41520100 (min type #xFF)))
    (ipc-say 1 "audren: effect type " (udec type) " is not rendered here: its buffers pass it unchanged"))
  nil)

(defun ard-aux-ring (info count-max buf n place advance write)
  "N samples of the frame's buffers from BUF into (WRITE 1) or out of (0) the aux ring at INFO of COUNT-MAX samples.
   Its DSP's offsets are at info + 0x40 (read 0, write 4, lost 8, total 0xC), its 32-bit samples from info + 0x80.
   The samples go at the offset + PLACE, and ADVANCE moves the offset (Eden's WriteAuxBufferDsp and
   ReadAuxBufferDsp) -> N, or 0 when the ring does not take them"
  (declare (type u64 info) (type u32 count-max buf n place advance write))
  (let ((r 0))
    (declare (type u32 r))
    (when (and (/= info 0) (/= count-max 0) (<= n count-max))
      (let* ((off (+ info #x40 (if (= write 1) 4 0))) (ring (+ info #x80)) (at (wrap 32 (+ (wr32 off) place))))
        (declare (type u64 off ring) (type u32 at))
        (when (<= at count-max)
          (let ((left n) (k 0))
            (declare (type u32 left k))
            (loop while (> left 0) do
              (let ((run (min (- count-max at) left)))
                (declare (type u32 run))
                (dotimes (i run)
                  (let ((a (+ ring (* (+ at i) 4))))
                    (declare (type u64 a))
                    (if (= write 1)
                        (ww32 a (wrap 32 (ard-sat32 (aref *ard-buf* (+ buf k)))))
                        (setf (aref *ard-buf* (+ buf k)) (float (sext 32 (wr32 a)) 1.0))))
                  (setq k (+ k 1)))
                (setq at (mod (+ at run) count-max) left (- left run))))
          (when (/= advance 0) (ww32 off (mod (wrap 32 (+ (wr32 off) advance)) count-max)))
          (setq r n)))))
    r))

(defun ard-aux (k m e)
  "aux effect E on mix M of slot K: inputs 0, outputs 0x18, channels 0x30, ring samples 0x38, send info 0x40, return
   info 0x50. Each input goes to the send ring and each output comes from the return ring, 0 when that ring has no
   frame. Switched off, the DSP's offsets of both rings go to 0 and each input is copied to its output"
  (declare (type u32 k m e))
  (let ((count (min ard-outs (ard-fx32 e #x30))) (count-max (ard-fx32 e #x38)) (n (aref *ard-frame* k))
        (send (ard-fx64 e #x40)) (ret (ard-fx64 e #x50)))
    (declare (type u32 count count-max n) (type u64 send ret))
    (when (and (/= send 0) (/= ret 0))
      (if (= (aref *ae-on* e) 0)
          (progn
            (dotimes (j 4) (ww32 (+ send #x40 (* j 4)) 0))
            (dotimes (j 4) (ww32 (+ ret #x40 (* j 4)) 0))
            (dotimes (ch count)
              (let ((in (ard-mixbuf m (ard-fx e ch))) (out (ard-mixbuf m (ard-fx e (+ #x18 ch)))))
                (declare (type s32 in out))
                (when (and (>= in 0) (>= out 0) (/= in out))
                  (dotimes (i n) (setf (aref *ard-buf* (+ (* out n) i)) (aref *ard-buf* (+ (* in n) i))))))))
          (dotimes (ch count)
            (let ((in (ard-mixbuf m (ard-fx e ch))) (out (ard-mixbuf m (ard-fx e (+ #x18 ch))))
                  (advance (if (= (+ ch 1) count) (* count n) 0)))
              (declare (type s32 in out) (type u32 advance))
              (when (>= in 0) (ard-aux-ring send count-max (* in n) n (* ch n) advance 1))
              (when (and (>= out 0) (/= (ard-aux-ring ret count-max (* out n) n (* ch n) advance 0) n))
                (dotimes (i n) (setf (aref *ard-buf* (+ (* out n) i)) 0.0))))))))
  nil)

(defun ard-capture-write (info count-max buf n place update)
  "the frame's buffer BUF (-1: none) at PLACE past the write offset of the capture ring at INFO. With UPDATE, the
   DSP's write offset moves by it, and its total and lost count grow, each held back so that it does not pass the
   CPU's (at info) by a whole ring (Eden's CaptureCommand)"
  (declare (type u64 info) (type u32 count-max n place update) (type s32 buf))
  (when (and (/= count-max 0) (<= n count-max))
    (let ((dsp (+ info #x40)))
      (declare (type u64 dsp))
      (when (<= (wrap 32 (+ (wr32 (+ dsp 4)) place)) count-max)
        (when (>= buf 0) (ard-aux-ring info count-max (* buf n) n place 0 1))
        (when (/= update 0)
          (let ((diff (wrap 32 (- (wr32 (+ dsp #xC)) (wr32 (+ info #xC))))))
            (declare (type u32 diff))
            (when (>= diff count-max)
              (let ((lost (wrap 32 (+ (wr32 (+ dsp 8)) update))))
                (declare (type u32 lost))
                (when (< (wrap 32 (- lost (wr32 (+ info 8)))) (wrap 32 (- (wr32 (+ dsp 8)) (wr32 (+ info 8)))))
                  (setq lost (wrap 32 (- (wr32 (+ info 8)) 1))))
                (ww32 (+ dsp 8) lost)))
            (ww32 (+ dsp 4) (mod (wrap 32 (+ (wr32 (+ dsp 4)) update count-max)) count-max))
            (let ((total (wrap 32 (+ (wr32 (+ dsp #xC)) update))))
              (declare (type u32 total))
              (when (< (wrap 32 (- total (wr32 (+ info #xC)))) diff) (setq total (wrap 32 (- (wr32 (+ info #xC)) 1))))
              (ww32 (+ dsp #xC) total)))))))
  nil)

(defun ard-capture (k m e)
  "capture effect E on mix M of slot K, an aux send with no return (Eden's CaptureInfo): inputs 0, channels 0x30,
   ring samples 0x38, info 0x40. Switched off, the DSP's read and write offsets and its total go to 0"
  (declare (type u32 k m e))
  (let ((count (min ard-outs (ard-fx32 e #x30))) (count-max (ard-fx32 e #x38)) (n (aref *ard-frame* k))
        (info (ard-fx64 e #x40)))
    (declare (type u32 count count-max n) (type u64 info))
    (when (/= info 0)
      (if (= (aref *ae-on* e) 0)
          (progn (ww32 (+ info #x40) 0) (ww32 (+ info #x44) 0) (ww32 (+ info #x4C) 0))
          (dotimes (ch count)
            (ard-capture-write info count-max (ard-mixbuf m (ard-fx e ch)) n (* ch n)
                               (if (= (+ ch 1) count) (* count n) 0))))))
  nil)

(defun ard-fx-mixer (k m e)
  "buffer mixer E on mix M of slot K: inputs 0, outputs 0x18, volumes 0x30, count 0x90. Each input is added to its
   output at its volume"
  (declare (type u32 k m e))
  (let ((n (aref *ard-frame* k)))
    (declare (type u32 n))
    (when (/= (aref *ae-on* e) 0)
      (dotimes (i (min ard-outs (ard-fx32 e #x90)))
        (let ((vol (bits-f32 (ard-fx32 e (+ #x30 (* i 4))))) (in (ard-mixbuf m (ard-fx e i)))
              (out (ard-mixbuf m (ard-fx e (+ #x18 i)))))
          (declare (type single-float vol) (type s32 in out))
          (when (and (>= in 0) (>= out 0) (/= vol 0.0))
            (dotimes (j n)
              (setf (aref *ard-buf* (+ (* out n) j))
                    (+ (aref *ard-buf* (+ (* out n) j)) (* (aref *ard-buf* (+ (* in n) j)) vol)))))))))
  nil)

(defun ard-q14 (v)
  "a float coefficient in Q14, clamped and truncated (Eden's ToQ14Clamped)"
  (declare (type single-float v))
  (let ((x (* v 16384.0)))
    (declare (type single-float x))
    (truncate (cond ((>= x 32767.0) 32767.0) ((<= x -32768.0) -32768.0) (t x)))))

(defun ard-biquad-state-at (k)
  "where a biquad filter effect keeps its parameter state in slot K's revision"
  (declare (type u32 k))
  (if (>= (ard-rev-number (aref *ard-rev* k)) 9) #x25 #x17))

(defun ard-fx-biquad (k m e)
  "biquad filter effect E on mix M of slot K (Eden's BiquadFilterInfo): inputs 0, outputs 6, from revision 9 float
   coefficients b at 0x10 and a at 0x1C taken to Q14, channels 0x24 and the state 0x25; before, Q14 coefficients b
   at 0xC and a at 0x12, channels 0x16 and the state 0x17. Each input is copied to its output, filtered there when
   the effect is on. An initialized state starts the filter again, and before revision 6 an updating one does too"
  (declare (type u32 k m e))
  (let* ((revn (ard-rev-number (aref *ard-rev* k))) (v2 (>= revn 9)) (n (aref *ard-frame* k))
         (channels (sext 8 (ard-fx e (if v2 #x24 #x16)))) (state (ard-fx e (ard-biquad-state-at k))))
    (declare (type u32 revn n state) (type s32 channels))
    (macrolet ((coef (o1 o2)
                 `(/ (float (if v2 (ard-q14 (bits-f32 (ard-fx32 e ,o1))) (sext 16 (ard-fx16 e ,o2))) 1.0) 16384.0)))
      (let ((b0 (coef #x10 #xC)) (b1 (coef #x14 #xE)) (b2 (coef #x18 #x10)) (a0 (coef #x1C #x12))
            (a1 (coef #x20 #x14))
            (clear (or (= state ard-param-initialized) (and (= state ard-param-updating) (< revn 6)))))
        (declare (type single-float b0 b1 b2 a0 a1))
        (when (and (> channels 0) (<= state ard-param-updated))
          (dotimes (ch (min channels ard-chans))
            (let ((in (ard-mixbuf m (ard-fx e ch))) (out (ard-mixbuf m (ard-fx e (+ 6 ch))))
                  (b (+ ard-fx-bq (* e ard-chans) ch)))
              (declare (type s32 in out) (type u32 b))
              (when (and (>= in 0) (>= out 0))
                (when (/= in out)
                  (dotimes (i n) (setf (aref *ard-buf* (+ (* out n) i)) (aref *ard-buf* (+ (* in n) i)))))
                (when (/= (aref *ae-on* e) 0)
                  (when clear
                    (setf (aref *ac-bq-x1* b) 0d0 (aref *ac-bq-x2* b) 0d0 (aref *ac-bq-y1* b) 0d0
                          (aref *ac-bq-y2* b) 0d0 (aref *ac-bq-s0* b) 0 (aref *ac-bq-s1* b) 0))
                  (ard-biquad (* out n) n b0 b1 b2 a0 a1 b (if (>= revn 7) 1 0))))))))))
  nil)

(defun ard-line-pool (type)
  "the pool of the lines of an effect of TYPE: 0 the light limiters' samples, 1 none yet"
  (declare (type u32 type))
  (if (= type ard-fx-limiter) 0 1))

(defun ard-line-at (pool n)
  "the first index of N free samples in POOL -> it, or the pool's size when they do not fit. The lines held are
   those of the effects of the open renderers"
  (declare (type u32 pool n))
  (let* ((cap ard-look-max) (at cap) (all (* ard-slots ard-effects)))
    (declare (type u32 cap at all))
    (macrolet ((held (x) `(and (/= (aref *ae-line-n* ,x) 0) (/= (aref *ard-on* (floor ,x ard-effects)) 0)
                               (= (ard-line-pool (aref *ae-type* ,x)) pool))))
      (dotimes (j (+ all 1))                       ; the candidates: 0, and the end of each line held
        (when (or (= j all) (held j))
          (let ((c (if (= j all) 0 (+ (aref *ae-line* j) (aref *ae-line-n* j)))) (free t))
            (declare (type u32 c))
            (when (> (+ c n) cap) (setq free nil))
            (dotimes (o all)
              (when (and free (held o))
                (let ((b (aref *ae-line* o)) (len (aref *ae-line-n* o)))
                  (declare (type u32 b len))
                  (when (and (< c (+ b len)) (< b (+ c n))) (setq free nil)))))
            (when (and free (< c at)) (setq at c))))))
    at))

(defun ard-recip-estimate (a)
  "Eden's reciprocal estimate: A in 1/512ths rounded down, its reciprocal from the middle of that step in 1/256ths"
  (declare (type double-float a))
  (let* ((q (truncate (* a 512d0))) (r (/ 1d0 (/ (+ (float q 1d0) 0.5d0) 512d0))))
    (declare (type s64 q) (type double-float r))
    (/ (float (truncate (+ (* 256d0 r) 0.5d0)) 1d0) 256d0)))

(defun ard-fx-limiter (k m e)
  "light limiter E on mix M of slot K (Eden's LightLimiterCommand): inputs 0, outputs 6, channels 0xE, attack 0x24,
   release 0x28, threshold 0x2C, input gain 0x30, output gain 0x34, look-ahead 0x38 and its maximum 0x3C, mode 0x43.
   A detector averages |x| with the attack or the release coefficient, a gain follows threshold over the detector
   while it is above the threshold, applied to the samples delayed by the look-ahead. Mode 1 takes the detector's
   reciprocal estimate, another mode an exact reciprocal. New, or with another maximum, its lines start again"
  (declare (type u32 k m e))
  (let* ((channels (min ard-chans (ard-fx16 e #xE))) (n (aref *ard-frame* k))
         (la-max (max 1 (min 4800 (sext 32 (ard-fx32 e #x3C)))))
         (la-min (min la-max (max 1 (sext 32 (ard-fx32 e #x38))))))
    (declare (type u32 channels n) (type s32 la-max la-min))
    (when (or (/= (aref *ae-fresh* e) 0) (/= (aref *ae-each* e) la-max))
      (setf (aref *ae-line-n* e) 0 (aref *ae-each* e) 0)
      (let ((at (ard-line-at 0 (* la-max ard-chans))))
        (declare (type u32 at))
        (if (= at ard-look-max)
            (when (ipc-say-once #x41520008)
              (ipc-say 1 "audren: no room for a light limiter's look-ahead of " (udec la-max)
                       " samples: it passes its input"))
            (progn
              (dotimes (j (* la-max ard-chans)) (setf (aref *ard-look* (+ at j)) 0.0))
              (setf (aref *ae-line* e) at (aref *ae-line-n* e) (* la-max ard-chans) (aref *ae-each* e) la-max))))
      (dotimes (c ard-chans)
        (setf (aref *ae-avg* (+ (* e ard-chans) c)) 0.0 (aref *ae-gain* (+ (* e ard-chans) c)) 1.0
              (aref *ae-look-pos* (+ (* e ard-chans) c)) 0)))
    (setf (aref *ae-fresh* e) 0)
    (let ((attack (bits-f32 (ard-fx32 e #x24))) (release (bits-f32 (ard-fx32 e #x28)))
          (threshold (bits-f32 (ard-fx32 e #x2C))) (in-gain (bits-f32 (ard-fx32 e #x30)))
          (out-gain (bits-f32 (ard-fx32 e #x34))) (mode1 (= (ard-fx e #x43) 1)))
      (declare (type single-float attack release threshold in-gain out-gain))
      (dotimes (ch channels)
        (let ((in (ard-mixbuf m (ard-fx e ch))) (out (ard-mixbuf m (ard-fx e (+ 6 ch)))) (x (+ (* e ard-chans) ch)))
          (declare (type s32 in out) (type u32 x))
          (when (and (>= in 0) (>= out 0))
            (if (or (= (aref *ae-on* e) 0) (= (aref *ae-each* e) 0))
                (when (/= in out)
                  (dotimes (i n) (setf (aref *ard-buf* (+ (* out n) i)) (aref *ard-buf* (+ (* in n) i)))))
                (let ((look (+ (aref *ae-line* e) (* ch (aref *ae-each* e)))))
                  (declare (type u32 look))
                  (dotimes (i n)
                    (let* ((s (* (/ (aref *ard-buf* (+ (* in n) i)) 32768.0) in-gain)) (as (abs s)) (att 1.0))
                      (declare (type single-float s as att))
                      (setf (aref *ae-avg* x)
                            (+ (aref *ae-avg* x)
                               (* (- as (aref *ae-avg* x)) (if (> as (aref *ae-avg* x)) attack release))))
                      (when (> (aref *ae-avg* x) threshold)
                        (setq att (* threshold (float (if mode1
                                                          (ard-recip-estimate (float (aref *ae-avg* x) 1d0))
                                                          (/ 1d0 (float (aref *ae-avg* x) 1d0)))
                                                      1.0))))
                      (setf (aref *ae-gain* x)
                            (+ (aref *ae-gain* x)
                               (* (- att (aref *ae-gain* x)) (if (< att (aref *ae-gain* x)) attack release))))
                      (let ((delayed (aref *ard-look* (+ look (aref *ae-look-pos* x)))))
                        (declare (type single-float delayed))
                        (setf (aref *ard-look* (+ look (aref *ae-look-pos* x))) s
                              (aref *ae-look-pos* x) (mod (+ (aref *ae-look-pos* x) 1) la-min)
                              (aref *ard-buf* (+ (* out n) i))
                              (* (* (* delayed (aref *ae-gain* x)) out-gain) 32768.0))))))))))))
  nil)

(defun ard-mix-effects (k id)
  "the effects of mix ID of slot K in their process order (ScarletNX's mix_effects)"
  (declare (type u32 k id))
  (let ((m (ard-mix k id)) (none (* ard-slots ard-effects)) (done 0) (more t))
    (declare (type u32 m none done))
    (loop while more do
      (let ((next none))
        (declare (type u32 next))
        (dotimes (i (aref *ard-neffects* k))
          (let ((e (+ (* k ard-effects) i)))
            (declare (type u32 e))
            (when (and (/= (aref *ae-type* e) 0) (= (aref *ae-mix* e) id) (>= (aref *ae-order* e) done)
                       (or (= next none) (< (aref *ae-order* e) (aref *ae-order* next))))
              (setq next e))))
        (if (= next none)
            (setq more nil)
            (let ((type (aref *ae-type* next)))
              (declare (type u32 type))
              (cond ((= type ard-fx-aux) (ard-aux k m next))
                    ((= type ard-fx-capture) (ard-capture k m next))
                    ((= type ard-fx-mix) (ard-fx-mixer k m next))
                    ((= type ard-fx-limiter) (ard-fx-limiter k m next))
                    ((= type ard-fx-biquad)
                     (ard-fx-biquad k m next)
                     (setf (ard-fx next (ard-biquad-state-at k)) ard-param-updated))
                    (t (ard-effect-said type)))
              ;; past the last order, the order wraps: no more
              (setq done (wrap 32 (+ (aref *ae-order* next) 1)))
              (when (= done 0) (setq more nil)))))))
  nil)

;;; ---- the mixes and the sinks in a frame (ScarletNX's sort_mixes, mix_to_splitter, sink_frame) ------------

(defun ard-tsort (k)
  "with splitters, Eden's depth-first sort (NodeStates::Tsort) of slot K's mixes into *ARD-ORDER*, the final mix
   first -> how many, or -1 for a cycle"
  (declare (type u32 k))
  (let* ((nmix (aref *ard-nmix* k)) (sp 0) (done 0) (ok t))
    (declare (type u32 nmix sp done))
    (dotimes (i nmix) (setf (aref *ard-seen* i) 0))
    (dotimes (node nmix)
      (when ok
        (when (= (aref *ard-seen* node) 0) (setf (aref *ard-stack* sp) node) (setq sp (+ sp 1)))
        (loop while (and ok (> sp 0)) do
          (let ((cur (aref *ard-stack* (- sp 1))))
            (declare (type u32 cur))
            (cond ((= (aref *ard-seen* cur) 2) (setq sp (- sp 1)))
                  ((= (aref *ard-seen* cur) 1)           ; its edges done: it comes after all it feeds
                   (setf (aref *ard-seen* cur) 2 (aref *ard-order* done) cur)
                   (setq done (+ done 1) sp (- sp 1)))
                  (t
                   (setf (aref *ard-seen* cur) 1)
                   (let ((m (ard-mix k cur)))
                     (declare (type u32 m))
                     (dotimes (e nmix) (setf (aref *ard-seen* (+ nmix e)) 0))
                     (when (/= (aref *am-in-use* m) 0)
                       (if (< (aref *am-dest* m) nmix)
                           (setf (aref *ard-seen* (+ nmix (aref *am-dest* m))) 1)
                           (when (= (aref *am-dest* m) ard-unused-mix)
                             (ard-each-dest (d j k (aref *am-dest-split* m) 0 1)
                               (when (< (aref *ad-mix* d) nmix)
                                 (setf (aref *ard-seen* (+ nmix (aref *ad-mix* d))) 1))))))
                     (dotimes (e nmix)
                       (when (and ok (/= (aref *ard-seen* (+ nmix e)) 0) (/= (aref *ard-seen* e) 2))
                         (cond ((= (aref *ard-seen* e) 1) (setq ok nil))
                               ((>= sp (* nmix (+ nmix 1))) (setq ok nil))
                               (t (setf (aref *ard-stack* sp) e) (setq sp (+ sp 1)))))))))))))
    (if (not ok)
        -1
        (progn
          ;; the search finishes the final mix first
          (let ((a 0) (b (if (> done 0) (- done 1) 0)))
            (declare (type u32 a b))
            (loop while (< a b) do
              (let ((tv (aref *ard-order* a)))
                (declare (type u32 tv))
                (setf (aref *ard-order* a) (aref *ard-order* b) (aref *ard-order* b) tv))
              (setq a (+ a 1) b (- b 1))))
          done))))

(defun ard-sort (k)
  "the mixes of slot K that reach the final mix, farthest first, into *ARD-ORDER*, and their buffers in that order
   (Eden's MixContext::SortInfo and CalcMixBufferOffset) -> how many"
  (declare (type u32 k))
  (let ((nmix (aref *ard-nmix* k)) (n 0) (sorted nil))
    (declare (type u32 nmix n))
    (when (ard-splitters-on k)
      (let ((r (ard-tsort k)))
        (declare (type s32 r))
        (if (>= r 0)
            (let ((offset 0))
              (declare (type u32 offset))
              (setq n r sorted t)
              (dotimes (i n)
                (let ((m (ard-mix k (aref *ard-order* i))))
                  (declare (type u32 m))
                  (setf (aref *am-distance* m) -1)
                  (when (and (/= (aref *am-in-use* m) 0) (<= (+ offset (aref *am-buffers* m)) (aref *ard-buffers* k)))
                    (setf (aref *am-distance* m) 0 (aref *am-offset* m) offset)
                    (setq offset (+ offset (aref *am-buffers* m)))))))
            (when (ipc-say-once #x41520006)
              (ipc-say 1 "audren: the mixes send to each other in a cycle: splitters are not followed")))))
    (unless sorted
      (setq n 0)
      (dotimes (i nmix)
        (let ((m (ard-mix k i)))
          (declare (type u32 m))
          (setf (aref *am-distance* m) -1)
          (when (/= (aref *am-in-use* m) 0)
            (let ((d 0) (id i))
              (declare (type s32 d) (type u32 id))
              (loop while (and (>= d 0) (/= id 0)) do
                (if (or (>= d nmix) (>= id nmix) (= (aref *am-in-use* (ard-mix k id)) 0))
                    (setq d -1)
                    (setq id (aref *am-dest* (ard-mix k id)) d (+ d 1))))
              (when (>= d 0)
                (setf (aref *am-distance* m) d (aref *ard-order* n) i)
                (setq n (+ n 1)))))))
      ;; farthest first; a stable insertion sort keeps equal ones in mix order
      (loop for a from 1 below n do
        (loop for b from a above 0
              while (< (aref *am-distance* (ard-mix k (aref *ard-order* (- b 1))))
                       (aref *am-distance* (ard-mix k (aref *ard-order* b))))
              do (let ((tv (aref *ard-order* b)))
                   (declare (type u32 tv))
                   (setf (aref *ard-order* b) (aref *ard-order* (- b 1)) (aref *ard-order* (- b 1)) tv))))
      (let ((offset 0))
        (declare (type u32 offset))
        (dotimes (i n)
          (let ((m (ard-mix k (aref *ard-order* i))))
            (declare (type u32 m))
            (if (> (+ offset (aref *am-buffers* m)) (aref *ard-buffers* k))
                (setf (aref *am-distance* m) -1)    ; more buffers than the renderer opened: not mixed
                (progn (setf (aref *am-offset* m) offset) (setq offset (+ offset (aref *am-buffers* m)))))))))
    n))

(defun ard-mix-to-splitter (k m)
  "submix M through its splitter: buffer i mod its count to destination i, not ramped (Eden's GenerateMixCommands)"
  (declare (type u32 k m))
  (let ((n (aref *ard-frame* k)) (nb (aref *am-buffers* m)))
    (declare (type u32 n nb))
    (when (/= nb 0)
      (ard-each-dest (d j k (aref *am-dest-split* m) 0 1)
        (let ((dm (ard-dest-mix k d)))
          (declare (type s32 dm))
          (when (>= dm 0)
            (let ((src (* (+ (aref *am-offset* m) (mod j nb)) n)))
              (declare (type u32 src))
              (dotimes (b (aref *am-buffers* dm))
                (let ((g (* (aref *am-volume* m) (aref *ad-vol* (+ (* d ard-outs) b))))
                      (dst (* (+ (aref *am-offset* dm) b) n)))
                  (declare (type single-float g) (type u32 dst))
                  (unless (= g 0.0)
                    (dotimes (i n)
                      (setf (aref *ard-buf* (+ dst i))
                            (+ (aref *ard-buf* (+ dst i)) (* (aref *ard-buf* (+ src i)) g)))))))))))))
  nil)

(defun ard-mixbuf (m index)
  "buffer INDEX (a signed byte) of mix M -> its first sample in the frame's buffers / the frame's length, or -1"
  (declare (type u32 m index))
  (let ((i (sext 8 index)))
    (declare (type s32 i))
    (if (or (< i 0) (>= i (aref *am-buffers* m))) -1 (+ (aref *am-offset* m) i))))

(defun ard-sink (k x device)
  "sink X (an index) of slot K for a frame: a device sink's channels of the final mix to the slot's stereo (DEVICE
   1: the first one), or a circular buffer sink's into its ring in guest memory -> 1 when it wrote the stereo"
  (declare (type u32 k x device))
  (let ((f (ard-mix k 0)) (n (aref *ard-frame* k)) (p (* x #x120)) (wrote 0))
    (declare (type u32 f n p wrote))
    (if (= (aref *ak-type* x) ard-sink-device)
        ;; name 0, input count 0x100, inputs 0x104, downmix 0x10B, coefficients 0x10C
        (let ((count (logior (aref *ak-p* (+ p #x100)) (ash (aref *ak-p* (+ p #x101)) 8)
                             (ash (aref *ak-p* (+ p #x102)) 16) (ash (aref *ak-p* (+ p #x103)) 24)))
              (ok t))
          (declare (type u32 count))
          (when (and (/= count 0) (<= count ard-chans) (= device 1))
            (dotimes (c count) (when (< (ard-mixbuf f (aref *ak-p* (+ p #x104 c))) 0) (setq ok nil)))
            (when ok
              (let ((c0 1.0) (c1 0.707) (c2 0.251) (c3 0.707) (in0 (* (ard-mixbuf f (aref *ak-p* (+ p #x104))) n)))
                (declare (type single-float c0 c1 c2 c3) (type u32 in0))
                (when (/= (aref *ak-p* (+ p #x10B)) 0)
                  (macrolet ((coef (o) `(bits-f32 (logior (aref *ak-p* (+ p ,o)) (ash (aref *ak-p* (+ p ,o 1)) 8)
                                                          (ash (aref *ak-p* (+ p ,o 2)) 16)
                                                          (ash (aref *ak-p* (+ p ,o 3)) 24)))))
                    (setq c0 (coef #x10C) c1 (coef #x110) c2 (coef #x114) c3 (coef #x118))))
                (dotimes (i n)
                  (let ((l (aref *ard-buf* (+ in0 i))) (r 0.0))
                    (declare (type single-float l r))
                    (if (>= count 6)            ; front left, front right, centre, LFE, back left, back right
                        (macrolet ((in (c) `(aref *ard-buf* (+ (* (ard-mixbuf f (aref *ak-p* (+ p #x104 ,c))) n) i))))
                          (let ((mid (+ (* (in 2) c1) (* (in 3) c2))))
                            (declare (type single-float mid))
                            (setq l (+ (+ (* (in 0) c0) mid) (* (in 4) c3))
                                  r (+ (+ (* (in 1) c0) mid) (* (in 5) c3)))))
                        (setq r (if (>= count 2)
                                    (aref *ard-buf* (+ (* (ard-mixbuf f (aref *ak-p* (+ p #x105))) n) i))
                                    l)))
                    (setf (aref *ard-stereo* (+ (* k 2048) (* i 2))) (ard-sat16 l)
                          (aref *ard-stereo* (+ (* k 2048) (* i 2) 1)) (ard-sat16 r))))
                (setq wrote 1)))))
        (when (= (aref *ak-type* x) ard-sink-circular)
          ;; address 0, size 8, input count 0xC, inputs 0x1C: a frame is each input in turn, n samples of 16 bits
          ;; apiece (Eden's CircularBufferSinkCommand)
          (macrolet ((p32 (o) `(logior (aref *ak-p* (+ p ,o)) (ash (aref *ak-p* (+ p ,o 1)) 8)
                                       (ash (aref *ak-p* (+ p ,o 2)) 16) (ash (aref *ak-p* (+ p ,o 3)) 24))))
            (let ((addr (logior (p32 0) (ash (p32 4) 32))) (size (p32 8)) (count (p32 #xC)))
              (declare (type u64 addr) (type u32 size count))
              (when (and (/= addr 0) (/= size 0) (<= count ard-chans))
                (let ((pos (aref *ak-pos* x)))
                  (declare (type u64 pos))
                  (dotimes (c count)
                    (let ((b (ard-mixbuf f (aref *ak-p* (+ p #x1C c)))))
                      (declare (type s32 b))
                      (when (<= (+ pos (* n 2)) size)
                        (dotimes (i n)
                          (ard-w16 (+ addr pos (* i 2))
                                   (ldb (byte 16 0) (if (< b 0) 0 (ard-sat16 (aref *ard-buf* (+ (* b n) i))))))))
                      (setq pos (+ pos (* n 2)))
                      (when (>= pos size) (setq pos 0)))))
                (setf (aref *ak-last2* x) (aref *ak-last* x) (aref *ak-last* x) (aref *ak-pos* x)
                      (aref *ak-pos* x) (mod (wrap 32 (+ (aref *ak-pos* x) (* count n 2))) size)))))))
    wrote))

;; a frame of the renderer in slot K (ScarletNX's audren_frame): the mixes sorted, each voice in use with wave
;; buffers prepared and played, the submixes into their destinations, the final mix's volume, then the device
;; sinks and the circular buffer sinks
(defun ard-frame (k)
  (declare (type u32 k))
  (let* ((n (aref *ard-frame* k)) (nsorted 0) (device 0))
    (declare (type u32 n nsorted device))
    (dotimes (i (* (+ (aref *ard-buffers* k) ard-chans) n)) (setf (aref *ard-buf* i) 0.0))
    (setq nsorted (ard-sort k))
    (dotimes (i (aref *ard-nvoices* k))
      (let ((v (+ (* k ard-voices) i)))
        (declare (type u32 v))
        (when (and (/= (aref *av-in-use* v) 0) (/= (aref *av-wave-count* v) 0) (ard-prepare k v))
          (ard-play k v))))
    ;; the destinations that voices sent through ramp from here next frame
    (dotimes (j (aref *ard-ndest* k))
      (let ((d (+ (aref *ard-dbase* k) j)))
        (declare (type u32 d))
        (when (and (/= (aref *ad-in-use* d) 0) (/= (aref *ad-need* d) 0))
          (dotimes (b ard-outs) (setf (aref *ad-prev* (+ (* d ard-outs) b)) (aref *ad-vol* (+ (* d ard-outs) b)))))
        (setf (aref *ad-need* d) 0)))
    (dotimes (o nsorted)
      (let* ((id (aref *ard-order* o)) (m (ard-mix k id)))
        (declare (type u32 id m))
        (when (>= (aref *am-distance* m) 0)
          (ard-mix-effects k id)
          (cond ((= id 0)                             ; the final mix: its volume
                 (dotimes (b (aref *am-buffers* m))
                   (let ((x (* (+ (aref *am-offset* m) b) n)))
                     (declare (type u32 x))
                     (dotimes (i n)
                       (setf (aref *ard-buf* (+ x i)) (* (aref *ard-buf* (+ x i)) (aref *am-volume* m)))))))
                ((= (aref *am-dest* m) ard-unused-mix)
                 (when (ard-splitters-on k) (ard-mix-to-splitter k m)))
                ((and (< (aref *am-dest* m) (aref *ard-nmix* k))
                      (>= (aref *am-distance* (ard-mix k (aref *am-dest* m))) 0))
                 (let ((d (ard-mix k (aref *am-dest* m))))
                   (declare (type u32 d))
                   (dotimes (a (aref *am-buffers* m))
                     (dotimes (b (aref *am-buffers* d))
                       (let ((g (* (aref *am-volume* m) (aref *am-vol* (+ (* m 576) (* a ard-outs) b))))
                             (src (* (+ (aref *am-offset* m) a) n)) (dst (* (+ (aref *am-offset* d) b) n)))
                         (declare (type single-float g) (type u32 src dst))
                         (unless (= g 0.0)
                           (dotimes (i n)
                             (setf (aref *ard-buf* (+ dst i))
                                   (+ (aref *ard-buf* (+ dst i)) (* (aref *ard-buf* (+ src i)) g))))))))))))))
    (when (>= (aref *am-distance* (ard-mix k 0)) 0)
      (dotimes (i (aref *ard-nsinks* k))
        (let ((x (+ (* k ard-sinks) i)))
          (declare (type u32 x))
          (when (and (/= (aref *ak-in-use* x) 0) (= (aref *ak-type* x) ard-sink-device))
            (when (= (ard-sink k x (if (= device 0) 1 0)) 1) (setq device 1)))))
      (dotimes (i (aref *ard-nsinks* k))
        (let ((x (+ (* k ard-sinks) i)))
          (declare (type u32 x))
          (when (and (/= (aref *ak-in-use* x) 0) (= (aref *ak-type* x) ard-sink-circular))
            (ard-sink k x 0)))))
    (setf (aref *ard-device* k) device))
  nil)

;; the host's share of an audio tick: each slot at 48 kHz whose device sink wrote this frame, summed, to lib's
;; AUDIO-PUT. ARD-HOST-BEGIN, then ARD-HOST-ADD for each rendered slot, then ARD-HOST-END
(declaim (type u32 *ard-host-n*))
(defparameter *ard-host-n* 0)
(defun ard-host-begin () (setq *ard-host-n* 0) nil)
(defun ard-host-add (k)
  (declare (type u32 k))
  (when (/= (aref *ard-device* k) 0)
    (if (/= (aref *ard-rate* k) 48000)
        (when (ipc-say-once #x41520007)
          (ipc-say 1 "audren: a renderer at " (udec (aref *ard-rate* k)) " Hz is not played to the host"))
        (let ((n (aref *ard-frame* k)))
          (declare (type u32 n))
          (loop for i from *ard-host-n* below (* n 2) do (setf (aref *ard-host* i) 0.0))
          (dotimes (i (* n 2))
            (setf (aref *ard-host* i)
                  (+ (aref *ard-host* i) (/ (float (aref *ard-stereo* (+ (* k 2048) i)) 1.0) 32768.0))))
          (setq *ard-host-n* (max *ard-host-n* (* n 2))))))
  nil)
(defun ard-host-end ()
  (dotimes (i (floor *ard-host-n* 2))
    (audio-put (max -1.0 (min 1.0 (aref *ard-host* (* i 2)))) (max -1.0 (min 1.0 (aref *ard-host* (+ (* i 2) 1))))))
  nil)
