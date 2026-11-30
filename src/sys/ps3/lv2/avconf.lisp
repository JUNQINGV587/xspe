;;;; avconf.lisp - cellSysutilAvconfExt (gamma, screen) and cellAudioOut (cellSysutil).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The console's audio output is one HDMI device offering LPCM at 48 kHz
;;;; in 8, 6 and 2 channels; it starts configured for 2-channel LPCM. The
;;;; configuration is state only: cellAudio mixes whatever its ports carry
;;;; and the host plays it (audio.lisp).

(in-package :sys.ps3.lv2)

(defconstant cell_audio_out_error_not_implemented #x8002B240)
(defconstant cell_audio_out_error_illegal_configuration #x8002B241)
(defconstant cell_audio_out_error_illegal_parameter #x8002B242)
(defconstant cell_audio_out_error_parameter_out_of_range #x8002B243)
(defconstant cell_audio_out_error_device_not_found #x8002B244)
(defconstant cell_audio_out_error_unsupported_audio_out #x8002B245)
(defconstant cell_audio_out_error_unsupported_sound_mode #x8002B246)
(defconstant cell_audio_out_error_condition_busy #x8002B247)
(defconstant cell_video_out_error_value_is_not_set #x8002B228)

(defconstant cell_audio_out_primary 0)
(defconstant cell_audio_out_secondary 1)
(defconstant cell_audio_out_port_hdmi 0)
(defconstant cell_audio_out_device_state_available 1)
(defconstant cell_audio_out_output_state_enabled 0)
(defconstant cell_audio_out_coding_type_lpcm 0)
(defconstant cell_audio_out_fs_48khz 4)
(defconstant cell_audio_out_downmixer_type_b 2)
(defconstant cell_audio_out_speaker_layout_2ch 1)
(defconstant cell_audio_out_speaker_layout_6ch_lreclr #x00010000)
(defconstant cell_audio_out_speaker_layout_8ch_lreclrxy #x40000000)

(define-guest-struct cell-audio-out-sound-mode
  (type u8) (channel u8) (fs u8) (reserved u8) (layout u32))

(define-guest-struct cell-audio-out-state
  (state u8) (encoder u8) (reserved u8 6) (down-mixer u32)
  (mode-type u8) (mode-channel u8) (mode-fs u8) (mode-reserved u8) (mode-layout u32))

(define-guest-struct cell-audio-out-device-info
  (port-type u8) (available-mode-count u8) (state u8) (reserved u8 3) (latency u16)
  (modes u8 128))

(define-guest-struct cell-audio-out-configuration
  (channel u8) (encoder u8) (reserved u8 10) (down-mixer u32))

(defconstant audio-out-mode-count 3)

(defun audio-out-mode-channels (i)
  (declare (type (unsigned-byte 32) i))
  (case i (0 8) (1 6) (t 2)))

(defun audio-out-layout (channels)
  (declare (type (unsigned-byte 32) channels))
  (case channels
    (8 cell_audio_out_speaker_layout_8ch_lreclrxy)
    (6 cell_audio_out_speaker_layout_6ch_lreclr)
    (t cell_audio_out_speaker_layout_2ch)))

(declaim (type (unsigned-byte 32) *audio-out-channels* *audio-out-encoder* *audio-out-downmixer*
               *audio-out-mode* *video-out-gamma*))
(defparameter *audio-out-channels* 2)   ; the configuration
(defparameter *audio-out-encoder* 0)
(defparameter *audio-out-downmixer* 0)
(defparameter *audio-out-mode* 2)       ; the sound mode in use (an index of the modes)
(defparameter *video-out-gamma* #x3F800000)   ; 1.0

(defun avconf-reset ()
  (setq *audio-out-channels* 2 *audio-out-encoder* 0 *audio-out-downmixer* 0
        *audio-out-mode* 2 *video-out-gamma* (f32-bits 1.0)))

(defun audio-out-write-mode (ea i)
  "the sound mode I at EA"
  (declare (type (unsigned-byte 32) ea i))
  (let ((ch (audio-out-mode-channels i)))
    (guest-set cell-audio-out-sound-mode type ea cell_audio_out_coding_type_lpcm)
    (guest-set cell-audio-out-sound-mode channel ea ch)
    (guest-set cell-audio-out-sound-mode fs ea cell_audio_out_fs_48khz)
    (guest-set cell-audio-out-sound-mode reserved ea 0)
    (guest-set cell-audio-out-sound-mode layout ea (audio-out-layout ch))))

;;; ---- cellAudioOut (cellSysutil) ------------------------------------------------------

(defhle "cellSysutil" "cellAudioOutGetNumberOfDevice" ((audio-out u32))
  (case audio-out
    (0 1)
    (1 0)
    (t cell_audio_out_error_illegal_parameter)))

(defhle "cellSysutil" "cellAudioOutGetState" ((audio-out u32) (device-index u32) (state u32))
  (cond
    ((= state 0) cell_audio_out_error_illegal_parameter)
    ((> audio-out cell_audio_out_secondary) cell_audio_out_error_illegal_parameter)
    ((or (= audio-out cell_audio_out_secondary) (/= device-index 0))
     cell_audio_out_error_parameter_out_of_range)
    (t
     (guest-fill state (guest-sizeof cell-audio-out-state) 0)
     (guest-set cell-audio-out-state state state cell_audio_out_output_state_enabled)
     (guest-set cell-audio-out-state encoder state *audio-out-encoder*)
     (guest-set cell-audio-out-state down-mixer state *audio-out-downmixer*)
     (audio-out-write-mode (+ state (guest-offset cell-audio-out-state mode-type)) *audio-out-mode*)
     cell_ok)))

(defhle "cellSysutil" "cellAudioOutGetDeviceInfo" ((audio-out u32) (device-index u32) (info u32))
  (cond
    ((= info 0) cell_audio_out_error_illegal_parameter)
    ((> audio-out cell_audio_out_secondary) cell_audio_out_error_illegal_parameter)
    ((= audio-out cell_audio_out_secondary)
     (guest-fill info (guest-sizeof cell-audio-out-device-info) 0) cell_ok)
    ((/= device-index 0) cell_audio_out_error_parameter_out_of_range)
    (t
     (guest-fill info (guest-sizeof cell-audio-out-device-info) 0)
     (guest-set cell-audio-out-device-info port-type info cell_audio_out_port_hdmi)
     (guest-set cell-audio-out-device-info available-mode-count info audio-out-mode-count)
     (guest-set cell-audio-out-device-info state info cell_audio_out_device_state_available)
     (guest-set cell-audio-out-device-info latency info 13)
     (dotimes (i audio-out-mode-count)
       (audio-out-write-mode (+ info (guest-offset cell-audio-out-device-info modes) (* 8 i)) i))
     cell_ok)))

;; -> the most channels a sound mode of TYPE at FS offers (0: none)
(defhle "cellSysutil" "cellAudioOutGetSoundAvailability" ((audio-out u32) (type u32) (fs u32) (option u32))
  (if (and (= audio-out cell_audio_out_primary) (= type cell_audio_out_coding_type_lpcm)
           (= fs cell_audio_out_fs_48khz))
      8
      0))

(defhle "cellSysutil" "cellAudioOutGetSoundAvailability2"
    ((audio-out u32) (type u32) (fs u32) (ch u32) (option u32))
  (if (and (= audio-out cell_audio_out_primary) (= type cell_audio_out_coding_type_lpcm)
           (= fs cell_audio_out_fs_48khz) (or (= ch 2) (= ch 6) (= ch 8)))
      ch
      0))

(defhle "cellSysutil" "cellAudioOutConfigure" ((audio-out u32) (config u32) (option u32) (wait u32))
  (cond
    ((= config 0) cell_audio_out_error_illegal_parameter)
    ((= audio-out cell_audio_out_secondary) cell_audio_out_error_unsupported_audio_out)
    ((/= audio-out cell_audio_out_primary) cell_audio_out_error_illegal_parameter)
    (t
     (let ((ch (guest-ref cell-audio-out-configuration channel config))
           (enc (guest-ref cell-audio-out-configuration encoder config))
           (dm (guest-ref cell-audio-out-configuration down-mixer config)))
       (setq *audio-out-channels* ch *audio-out-encoder* enc)
       ;; an invalid down-mixer keeps the previous one, as the PS3 does
       (when (<= dm cell_audio_out_downmixer_type_b) (setq *audio-out-downmixer* dm))
       ;; the matching sound mode, else the previous one stays
       (dotimes (i audio-out-mode-count)
         (when (and (= enc cell_audio_out_coding_type_lpcm) (= ch (audio-out-mode-channels i)))
           (setq *audio-out-mode* i)))
       ;; TODO: CELL_AUDIO_OUT_EVENT callbacks when WAIT is 0
       cell_ok))))

(defhle "cellSysutil" "cellAudioOutGetConfiguration" ((audio-out u32) (config u32) (option u32))
  (cond
    ((= config 0) cell_audio_out_error_illegal_parameter)
    ((= audio-out cell_audio_out_secondary) cell_audio_out_error_unsupported_audio_out)
    ((/= audio-out cell_audio_out_primary) cell_audio_out_error_illegal_parameter)
    (t
     (guest-fill config (guest-sizeof cell-audio-out-configuration) 0)
     (guest-set cell-audio-out-configuration channel config *audio-out-channels*)
     (guest-set cell-audio-out-configuration encoder config *audio-out-encoder*)
     (guest-set cell-audio-out-configuration down-mixer config *audio-out-downmixer*)
     cell_ok)))

(defhle-todo "cellSysutil"
  "cellAudioOutSetCopyControl" "cellAudioOutRegisterCallback" "cellAudioOutUnregisterCallback")

;;; ---- cellSysutilAvconfExt -------------------------------------------------------------

(defhle "cellSysutilAvconfExt" "cellVideoOutSetGamma" ((video-out u32) (gamma f32))
  (cond ((or (< gamma 0.8) (> gamma 1.2) (f32-nan-p gamma)) cell_video_out_error_parameter_out_of_range)
        ((/= video-out cell_video_out_primary) cell_video_out_error_unsupported_video_out)
        (t (setq *video-out-gamma* (f32-bits gamma)) cell_ok)))

(defhle "cellSysutilAvconfExt" "cellVideoOutGetGamma" ((video-out u32) (gamma u32))
  (cond ((= gamma 0) cell_video_out_error_illegal_parameter)
        ((/= video-out cell_video_out_primary) cell_video_out_error_unsupported_video_out)
        (t (mem-write 32 gamma *video-out-gamma*) cell_ok)))

;; the screen size in inches is known only for a 3D display: not set here
(defhle "cellSysutilAvconfExt" "cellVideoOutGetScreenSize" ((video-out u32) (screen-size u32))
  (cond ((= screen-size 0) cell_video_out_error_illegal_parameter)
        ((/= video-out cell_video_out_primary) cell_video_out_error_unsupported_video_out)
        (t cell_video_out_error_value_is_not_set)))

(defhle "cellSysutilAvconfExt" "cellAudioOutGetAvailableDeviceInfo" ((count u32) (info u32))
  ;; no USB or Bluetooth audio devices
  (if (= count 0) cell_audio_out_error_illegal_parameter 0))

(defhle "cellSysutilAvconfExt" "cellAudioInGetAvailableDeviceInfo" ((count u32) (info u32))
  ;; no microphones
  (if (= count 0) cell_audio_out_error_illegal_parameter 0))

(defhle-todo "cellSysutilAvconfExt"
  "cellAudioOutUnregisterDevice" "cellAudioOutGetDeviceInfo2" "cellVideoOutSetXVColor"
  "cellVideoOutSetupDisplay" "cellAudioInGetDeviceInfo" "cellVideoOutConvertCursorColor"
  "cellAudioOutRegisterDevice" "cellAudioOutSetDeviceMode" "cellAudioInSetDeviceMode"
  "cellAudioInRegisterDevice" "cellAudioInUnregisterDevice" "cellVideoOutSetCopyControl"
  "cellVideoOutConfigure2" "cellAudioOutGetConfiguration2" "cellAudioOutConfigure2"
  "cellVideoOutGetResolutionAvailability2")
