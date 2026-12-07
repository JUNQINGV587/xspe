;;;; audio.lisp - audren:u's work buffer size and audio device, and hwopus: the TV output, and the Opus decoders of src/lib/opus.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/audio.c ([SCARLETNX]; as
;;;; commit 370c8620 has it, before ScarletNX answered the audio device and
;;;; the hardware Opus decoder natively), which is ported from Eden
;;;; (src/core/hle/service/audio/audio_device.cpp, hardware_opus_decoder_manager.cpp,
;;;; audio_renderer_manager.cpp, errors.h; src/audio_core/renderer/system.cpp,
;;;; common/feature_support.h) and Ryujinx (the Opus work buffer sizes, MIT):
;;;; SPDX-FileCopyrightText: Copyright 2025-2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2018-2024 yuzu Emulator Project (GPL-2.0-or-later)
;;;; SPDX-FileCopyrightText: Copyright Ryujinx Team and Contributors (MIT)
;;;;
;;;; The interfaces are audio.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * audren:u's GetAudioDeviceService and
;;;;     GetAudioDeviceServiceWithRevisionInfo give an IAudioDevice. Its
;;;;     renderer commands have no body here (the renderer is not ported).
;;;;   * audren:u's GetWorkBufferSize: the work buffer that the program
;;;;     gives OpenAudioRenderer, in the shape of the console's (Eden's
;;;;     System::GetWorkBufferSize), as ScarletNX sizes it. The sizes of
;;;;     the console's structures are generous estimates there. The
;;;;     splitters count from revision 2, their destinations' bitsets from
;;;;     5 and the effects' result states from 9. A revision past 16 (REV@,
;;;;     the Switch 2's newest) is InvalidRevision.
;;;;   * The device is the TV output, "AudioTvOutput", with two channels.
;;;;     A list of names (ListAudioDeviceName, the Auto form and
;;;;     ListAudioOutputDeviceName) names it in the first 0x100 bytes when
;;;;     they fit, else lists none. The active name is it, zero-padded to
;;;;     the buffer's end (0x100 bytes at most). The device keeps the volume
;;;;     set for its own name, 1.0 at first; another name reads 1.0 and its
;;;;     set changes nothing. The auto-tune flag is kept.
;;;;   * Each device has five events: the system, input and output events,
;;;;     signaled when the device is made, and the input and output device
;;;;     notifications, which nothing signals. QueryAudioDeviceSystemEvent
;;;;     signals the system event again, as Eden does.
;;;;   * hwopus: the work buffer sizes of the console, as ScarletNX gives them
;;;;     (Ryujinx's: libopus's decoder state, then the stream and frame
;;;;     buffers; the ExEx forms with no decoder state). A channel count
;;;;     other than 1 or 2 (1 to 255 for a multistream decoder):
;;;;     InvalidOpusChannelCount; a rate other than 8, 12, 16, 24 or 48 kHz,
;;;;     or a bad stream count: InvalidOpusSampleRate; multistream parameters
;;;;     too short to read: OutOfOpusDecoders.
;;;;   * hwopus keeps 24 decoders (SNX_HWOPUS_MAX_DECODERS) and refuses the
;;;;     25th open with OutOfOpusDecoders, which sends the SDK to its own
;;;;     decoder; a close gives the slot back. The decoder is src/lib/opus
;;;;     ([RFC6716]), bit-identical to the reference. The slots share one
;;;;     pool of 64 stream decoders (one is 87 KB, and a multistream open
;;;;     with 255 streams in each slot would need 532 MB): an open takes one
;;;;     for each stream and the close gives them back, and an open with too
;;;;     few left is refused in the same way. So is an open of counts that
;;;;     the decoder refuses (ScarletNX refuses them when its decoder cannot
;;;;     be made), and an open of multistream parameters too short to read.
;;;;   * A decode reads the 8-byte header (the packet's size and the
;;;;     encoder's final range, both big-endian) and refuses with
;;;;     LibOpusInvalidPacket a buffer shorter than it, a size of 0 or past
;;;;     the buffer, a packet with no length, or an output too small for the
;;;;     packet's samples, before the stream changes. With the reset flag the
;;;;     stream starts again. The packet goes from guest memory to guest
;;;;     memory (the wide space), with no queue: the samples are exactly the
;;;;     packet's duration at the decoder's rate. The header's final range is
;;;;     not checked (a program can leave 0 there); a difference is said once.
;;;;     The time of a decode (perf_us) is 0: the kit's time is the guest's.
;;;;
;;;; Results: Switchbrew "Error codes", codec 111, audio 153.

(in-package :sys.horizon.service)

(defconstant rc-codec-out-of-opus-decoders #x3026F)       ; 111-385 OutOfOpusDecoders
(defconstant rc-codec-invalid-opus-sample-rate #x7D26F)   ; 111-1001 InvalidOpusSampleRate
(defconstant rc-codec-invalid-opus-channel-count #x7D46F) ; 111-1002 InvalidOpusChannelCount
(defconstant rc-audio-invalid-revision #xC0299)         ; 153-1537 InvalidRevision
(defconstant audio-revision 16)                         ; the newest renderer revision understood
(defconstant audio-name-size #x100)                       ; an AudioDeviceName
(defconstant audio-volume-one #x3F800000)                 ; 1.0f
(defconstant audio-device-events 5)

(declaim (type (unsigned-byte 32) *audio-volume*) (type (unsigned-byte 8) *audio-auto-tune*)
         (type (simple-array (unsigned-byte 32) (640)) *audio-device-ev*))
(defparameter *audio-volume* audio-volume-one)
(defparameter *audio-auto-tune* 0)
;; each device object's five events: system, input, output, input notification, output notification
(defparameter *audio-device-ev* (make-array 640 :element-type '(unsigned-byte 32) :initial-element 0))

(defconstant rc-codec-lib-opus-invalid-packet #x226F)     ; 111-17 LibOpusInvalidPacket
(defconstant hwopus-max-decoders 24)    ; SNX_HWOPUS_MAX_DECODERS: the 25th open is refused
(defconstant hwopus-pool 64)            ; the stream decoders that all of them share (the header)

(declaim (type (simple-array opus-dec (64)) *hwopus-dec*)
         (type (simple-array (unsigned-byte 8) (64)) *hwopus-dec-used*)
         (type (simple-array opus-ms (24)) *hwopus-ms*)
         (type (simple-array (unsigned-byte 32) (24)) *hwopus-rate*)
         (type (simple-array (unsigned-byte 8) (24)) *hwopus-used* *hwopus-said*))
;; the pool: each decoder, and whether a slot holds it
(defparameter *hwopus-dec* (let ((v (make-array 64))) (dotimes (i 64 v) (setf (aref v i) (make-opus-dec)))))
(defparameter *hwopus-dec-used* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
;; each slot: its layout and the indexes of its decoders in the pool, its rate, whether an object holds it, and
;; whether a difference of final range was said
(defparameter *hwopus-ms* (let ((v (make-array 24))) (dotimes (i 24 v) (setf (aref v i) (make-opus-ms)))))
(defparameter *hwopus-rate* (make-array 24 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *hwopus-used* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *hwopus-said* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 8) (24)) *hwopus-multi*))
(defparameter *hwopus-multi* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))

;; audio's part of SERVICES-RESET (hooks.lisp)
(defun audio-reset ()
  (setq *audio-volume* audio-volume-one *audio-auto-tune* 0)
  (dotimes (i hwopus-max-decoders) (setf (aref *hwopus-used* i) 0))
  (dotimes (i hwopus-pool) (setf (aref *hwopus-dec-used* i) 0))
  nil)

;; audio's part of OBJ-FREED (hooks.lisp): a device's events go with it
(defun audio-obj-freed (o)
  (declare (type (unsigned-byte 32) o))
  (when (= (aref *obj-iface* o) (iface-of "nn::audio::detail::IAudioDevice"))
    (dotimes (i audio-device-events) (event-unref (aref *audio-device-ev* (+ (* o audio-device-events) i)))))
  ;; a decoder's slot and its stream decoders go back to the pool
  (when (= (aref *obj-iface* o) (iface-of "nn::codec::detail::IHardwareOpusDecoder"))
    (hwopus-free (aref *obj-data* o)))
  nil)

;;; ---- the device ---------------------------------------------------------------------------------

;; the bytes of "AudioTvOutput" and its NUL at A
(defmacro audio-put-tv-name (a)
  `(progn ,@(loop for c across "AudioTvOutput" for i from 0 collect `(ww8 (+ ,a ,i) ,(char-code c)))
          (ww8 (+ ,a 13) 0)
          nil))

;; whether the 14 bytes at A are "AudioTvOutput" and its NUL
(defmacro audio-tv-name-p (a)
  `(and ,@(loop for c across "AudioTvOutput" for i from 0 collect `(= (wr8 (+ ,a ,i)) ,(char-code c)))
        (= (wr8 (+ ,a 13)) 0)))

(defun audio-write-name (a size)
  "the device's name at A, zero-padded to SIZE bytes (0x100 at most)"
  (declare (type (unsigned-byte 64) a size))
  (let ((n (min size audio-name-size)))
    (when (and (/= a 0) (>= n 14))
      (dotimes (i n) (ww8 (+ a i) 0))
      (audio-put-tv-name a)))
  nil)

(defun audio-list-names (a size)
  "the device's name into a list of names at A of SIZE bytes -> the names written"
  (declare (type (unsigned-byte 64) a size))
  (if (or (= a 0) (< size audio-name-size))
      0
      (progn (audio-write-name a size) 1)))

(defun audio-device-p (a size)
  "whether the name at A of SIZE bytes is the device's"
  (declare (type (unsigned-byte 64) a size))
  (and (/= a 0) (>= (min size audio-name-size) 14) (audio-tv-name-p a)))

;; an IAudioDevice out into VAR, its events made -> the result
(defmacro audio-give-device (var)
  (let ((o (gensym "OBJ")))
    `(let ((,o (obj-new (iface-of "nn::audio::detail::IAudioDevice") (aref *obj-name* self))))
       (declare (type (unsigned-byte 32) ,o))
       (if (= ,o obj-max)
           rc-out-of-handles
           (progn
             (dotimes (i audio-device-events)
               (setf (aref *audio-device-ev* (+ (* ,o audio-device-events) i)) (event-new (if (< i 3) 1 0))))
             (setq ,var (+ ,o 1))
             rc-ok)))))

(defun audio-event (self i)
  "a handle to event I of device SELF -> the handle, or 0"
  (declare (type (unsigned-byte 32) self i))
  (let ((e (aref *audio-device-ev* (+ (* self audio-device-events) i))))
    (declare (type (unsigned-byte 32) e))
    (if (>= e event-max) 0 (event-new-handle e))))

(defmacro audio-event-out (var self i)
  `(progn (setq ,var (audio-event ,self ,i)) (if (= ,var 0) rc-out-of-handles rc-ok)))

;;; ---- the renderer's work buffer --------------------------------------------------------------------

(defun audren-revision (rev)
  "the revision's number: 'REV' and its digit, or a bare number, as Eden's GetRevisionNum reads it"
  (declare (type (unsigned-byte 32) rev))
  (if (>= rev #x100) (ash (wrap 32 (- rev #x30564552)) -24) rev))

(defun audren-align (v a)
  (declare (type (unsigned-byte 64) v a))
  (logand (wrap 64 (+ v (- a 1))) (wrap 64 (lognot (- a 1)))))

(defmacro audren-add (var v) `(setq ,var (wrap 64 (+ ,var ,v))))

(defun audren-work-size (p)
  "the work buffer's size for the AudioRendererParameterInternal at P (ScarletNX's work_buffer_size)"
  (declare (type (unsigned-byte 64) p))
  (let* ((samples (wr32 (+ p 4))) (mix-buffers (wr32 (+ p 8))) (sub-mixes (wr32 (+ p 12)))
         (voices (wr32 (+ p 16))) (sinks (wr32 (+ p 20))) (effects (wr32 (+ p 24))) (perf (wr32 (+ p 28)))
         (splitters (wr32 (+ p 36))) (dests (wr32 (+ p 40))) (rev (audren-revision (wr32 (+ p 48))))
         (mixes (+ sub-mixes 1)) (size 0))
    (declare (type (unsigned-byte 64) samples mix-buffers sub-mixes voices sinks effects perf splitters dests mixes
                   size)
             (type (unsigned-byte 32) rev))
    (audren-add size (audren-align (* mix-buffers 4) #x40))
    (audren-add size (* sub-mixes 256 4))                   ; the submixes' effect order
    (audren-add size (* mixes #x940))                       ; MixInfo
    (audren-add size (* voices (+ #x220 #x70 #x100)))       ; VoiceInfo, VoiceChannelResource, VoiceState
    (audren-add size (+ (audren-align (* mixes 8) #x10) (audren-align (* voices 8) #x10)))
    (audren-add size (audren-align (wrap 64 (* (+ (* (+ sinks sub-mixes) 240 4) (* samples 4)) (+ mix-buffers 6)))
                                   #x40))
    (when (>= rev 2)                                        ; the mix graph's nodes and edges, then the splitters
      (audren-add size (audren-align (wrap 64 (+ (* mixes 16)
                                                 (audren-align (+ (floor (wrap 64 (* mixes mixes)) 8) 1) #x10)))
                                     #x10))
      (audren-add size (+ (* dests #xE0) (* splitters #x20)))
      (when (>= rev 5) (audren-add size (audren-align (* dests 4) #x10))))
    (audren-add size (* (+ effects (* voices 4)) #x20))     ; MemoryPoolInfo
    (when (>= rev 9) (audren-add size (* effects #x80)))    ; EffectResultState
    (setq size (audren-align (wrap 64 (+ size #x50)) #x40))
    (audren-add size (* (+ sinks sub-mixes) #x280))         ; UpsamplerInfo
    (audren-add size (* effects #x1B0))                     ; EffectInfoBase
    (audren-add size (audren-align (* voices #x100) #x40))
    (audren-add size (* sinks #x170))
    (when (>= rev 9) (audren-add size (* effects #x80)))
    (when (/= perf 0)
      (audren-add size (audren-align (wrap 64 (+ (* (+ #x18 (* (+ voices effects sinks mixes 1) #x18) (* 100 #x18))
                                                    (+ perf 1))
                                                 #xC0))
                                     #x100)))
    (audren-add size (+ #x18000 (* (- #x40 1) 2)))          ; the command buffer
    (audren-align size #x1000)))

(defservice audren "nn::audio::detail::IAudioRendererManager"
  (get-work-buffer-size
   (if (> (audren-revision (wr32 (+ params 48))) audio-revision)
       rc-audio-invalid-revision
       (progn (setq size (audren-work-size params)) rc-ok)))
  (get-audio-device-service (audio-give-device device))
  (get-audio-device-service-with-revision-info (audio-give-device device)))

(defservice auddev "nn::audio::detail::IAudioDevice"
  (list-audio-device-name (setq count (audio-list-names names names-size)) rc-ok)
  (list-audio-device-name-auto (setq count (audio-list-names names names-size)) rc-ok)
  (list-audio-output-device-name (setq count (audio-list-names names names-size)) rc-ok)
  ;; the device keeps the volume a program sets for its name; any other name has 1
  (set-audio-device-output-volume
   (when (audio-device-p name name-size) (setq *audio-volume* volume))
   rc-ok)
  (set-audio-device-output-volume-auto
   (when (audio-device-p name name-size) (setq *audio-volume* volume))
   rc-ok)
  (get-audio-device-output-volume
   (setq volume (if (audio-device-p name name-size) *audio-volume* audio-volume-one))
   rc-ok)
  (get-audio-device-output-volume-auto
   (setq volume (if (audio-device-p name name-size) *audio-volume* audio-volume-one))
   rc-ok)
  (get-active-audio-device-name (audio-write-name name name-size) rc-ok)
  (get-active-audio-device-name-auto (audio-write-name name name-size) rc-ok)
  (get-active-audio-output-device-name (audio-write-name name name-size) rc-ok)
  (get-active-channel-count (setq count 2) rc-ok)
  ;; the system event is signaled again when it is asked for, as Eden does
  (query-audio-device-system-event
   (let ((e (aref *audio-device-ev* (* self audio-device-events))))
     (declare (type (unsigned-byte 32) e))
     (when (< e event-max) (event-signal e)))
   (audio-event-out event self 0))
  (query-audio-device-input-event (audio-event-out event self 1))
  (query-audio-device-output-event (audio-event-out event self 2))
  (acquire-audio-input-device-notification (audio-event-out event self 3))
  (acquire-audio-output-device-notification (audio-event-out event self 4))
  ;; the auto-tune mode only changes what the getter answers
  (set-audio-device-output-volume-auto-tune-enabled (setq *audio-auto-tune* (if (/= enabled 0) 1 0)) rc-ok)
  (is-audio-device-output-volume-auto-tune-enabled (setq enabled *audio-auto-tune*) rc-ok))

;;; ---- hwopus: the work buffer sizes -----------------------------------------------------------------

(defun opus-rate-ok (rate)
  (declare (type (unsigned-byte 32) rate))
  (or (= rate 8000) (= rate 12000) (= rate 16000) (= rate 24000) (= rate 48000)))

(defun opus-align64 (v)
  (declare (type (unsigned-byte 32) v))
  (* 64 (ceiling v 64)))

(declaim (type (unsigned-byte 32) *opus-size*))
(defparameter *opus-size* 0)                            ; the last size OPUS-WORK-SIZE found

(defun opus-work-size (rate channels streams stereo multi flags dsp)
  "the work buffer's size into *OPUS-SIZE* -> the result. MULTI: a multistream decoder; FLAGS bit 0: frames of
   120 ms, not 40 ms; DSP: an ExEx command, with no decoder state"
  (declare (type (unsigned-byte 32) rate channels streams stereo multi flags dsp))
  (setq *opus-size* 0)
  (cond ((if (= multi 1) (or (= channels 0) (> channels 255)) (and (/= channels 1) (/= channels 2)))
         rc-codec-invalid-opus-channel-count)
        ((not (opus-rate-ok rate)) rc-codec-invalid-opus-sample-rate)
        ((and (= multi 1) (or (= streams 0) (> stereo streams) (> (+ streams stereo) channels)))
         rc-codec-invalid-opus-sample-rate)                ; Eden's answer for a bad stream count
        (t (let* ((frame (opus-align64 (floor (* channels (if (logbitp 0 flags) 5760 1920)) (floor 48000 rate))))
                  (state (if (= multi 1)
                             (+ (* #x4564 (- streams stereo)) (* #x6774 stereo) #xB920)
                             (if (= channels 2) #xBF74 #x9564))))
             (declare (type (unsigned-byte 32) frame state))
             (setq *opus-size* (+ (if (= dsp 1) 0 state) (if (= multi 1) (opus-align64 (* 1500 streams)) #x600) frame))
             rc-ok))))

(defun opus-multi-size (params params-size ex dsp)
  "the size for the multistream parameters at PARAMS -> the result"
  (declare (type (unsigned-byte 64) params params-size) (type (unsigned-byte 32) ex dsp))
  (if (or (= params 0) (< params-size (if (= ex 1) #x118 #x110)))
      (progn (setq *opus-size* 0) rc-codec-out-of-opus-decoders)
      (opus-work-size (wr32 params) (wr32 (+ params 4)) (wr32 (+ params 8)) (wr32 (+ params 12)) 1
                      (if (= ex 1) (wr32 (+ params 16)) 0) dsp)))

;;; ---- hwopus: the decoders -------------------------------------------------------------------------

(defun hwopus-free (slot)
  "slot SLOT and its decoders back to the pool"
  (declare (type (unsigned-byte 32) slot))
  (let ((ms (aref *hwopus-ms* slot)))
    (when (= (aref *hwopus-used* slot) 1)
      (dotimes (s (oms-streams ms)) (setf (aref *hwopus-dec-used* (aref (oms-dec ms) s)) 0))
      (setf (aref *hwopus-used* slot) 0)))
  nil)

(defun hwopus-open (rate channels streams coupled map-ea multi)
  "a slot with STREAMS decoders of the pool for RATE and CHANNELS (and for a multistream decoder, MULTI 1, its
   COUPLED stereo streams and the mapping at the guest's MAP-EA) -> the slot, or HWOPUS-MAX-DECODERS when no slot,
   too few decoders, or counts that the decoder refuses"
  (declare (type (unsigned-byte 32) rate channels streams coupled multi) (type (unsigned-byte 64) map-ea))
  (let ((slot hwopus-max-decoders) (free 0))
    (declare (type (unsigned-byte 32) slot free))
    (dotimes (i hwopus-max-decoders) (when (and (= slot hwopus-max-decoders) (= (aref *hwopus-used* i) 0)) (setq slot i)))
    (dotimes (i hwopus-pool) (when (= (aref *hwopus-dec-used* i) 0) (setq free (+ free 1))))
    (when (or (= slot hwopus-max-decoders) (< streams 1) (> streams free))
      (return-from hwopus-open hwopus-max-decoders))
    (let ((ms (aref *hwopus-ms* slot)) (s 0))
      (declare (type (unsigned-byte 32) s))
      (dotimes (i hwopus-pool)
        (when (and (< s streams) (= (aref *hwopus-dec-used* i) 0))
          (setf (aref *hwopus-dec-used* i) 1 (aref (oms-dec ms) s) i)
          (setq s (+ s 1))))
      (setf (oms-streams ms) streams (aref *hwopus-used* slot) 1)
      (unless (= (if (= multi 1)
                     (opus-ms-init ms *hwopus-dec* rate channels streams coupled map-ea)
                     (opus-init (aref *hwopus-dec* (aref (oms-dec ms) 0)) rate channels))
                 opus-ok)
        (hwopus-free slot)
        (return-from hwopus-open hwopus-max-decoders))
      (setf (aref *hwopus-rate* slot) rate (aref *hwopus-multi* slot) multi (aref *hwopus-said* slot) 0)
      (when (= multi 0) (setf (oms-channels ms) channels))
      slot)))

(declaim (type (unsigned-byte 32) *hwopus-consumed* *hwopus-samples*))
(defparameter *hwopus-consumed* 0)      ; the last decode's answers
(defparameter *hwopus-samples* 0)

(defun hwopus-decode (self reset in in-size out out-size)
  "decoder object SELF: the packet behind the 8-byte header at IN (a big-endian size and the encoder's final range)
   into OUT, OUT-SIZE bytes; the stream first reset when RESET is not 0 -> the result, the answers in
   *HWOPUS-CONSUMED* and *HWOPUS-SAMPLES*"
  (declare (type (unsigned-byte 32) self reset) (type (unsigned-byte 64) in in-size out out-size))
  (let* ((slot (aref *obj-data* self)) (ms (aref *hwopus-ms* slot)) (multi (aref *hwopus-multi* slot))
         (dec (aref *hwopus-dec* (aref (oms-dec ms) 0))) (channels (oms-channels ms)))
    (declare (type (unsigned-byte 32) slot multi channels))
    (setq *hwopus-consumed* 0 *hwopus-samples* 0)
    (when (or (< in-size 8) (= in 0)) (return-from hwopus-decode rc-codec-lib-opus-invalid-packet))
    (let* ((size (logior (ash (wr8 in) 24) (ash (wr8 (+ in 1)) 16) (ash (wr8 (+ in 2)) 8) (wr8 (+ in 3))))
           (rng (logior (ash (wr8 (+ in 4)) 24) (ash (wr8 (+ in 5)) 16) (ash (wr8 (+ in 6)) 8) (wr8 (+ in 7))))
           (pkt (ldb (byte +aspace-bits+ 0) (+ in 8)))
           (want 0) (n 0))
      (declare (type (unsigned-byte 32) size rng want) (type (signed-byte 32) n))
      (when (or (= size 0) (> size (- in-size 8))) (return-from hwopus-decode rc-codec-lib-opus-invalid-packet))
      ;; the output must hold the packet's samples before the stream changes
      (setq want (opus-samples pkt size (aref *hwopus-rate* slot)))
      (when (or (= want 0) (> (* want channels 2) out-size))
        (return-from hwopus-decode rc-codec-lib-opus-invalid-packet))
      (when (/= reset 0) (if (= multi 1) (opus-ms-reset ms *hwopus-dec*) (opus-reset dec)))
      (setq n (if (= multi 1)
                  (opus-ms-decode ms *hwopus-dec* pkt size (ldb (byte +aspace-bits+ 0) out) want)
                  (opus-decode dec pkt size (ldb (byte +aspace-bits+ 0) out) want)))
      (when (< n 0) (return-from hwopus-decode rc-codec-lib-opus-invalid-packet))
      ;; the header's final range is not checked: a program can leave 0 there; a difference is said once
      (let ((got (if (= multi 1) (opus-ms-final-range ms *hwopus-dec*) (opus-final-range dec))))
        (declare (type (unsigned-byte 32) got))
        (when (and (/= rng 0) (/= got rng) (= (aref *hwopus-said* slot) 0))
          (setf (aref *hwopus-said* slot) 1)
          (ipc-say 1 "hwopus: a packet's final range is " (hex got 8) ", its header says " (hex rng 8))))
      (setq *hwopus-consumed* (+ 8 size) *hwopus-samples* n)
      rc-ok)))

;; a decode command's body: the answers set from HWOPUS-DECODE, PERF (a variable or nil) 0
(defmacro hwopus-decode-command (reset &optional perf)
  `(let ((r (hwopus-decode self ,reset input input-size output output-size)))
     (declare (type (unsigned-byte 32) r))
     (setq consumed *hwopus-consumed* samples *hwopus-samples*)
     ,@(when perf `((setq ,perf 0)))
     r))

;; an IHardwareOpusDecoder for SLOT out into VAR -> the result
(defmacro hwopus-give (var slot)
  (let ((o (gensym "OBJ")) (s (gensym "SLOT")))
    `(let ((,s ,slot))
       (declare (type (unsigned-byte 32) ,s))
       (if (= ,s hwopus-max-decoders)
           rc-codec-out-of-opus-decoders
           (let ((,o (obj-new (iface-of "nn::codec::detail::IHardwareOpusDecoder") (aref *obj-name* self))))
             (declare (type (unsigned-byte 32) ,o))
             (if (= ,o obj-max)
                 (progn (hwopus-free ,s) rc-out-of-handles)
                 (progn (setf (aref *obj-data* ,o) ,s) (setq ,var (+ ,o 1)) rc-ok)))))))

(defun hwopus-open-multi (params params-size ex)
  "a slot for the multistream parameters at PARAMS -> the slot, or HWOPUS-MAX-DECODERS"
  (declare (type (unsigned-byte 64) params params-size) (type (unsigned-byte 32) ex))
  (if (or (= params 0) (< params-size (if (= ex 1) #x118 #x110)))
      hwopus-max-decoders
      (hwopus-open (wr32 params) (wr32 (+ params 4)) (wr32 (+ params 8)) (wr32 (+ params 12))
                   (ldb (byte +aspace-bits+ 0) (+ params (if (= ex 1) #x18 #x10))) 1)))

(defservice hwopus "nn::codec::detail::IHardwareOpusDecoderManager"
  (get-work-buffer-size
   (let ((r (opus-work-size (wr32 params) (wr32 (+ params 4)) 1 0 0 0 0)))
     (declare (type (unsigned-byte 32) r))
     (setq size *opus-size*) r))
  (get-work-buffer-size-ex
   (let ((r (opus-work-size (wr32 params) (wr32 (+ params 4)) 1 0 0 (wr32 (+ params 8)) 0)))
     (declare (type (unsigned-byte 32) r))
     (setq size *opus-size*) r))
  (get-work-buffer-size-ex-ex
   (let ((r (opus-work-size (wr32 params) (wr32 (+ params 4)) 1 0 0 (wr32 (+ params 8)) 1)))
     (declare (type (unsigned-byte 32) r))
     (setq size *opus-size*) r))
  (get-work-buffer-size-for-multi-stream
   (let ((r (opus-multi-size params params-size 0 0))) (declare (type (unsigned-byte 32) r)) (setq size *opus-size*) r))
  (get-work-buffer-size-for-multi-stream-ex
   (let ((r (opus-multi-size params params-size 1 0))) (declare (type (unsigned-byte 32) r)) (setq size *opus-size*) r))
  (get-work-buffer-size-for-multi-stream-ex-ex
   (let ((r (opus-multi-size params params-size 1 1))) (declare (type (unsigned-byte 32) r)) (setq size *opus-size*) r))
  ;; a single stream: COUPLED is CHANNELS - 1, as ScarletNX opens it
  (open-hardware-opus-decoder
   (hwopus-give decoder (hwopus-open (wr32 params) (wr32 (+ params 4)) 1 0 0 0)))
  (open-hardware-opus-decoder-ex
   (hwopus-give decoder (hwopus-open (wr32 params) (wr32 (+ params 4)) 1 0 0 0)))
  (open-hardware-opus-decoder-for-multi-stream (hwopus-give decoder (hwopus-open-multi params params-size 0)))
  (open-hardware-opus-decoder-for-multi-stream-ex (hwopus-give decoder (hwopus-open-multi params params-size 1))))

(defservice hwopusdec "nn::codec::detail::IHardwareOpusDecoder"
  (decode-interleaved-old (hwopus-decode-command 0))
  (decode-interleaved-for-multi-stream-old (hwopus-decode-command 0))
  (decode-interleaved-with-perf-old (hwopus-decode-command 0 perf-us))
  (decode-interleaved-for-multi-stream-with-perf-old (hwopus-decode-command 0 perf-us))
  (decode-interleaved-with-perf-and-reset-old (hwopus-decode-command reset perf-us))
  (decode-interleaved-for-multi-stream-with-perf-and-reset-old (hwopus-decode-command reset perf-us))
  (decode-interleaved (hwopus-decode-command reset perf-us))
  (decode-interleaved-for-multi-stream (hwopus-decode-command reset perf-us)))
