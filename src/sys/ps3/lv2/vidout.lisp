;;;; vidout.lisp - cellVideoOut (exported by the cellSysutil library).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Scaffold: one primary output, enabled, at the configured resolution.

(in-package :sys.ps3.lv2)

(defconstant cell_video_out_error_not_implemented #x8002B220)
(defconstant cell_video_out_error_illegal_configuration #x8002B221)
(defconstant cell_video_out_error_illegal_parameter #x8002B222)
(defconstant cell_video_out_error_parameter_out_of_range #x8002B223)
(defconstant cell_video_out_error_device_not_found #x8002B224)
(defconstant cell_video_out_error_unsupported_video_out #x8002B225)
(defconstant cell_video_out_error_unsupported_display_mode #x8002B226)

(defconstant cell_video_out_primary 0)
(defconstant cell_video_out_secondary 1)
(defconstant cell_video_out_resolution_1080 1)
(defconstant cell_video_out_resolution_720 2)
(defconstant cell_video_out_resolution_480 4)
(defconstant cell_video_out_resolution_576 5)
(defconstant cell_video_out_output_state_enabled 0)
(defconstant cell_video_out_output_state_disabled 1)
(defconstant cell_video_out_aspect_16_9 2)
(defconstant cell_video_out_scan_mode_progressive 1)
(defconstant cell_video_out_refresh_rate_59_94hz 1)

(define-guest-struct cell-video-out-state
  (state u8) (color-space u8) (reserved u8 6)
  (resolution-id u8) (scan-mode u8) (conversion u8) (aspect u8) (reserved2 u8 2)
  (refresh-rates u16))

(define-guest-struct cell-video-out-resolution
  (width u16) (height u16))

(define-guest-struct cell-video-out-configuration
  (resolution-id u8) (format u8) (aspect u8) (reserved u8 9) (pitch u32))

(declaim (type (unsigned-byte 8) *video-resolution-id* *video-aspect*)
         (type (unsigned-byte 32) *video-pitch*))
(defparameter *video-resolution-id* 2)  ; 720p
(defparameter *video-aspect* 2)         ; 16:9
(defparameter *video-pitch* 0)          ; set by cellVideoOutConfigure

(defun video-resolution-width (id)
  (declare (type (unsigned-byte 32) id))
  (case id (1 1920) (2 1280) (4 720) (5 720) (10 1600) (11 1440) (12 1280) (13 960) (t 0)))

(defun video-resolution-height (id)
  (declare (type (unsigned-byte 32) id))
  (case id ((1 10 11 12 13) 1080) (2 720) (4 480) (5 576) (t 0)))

(defhle "cellSysutil" "cellVideoOutGetState" ((video-out u32) (device-index u32) (state u32))
  (cond ((= state 0) cell_video_out_error_illegal_parameter)
        ((> video-out 1) cell_video_out_error_unsupported_video_out)
        ((/= device-index 0) cell_video_out_error_device_not_found)
        ((= video-out cell_video_out_secondary)
         (guest-fill state (guest-sizeof cell-video-out-state) 0)
         (guest-set cell-video-out-state state state cell_video_out_output_state_disabled)
         cell_ok)
        (t
         (guest-fill state (guest-sizeof cell-video-out-state) 0)
         (guest-set cell-video-out-state state state cell_video_out_output_state_enabled)
         (guest-set cell-video-out-state resolution-id state *video-resolution-id*)
         (guest-set cell-video-out-state scan-mode state cell_video_out_scan_mode_progressive)
         (guest-set cell-video-out-state aspect state *video-aspect*)
         (guest-set cell-video-out-state refresh-rates state cell_video_out_refresh_rate_59_94hz)
         cell_ok)))

(defhle "cellSysutil" "cellVideoOutGetResolution" ((resolution-id u32) (resolution u32))
  (cond ((= resolution 0) cell_video_out_error_illegal_parameter)
        ((= (video-resolution-width resolution-id) 0) cell_video_out_error_illegal_parameter)
        (t (guest-set cell-video-out-resolution width resolution (video-resolution-width resolution-id))
           (guest-set cell-video-out-resolution height resolution (video-resolution-height resolution-id))
           cell_ok)))

(defhle "cellSysutil" "cellVideoOutConfigure"
    ((video-out u32) (config u32) (option u32) (wait-for-event u32))
  (cond ((= config 0) cell_video_out_error_illegal_parameter)
        ((/= video-out cell_video_out_primary) cell_video_out_error_unsupported_video_out)
        (t
         ;; TODO: tell the presenter (RSX) about the new mode
         (setq *video-resolution-id* (guest-ref cell-video-out-configuration resolution-id config))
         (unless (= (guest-ref cell-video-out-configuration aspect config) 0)
           (setq *video-aspect* (guest-ref cell-video-out-configuration aspect config)))
         (setq *video-pitch* (guest-ref cell-video-out-configuration pitch config))
         cell_ok)))

(defhle "cellSysutil" "cellVideoOutGetResolutionAvailability"
    ((video-out u32) (resolution-id u32) (aspect u32) (option u32))
  ;; 1 when available: the scaffold offers the common modes
  (if (and (= video-out cell_video_out_primary) (/= (video-resolution-width resolution-id) 0)) 1 0))

(defhle-todo "cellSysutil"
  "cellVideoOutGetConfiguration" "cellVideoOutGetDeviceInfo" "cellVideoOutGetNumberOfDevice"
  "cellVideoOutRegisterCallback" "cellVideoOutUnregisterCallback")
