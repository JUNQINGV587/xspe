;;;; audio.lisp - audren:u's audio device and hwopus's work buffer sizes: the TV output, and no Opus decoder.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/audio.c ([SCARLETNX]; as
;;;; commit 370c8620 has it, before ScarletNX answered the audio device and
;;;; the hardware Opus decoder natively), which is ported from Eden
;;;; (src/core/hle/service/audio/audio_device.cpp, hardware_opus_decoder_manager.cpp)
;;;; and Ryujinx (the work buffer sizes, MIT):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2018, 2024 yuzu Emulator Project (GPL-2.0-or-later)
;;;; SPDX-FileCopyrightText: Copyright Ryujinx Team and Contributors (MIT)
;;;;
;;;; The interfaces are audio.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * audren:u's GetAudioDeviceService and
;;;;     GetAudioDeviceServiceWithRevisionInfo give an IAudioDevice. Its
;;;;     renderer commands have no body here (the renderer is not ported).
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
;;;;   * The kit has no Opus decoder (src/lib/media.lisp has none), so each
;;;;     open answers OutOfOpusDecoders, as ScarletNX does when its decoder
;;;;     cannot be made: the SDK then decodes in its own code.
;;;;
;;;; Results: Switchbrew "Error codes", codec 111.

(in-package :sys.horizon.service)

(defconstant rc-codec-out-of-opus-decoders #x3026F)       ; 111-385 OutOfOpusDecoders
(defconstant rc-codec-invalid-opus-sample-rate #x7D26F)   ; 111-1001 InvalidOpusSampleRate
(defconstant rc-codec-invalid-opus-channel-count #x7D46F) ; 111-1002 InvalidOpusChannelCount
(defconstant audio-name-size #x100)                       ; an AudioDeviceName
(defconstant audio-volume-one #x3F800000)                 ; 1.0f
(defconstant audio-device-events 5)

(declaim (type (unsigned-byte 32) *audio-volume*) (type (unsigned-byte 8) *audio-auto-tune*)
         (type (simple-array (unsigned-byte 32) (640)) *audio-device-ev*))
(defparameter *audio-volume* audio-volume-one)
(defparameter *audio-auto-tune* 0)
;; each device object's five events: system, input, output, input notification, output notification
(defparameter *audio-device-ev* (make-array 640 :element-type '(unsigned-byte 32) :initial-element 0))

;; audio's part of SERVICES-RESET (hooks.lisp)
(defun audio-reset ()
  (setq *audio-volume* audio-volume-one *audio-auto-tune* 0)
  nil)

;; audio's part of OBJ-FREED (hooks.lisp): a device's events go with it
(defun audio-obj-freed (o)
  (declare (type (unsigned-byte 32) o))
  (when (= (aref *obj-iface* o) (iface-of "nn::audio::detail::IAudioDevice"))
    (dotimes (i audio-device-events) (event-unref (aref *audio-device-ev* (+ (* o audio-device-events) i)))))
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

(defservice audren "nn::audio::detail::IAudioRendererManager"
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

;;; ---- hwopus: the work buffer sizes, no decoder ------------------------------------------------------

(defun opus-rate-ok (rate)
  (declare (type (unsigned-byte 32) rate))
  (or (= rate 8000) (= rate 12000) (= rate 16000) (= rate 24000) (= rate 48000)))

(defun opus-align64 (v)
  (declare (type (unsigned-byte 32) v))
  (* 64 (ceiling v 64)))

(declaim (type (unsigned-byte 32) *opus-size*))
(defparameter *opus-size* 0)                            ; the last size OPUS-WORK-SIZE found

(defun opus-refuse ()
  "an open: no decoder can be made here -> OutOfOpusDecoders"
  (ipc-say 1 "hwopus: no Opus decoder here, the open is refused")
  rc-codec-out-of-opus-decoders)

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
  ;; no decoder can be made here: each open is refused as the console refuses one past its last
  (open-hardware-opus-decoder (opus-refuse))
  (open-hardware-opus-decoder-ex (opus-refuse))
  (open-hardware-opus-decoder-for-multi-stream (opus-refuse))
  (open-hardware-opus-decoder-for-multi-stream-ex (opus-refuse)))
