;;;; pad.lisp - cellPad (exported by the sys_io library).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Pads come from the host (hosts.lisp): host-pad-state gives the
;;;; connection and the digital buttons, host-pad-axes the two sticks (the
;;;; unix resolute has no input devices; with SDL 3 the keyboard and the
;;;; first gamepad are pad 0, docs/run.md). The pressure of a pressed
;;;; button is full (255) in press mode; the motion sensors are at rest.

(in-package :sys.ps3.lv2)

(defconstant cell_pad_error_fatal #x80121101)
(defconstant cell_pad_error_invalid_parameter #x80121102)
(defconstant cell_pad_error_already_initialized #x80121103)
(defconstant cell_pad_error_uninitialized #x80121104)
(defconstant cell_pad_error_resource_allocation_failed #x80121105)
(defconstant cell_pad_error_data_read_failed #x80121106)
(defconstant cell_pad_error_no_device #x80121107)
(defconstant cell_pad_error_unsupported_gamepad #x80121108)
(defconstant cell_pad_error_too_many_devices #x80121109)
(defconstant cell_pad_error_ebusy #x8012110A)

(defconstant cell_max_pads 127)
(defconstant cell_pad_max_port_num 7)
(defconstant cell_pad_max_codes 64)
(defconstant cell_pad_status_connected 1)
(defconstant cell_pad_capability_ps3_conformity 1)
(defconstant cell_pad_dev_type_standard 0)

(define-guest-struct cell-pad-data
  (len s32) (button u16 64))

(define-guest-struct cell-pad-info2
  (max-connect u32) (now-connect u32) (system-info u32)
  (port-status u32 7) (port-setting u32 7) (device-capability u32 7) (device-type u32 7))

(defconstant cell_pad_setting_press_on 2)
(defconstant cell_pad_setting_sensor_on 4)

(declaim (type (unsigned-byte 32) *pad-max-connect*)
         (type (simple-array (unsigned-byte 32) (7)) *pad-setting*))
(defparameter *pad-max-connect* 0)   ; 0 = not initialised
(defparameter *pad-setting* (make-array 7 :element-type '(unsigned-byte 32) :initial-element 0))

;; the pressure entries of CellPadData (from button[8]) and the digital bit
;; each follows: (index digital-byte mask)
(defmacro pad-put-pressure (data d1 d2)
  `(progn
     ,@(mapcar (lambda (e)
                 (destructuring-bind (i byte mask) e
                   `(guest-set cell-pad-data button ,data ,i
                               (if (logtest ,(if (= byte 1) d1 d2) ,mask) 255 0))))
               '((8 1 #x20) (9 1 #x80) (10 1 #x10) (11 1 #x40)        ; right left up down
                 (12 2 #x10) (13 2 #x20) (14 2 #x40) (15 2 #x80)      ; triangle circle cross square
                 (16 2 #x04) (17 2 #x08) (18 2 #x01) (19 2 #x02)))))  ; L1 R1 L2 R2

(defun pad-connected (port)
  (declare (type (unsigned-byte 32) port))
  (logtest (host-pad-state port) (ash 1 32)))

(defhle "sys_io" "cellPadInit" ((max-connect u32))
  (cond ((/= *pad-max-connect* 0) cell_pad_error_already_initialized)
        ((or (= max-connect 0) (> max-connect cell_max_pads)) cell_pad_error_invalid_parameter)
        (t (setq *pad-max-connect* (min max-connect cell_pad_max_port_num))
           (dotimes (i cell_pad_max_port_num) (setf (aref *pad-setting* i) 0))
           cell_ok)))

(defhle "sys_io" "cellPadEnd" ()
  (if (= *pad-max-connect* 0)
      cell_pad_error_uninitialized
      (progn (setq *pad-max-connect* 0) cell_ok)))

(defhle "sys_io" "cellPadGetData" ((port-no u32) (data u32))
  (cond ((= *pad-max-connect* 0) cell_pad_error_uninitialized)
        ((or (>= port-no cell_max_pads) (= data 0)) cell_pad_error_invalid_parameter)
        ((or (>= port-no *pad-max-connect*) (not (pad-connected port-no))) cell_pad_error_no_device)
        (t
         (let ((s (host-pad-state port-no)))
           (guest-fill data (guest-sizeof cell-pad-data) 0)
           ;; TODO: report len 0 when nothing changed since the last read
           (guest-set cell-pad-data len data 24)
           (guest-set cell-pad-data button data 2 (ldb (byte 8 0) s))
           (guest-set cell-pad-data button data 3 (ldb (byte 8 8) s))
           ;; right stick x y, left stick x y: 0..255, centred at #x80
           (let ((axes (host-pad-axes port-no)))
             (dotimes (i 4) (guest-set cell-pad-data button data (+ 4 i) (ldb (byte 8 (- 24 (* 8 i))) axes))))
           ;; pressure: right, left, up, down, triangle, circle, cross, square, L1, R1, L2, R2
           (when (logtest (aref *pad-setting* port-no) cell_pad_setting_press_on)
             (let ((d1 (ldb (byte 8 0) s)) (d2 (ldb (byte 8 8) s)))
               (pad-put-pressure data d1 d2)))
           ;; sensors centred at 512, gravity 399 (TODO: motion from the host)
           (dotimes (i 3) (guest-set cell-pad-data button data (+ 20 i) 512))
           (guest-set cell-pad-data button data 23 399)
           cell_ok))))

(defhle "sys_io" "cellPadGetInfo2" ((info u32))
  (cond ((= *pad-max-connect* 0) cell_pad_error_uninitialized)
        ((= info 0) cell_pad_error_invalid_parameter)
        (t
         (let ((now 0))
           (declare (type (unsigned-byte 32) now))
           (guest-fill info (guest-sizeof cell-pad-info2) 0)
           (guest-set cell-pad-info2 max-connect info *pad-max-connect*)
           (dotimes (p cell_pad_max_port_num)
             (when (and (< p *pad-max-connect*) (pad-connected p))
               (setq now (+ now 1))
               (guest-set cell-pad-info2 port-status info p cell_pad_status_connected)
               (guest-set cell-pad-info2 device-capability info p cell_pad_capability_ps3_conformity)
               (guest-set cell-pad-info2 device-type info p cell_pad_dev_type_standard))
             (when (< p *pad-max-connect*)
               (guest-set cell-pad-info2 port-setting info p (aref *pad-setting* p))))
           (guest-set cell-pad-info2 now-connect info now)
           cell_ok))))

(defhle "sys_io" "cellPadSetPortSetting" ((port-no u32) (setting u32))
  (cond ((= *pad-max-connect* 0) cell_pad_error_uninitialized)
        ((>= port-no cell_pad_max_port_num) cell_pad_error_invalid_parameter)
        (t (setf (aref *pad-setting* port-no) setting) cell_ok)))

;; the actuators (rumble): accepted, not passed on to the host
(defhle "sys_io" "cellPadSetActDirect" ((port-no u32) (param u32))
  (cond ((= *pad-max-connect* 0) cell_pad_error_uninitialized)
        ((or (>= port-no cell_max_pads) (= param 0)) cell_pad_error_invalid_parameter)
        ((or (>= port-no *pad-max-connect*) (not (pad-connected port-no))) cell_pad_error_no_device)
        (t cell_ok)))

(defhle-todo "sys_io"
  "cellPadClearBuf" "cellPadGetInfo"
  "cellPadGetCapabilityInfo" "cellPadInfoPressMode" "cellPadInfoSensorMode"
  "cellPadSetPressMode" "cellPadSetSensorMode" "cellPadGetDataExtra" "cellPadGetRawData")
