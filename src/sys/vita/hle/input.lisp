;;;; input.lisp - the touch panels, the motion sensors and SceCtrl's other calls.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SceTouch: the front panel (port 0, 1920 x 1088 points) and the rear one
;;;; (port 1, 1920 x 890) [VITAHEADERS psp2/touch.h; SCARLETNX
;;;; src/vita/hle/ctrl.c, src/vita/platform/input.c]. Each is the host's
;;;; pointer (lib/hosts.lisp, host-pointer: the window's mouse, its left
;;;; button the front and its right button the rear, or a pad script's touch
;;;; commands): one report while it is touched, its place scaled to the
;;;; panel's, the force 128. A report's ID is new at each touch, as the
;;;; console's are. A panel reports only while its sampling is on
;;;; (sceTouchSetSamplingState). SceTouchData (#x90 bytes): the time stamp
;;;; (64 bits), a status, the report count, then 8 reports of 16 bytes (ID,
;;;; force, x, y as 16 bits, 8 reserved, the info).
;;;;
;;;; SceMotion: a console at rest, level and face up: gravity alone on the
;;;; accelerometer (z -1 g), no rotation, the identity orientation
;;;; [VITAHEADERS psp2/motion.h; SCARLETNX misc.c].
;;;;
;;;; SceCtrl: the negative forms (the buttons' bits inverted), the Ext forms
;;;; (the same pad), the sampling modes, the ports (port 0 the console's own
;;;; controls, a virtual pad as the PS TV has it, the others unpaired), and
;;;; the calls with no effect here (vibration, the light bar, rapid fire)
;;;; [VITAHEADERS psp2/ctrl.h, psp2common/ctrl.h].

(in-package :sys.vita)

(defconstant +touch-err-arg+ #x80350001)
(defconstant +ctrl-err-arg+ #x80340001)
(defconstant +ctrl-err-no-device+ #x80340020)

;;; ---- the touch panels --------------------------------------------------------------------------

(declaim (type (simple-array u32 (2)) *touch-sampling* *touch-id* *touch-down*))
(defparameter *touch-sampling* (make-array 2 :element-type 'u32 :initial-element 0))
(defparameter *touch-id* (make-array 2 :element-type 'u32 :initial-element 0))     ; the last touch's ID
(defparameter *touch-down* (make-array 2 :element-type 'u32 :initial-element 0))   ; 1 while touched

(defun touch-height (port) (declare (type u32 port)) (if (= port 0) 1088 890))

(defun touch-peek (port data count)
  "COUNT SceTouchData of panel PORT at DATA -> COUNT"
  (declare (type u32 port data count))
  (let* ((p (host-pointer port)) (down (if (and (logbitp 32 p) (= (aref *touch-sampling* port) 1)) 1 0)))
    (when (and (= down 1) (= (aref *touch-down* port) 0))
      (setf (aref *touch-id* port) (logand (+ (aref *touch-id* port) 1) 127)))
    (setf (aref *touch-down* port) down)
    (dotimes (i count)
      (let ((d (+ data (* #x90 i))))
        (guest-zero d #x90)
        (mem-write 64 d (process-usec) :le)
        (mem-write 32 (+ d 12) down :le)
        (when (= down 1)
          (mem-write 8 (+ d 16) (aref *touch-id* port))
          (mem-write 8 (+ d 17) 128)
          (mem-write 16 (+ d 18) (floor (* (ldb (byte 16 16) p) 1919) 65535) :le)
          (mem-write 16 (+ d 20) (floor (* (ldb (byte 16 0) p) (- (touch-height port) 1)) 65535) :le))))
    count))

(defun touch-args-bad (port data count)
  (declare (type u32 port data count))
  (or (> port 1) (= data 0) (< count 1) (> count 64)))

(defvhle "sceTouchPeek" (port data count)
  (if (touch-args-bad port data count) +touch-err-arg+ (touch-peek port data count)))
(defvhle "sceTouchPeek2" (port data count)
  (if (touch-args-bad port data count) +touch-err-arg+ (touch-peek port data count)))
;; a read waits for the next sample, which the console takes at each vblank (sys.lisp's pad read)
(defun touch-read (port data count)
  (declare (type u32 port data count))
  (cond ((touch-args-bad port data count) +touch-err-arg+)
        ((= (thread-phase) 1) (set-thread-phase 0) (touch-peek port data count))
        ((= (thread-block-until +w-vblank+ 0 *dsp-next-vblank*) 1) (set-thread-phase 1) 0)
        (t (touch-peek port data count))))
(defvhle "sceTouchRead" (port data count) (touch-read port data count))
(defvhle "sceTouchRead2" (port data count) (touch-read port data count))

(defvhle "sceTouchSetSamplingState" (port state)
  (if (or (> port 1) (> state 1)) +touch-err-arg+ (progn (setf (aref *touch-sampling* port) state) 0)))
(defvhle "sceTouchGetSamplingState" (port out)
  (if (or (> port 1) (= out 0)) +touch-err-arg+ (progn (mem-write 32 out (aref *touch-sampling* port) :le) 0)))

;; SceTouchPanelInfo (#x30 bytes): the active area's and the display's corners (16 bits each), then the
;; force's minimum and maximum (a byte each)
(defvhle "sceTouchGetPanelInfo" (port info)
  (if (or (> port 1) (= info 0))
      +touch-err-arg+
      (progn
        (guest-zero info #x30)
        (mem-write 16 (+ info 4) 1919 :le)
        (mem-write 16 (+ info 6) (- (touch-height port) 1) :le)
        (mem-write 16 (+ info 12) 1919 :le)
        (mem-write 16 (+ info 14) (- (touch-height port) 1) :le)
        (mem-write 8 (+ info 16) 1)
        (mem-write 8 (+ info 17) 128)
        0)))
(defvhle "sceTouchEnableTouchForce" (port) (if (> port 1) +touch-err-arg+ 0))
(defvhle "sceTouchDisableTouchForce" (port) (if (> port 1) +touch-err-arg+ 0))
(defvhle "sceTouchEnableIdleTimerCancelSetting" () 0)

;;; ---- the motion sensors --------------------------------------------------------------------------

(declaim (type u32 *motion-sampling* *motion-count*))
(defparameter *motion-sampling* 0)
(defparameter *motion-count* 0)

(defconstant +f32-one+ #x3F800000)
(defconstant +f32-minus-one+ #xBF800000)

;; SceMotionState (#xF8 bytes): the time stamp, the acceleration and angular velocity (3 floats each),
;; the orientation as a quaternion (#x28) and a rotation matrix (#x38), the NED matrix (#x78), the basic
;; orientation (#xBC), the host's time stamp (#xC8), the magnetic field's stability (#xF4: 2 stable)
(defvhle "sceMotionGetState" (out)
  (if (= out 0)
      #x80360200                                         ; SCE_MOTION_ERROR_DATA_INVALID
      (let ((us (process-usec)))
        (guest-zero out #xF8)
        (mem-write 32 out (wrap 32 us) :le)
        (mem-write 32 (+ out 12) +f32-minus-one+ :le)
        (mem-write 32 (+ out #x34) +f32-one+ :le)
        (dotimes (i 4)
          (mem-write 32 (+ out #x38 (* i 20)) +f32-one+ :le)
          (mem-write 32 (+ out #x78 (* i 20)) +f32-one+ :le))
        (mem-write 32 (+ out #xC4) +f32-one+ :le)
        (mem-write 64 (+ out #xC8) us :le)
        (mem-write 8 (+ out #xF4) 2)
        0)))

;; SceMotionSensorState (#x40 bytes): the accelerometer and the gyro (3 floats each), the time stamp (#x24),
;; the count of states asked (#x28), the host's time stamp (#x30); NUM records
(defvhle "sceMotionGetSensorState" (out num)
  (if (or (= out 0) (= num 0) (> num 64))
      #x80360200
      (let ((us (process-usec)))
        (dotimes (i num)
          (let ((s (+ out (* i #x40))))
            (setq *motion-count* (wrap 32 (+ *motion-count* 1)))
            (guest-zero s #x40)
            (mem-write 32 (+ s 8) +f32-minus-one+ :le)
            (mem-write 32 (+ s #x24) (wrap 32 us) :le)
            (mem-write 32 (+ s #x28) *motion-count* :le)
            (mem-write 64 (+ s #x30) us :le)))
        0)))

;; the basic orientation: face up, (0 0 1)
(defvhle "sceMotionGetBasicOrientation" (out)
  (if (= out 0) #x80360200 (progn (guest-zero out 12) (mem-write 32 (+ out 8) +f32-one+ :le) 0)))
(defvhle "sceMotionStartSampling" ()
  (if (= *motion-sampling* 1) #x80360207 (progn (setq *motion-sampling* 1) 0)))   ; ALREADY_SAMPLING
(defvhle "sceMotionStopSampling" ()
  (if (= *motion-sampling* 0) #x80360206 (progn (setq *motion-sampling* 0) 0)))   ; NOT_SAMPLING
(defvhle "sceMotionReset" () 0)
(defvhle "sceMotionRotateYaw" () 0)
(defvhle "sceMotionSetTiltCorrection" () 0)
(defvhle "sceMotionGetTiltCorrection" () 0)
(defvhle "sceMotionSetDeadband" () 0)
(defvhle "sceMotionGetDeadband" () 0)
(defvhle "sceMotionSetGyroBiasCorrection" () 0)
(defvhle "sceMotionGetGyroBiasCorrection" () 0)
(defvhle "sceMotionMagnetometerOn" () 0)
(defvhle "sceMotionMagnetometerOff" () 0)
(defvhle "sceMotionGetMagnetometerState" () 0)

;;; ---- SceCtrl's other calls ---------------------------------------------------------------------------

(defun ctrl-args-bad (data count)
  (declare (type u32 data count))
  (or (= data 0) (< count 1) (> count 64)))

(defun ctrl-negative (data count)
  "the pad as ctrl-peek gives it, each entry's buttons inverted"
  (declare (type u32 data count))
  (ctrl-peek data count)
  (dotimes (i count)
    (let ((b (+ data (* 32 i) 8))) (mem-write 32 b (logxor (mem-read 32 b :le) #xFFFFFFFF) :le)))
  count)

;; port 0 is the console's controls; the PS TV's ports 1 to 4 hold no pad here
(defmacro ctrl-port-checked ((port data count) &body body)
  `(cond ((ctrl-args-bad ,data ,count) +ctrl-err-arg+)
         ((> ,port 1) +ctrl-err-no-device+)
         (t ,@body)))

(defvhle "sceCtrlPeekBufferPositiveExt" (port data count) (ctrl-port-checked (port data count) (ctrl-peek data count)))
(defvhle "sceCtrlPeekBufferPositiveExt2" (port data count) (ctrl-port-checked (port data count) (ctrl-peek data count)))
(defvhle "sceCtrlPeekBufferNegative" (port data count) (ctrl-port-checked (port data count) (ctrl-negative data count)))
(defvhle "sceCtrlPeekBufferNegative2" (port data count) (ctrl-port-checked (port data count) (ctrl-negative data count)))

(defun ctrl-read (port data count negative)
  "the read forms: the next sample's (at the next vblank)"
  (declare (type u32 port data count negative))
  (cond ((ctrl-args-bad data count) +ctrl-err-arg+)
        ((> port 1) +ctrl-err-no-device+)
        ((= (thread-phase) 1) (set-thread-phase 0) (if (= negative 1) (ctrl-negative data count) (ctrl-peek data count)))
        ((= (thread-block-until +w-vblank+ 0 *dsp-next-vblank*) 1) (set-thread-phase 1) 0)
        (t (if (= negative 1) (ctrl-negative data count) (ctrl-peek data count)))))
(defvhle "sceCtrlReadBufferPositive2" (port data count) (ctrl-read port data count 0))
(defvhle "sceCtrlReadBufferPositiveExt" (port data count) (ctrl-read port data count 0))
(defvhle "sceCtrlReadBufferPositiveExt2" (port data count) (ctrl-read port data count 0))
(defvhle "sceCtrlReadBufferNegative" (port data count) (ctrl-read port data count 1))
(defvhle "sceCtrlReadBufferNegative2" (port data count) (ctrl-read port data count 1))

(defvhle "sceCtrlGetSamplingMode" (out)
  (if (= out 0) +ctrl-err-arg+ (progn (mem-write 32 out *ctrl-mode* :le) 0)))
(defvhle "sceCtrlSetSamplingModeExt" (mode)
  (if (> mode 2) +ctrl-err-arg+ (let ((old *ctrl-mode*)) (setq *ctrl-mode* mode) old)))
(defvhle "sceCtrlGetSamplingModeExt" (out)
  (if (= out 0) +ctrl-err-arg+ (progn (mem-write 32 out *ctrl-mode* :le) 0)))

;; SceCtrlPortInfo (16 bytes): each port's controller type: port 0 SCE_CTRL_TYPE_VIRT (2), the others
;; unpaired (0) (unverified: what a Vita, not a PS TV, gives)
(defvhle "sceCtrlGetControllerPortInfo" (info)
  (if (= info 0) +ctrl-err-arg+ (progn (guest-zero info 16) (mem-write 8 info 2) 0)))
(defvhle "sceCtrlIsMultiControllerSupported" () 0)
(defvhle "sceCtrlGetBatteryInfo" (port out) (if (= out 0) +ctrl-err-arg+ +ctrl-err-no-device+))
;; no vibration, light bar or rapid fire on this console's own controls
(defvhle "sceCtrlSetActuator" (port state) (if (= state 0) +ctrl-err-arg+ +ctrl-err-no-device+))
(defvhle "sceCtrlSetLightBar" (port) +ctrl-err-no-device+)
(defvhle "sceCtrlResetLightBar" (port) +ctrl-err-no-device+)
(defvhle "sceCtrlSetRapidFire" () 0)
(defvhle "sceCtrlClearRapidFire" () 0)
(defvhle "sceCtrlSetButtonIntercept" () 0)
(defvhle "sceCtrlGetButtonIntercept" (out) (unless (= out 0) (mem-write 32 out 0 :le)) 0)
(defvhle "sceCtrlSetAnalogStickCheckMode" () 0)
(defvhle "sceCtrlSetAnalogStickCheckTarget" () 0)
