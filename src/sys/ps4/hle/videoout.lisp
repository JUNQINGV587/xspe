;;;; videoout.lisp - libSceVideoOut's HLE: the main port, its buffers, flips, vblanks and their events.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One port (the main bus, handle 1) at 1920 x 1080, 59.94 Hz. Buffers
;;;; and flips go to the machine's display (src/sys/ps4/display.lisp),
;;;; which shows a flipped buffer at once; the flip's event (ident 6,
;;;; filter VideoOut, data: the flip argument << 16) and a vblank event
;;;; (ident 7) are triggered on the event queues that asked for them
;;;; (src/sys/orbis/hle/equeue.lisp). Waiting for a vblank moves the
;;;; guest's clock by a refresh period (1/60 s).
;;;;
;;;; Structures (SceVideoOutBufferAttribute, FlipStatus, VblankStatus,
;;;; ResolutionStatus), names, NIDs and error codes as shadPS4's
;;;; src/core/libraries/videoout/{video_out,buffer,driver}.{h,cpp} declare
;;;; them [SHADPS4].

(in-package :sys.ps4)

(defconstant +vo-handle+ 1)
(defconstant +vo-error-invalid-handle+ #x8029000B)
(defconstant +vo-error-invalid-event+ #x80290009)
(defconstant +vo-flip-ident+ 6)
(defconstant +vo-vblank-ident+ 7)
(defconstant +vo-filter+ #xFFF3)            ; -13
(defconstant +vo-refresh-insns+ 26666666)   ; 1/60 s of the guest's 1.6 GHz

(defmacro stack-arg (i)
  "the (I+7)th integer argument of an HLE function: on the stack above the return address"
  `(mem-read 64 (+ (aref (isa.x86:x86-gprs cpu) 4) ,(+ 8 (* 8 i))) :le))

(declaim (type u32 *vo-groups*))
(defparameter *vo-groups* 0)

(defhle "libSceVideoOut" "sceVideoOutOpen" (user bus index param)
  (if (= bus 0) +vo-handle+ #x80290002))
(defhle "libSceVideoOut" "sceVideoOutClose" (handle) 0)

;; (*attr format tiling aspect width height [stack] pitch): SceVideoOutBufferAttribute {u32 format;
;; s32 tiling; s32 aspect; u32 width, height, pitch; u32 option, reserved0; u64 reserved1}
(defhle "libSceVideoOut" "sceVideoOutSetBufferAttribute" (attr format tiling aspect width height)
  (mem-write 32 attr format :le) (mem-write 32 (+ attr 4) tiling :le) (mem-write 32 (+ attr 8) aspect :le)
  (mem-write 32 (+ attr 12) width :le) (mem-write 32 (+ attr 16) height :le)
  (mem-write 32 (+ attr 20) (stack-arg 0) :le) (mem-write 32 (+ attr 24) 0 :le)
  (mem-write 32 (+ attr 28) 0 :le) (mem-write 64 (+ attr 32) 0 :le)
  0)

;; (handle start *addresses count *attr) -> the attribute group's index
(defhle "libSceVideoOut" "sceVideoOutRegisterBuffers" (handle start addresses count attr)
  (if (/= handle +vo-handle+)
      +vo-error-invalid-handle+
      (progn
        (dotimes (i (min count 16))
          (let ((a (mem-read 64 (+ addresses (* 8 i)) :le)))
            (display-register (wrap 32 (+ start i)) (wrap 32 a) (mem-read 32 attr :le) (mem-read 32 (+ attr 4) :le)
                              (mem-read 32 (+ attr 12) :le) (mem-read 32 (+ attr 16) :le)
                              (mem-read 32 (+ attr 20) :le))
            (say 1 "videoout: buffer " (udec (+ start i)) " at " (hex a 8) " " (udec (mem-read 32 (+ attr 12) :le))
                 "x" (udec (mem-read 32 (+ attr 16) :le)) " format " (hex (mem-read 32 attr :le) 8)
                 " tiling " (udec (mem-read 32 (+ attr 4) :le)))))
        (let ((g *vo-groups*))
          (setq *vo-groups* (min 3 (+ g 1)))
          g))))
(defhle "libSceVideoOut" "sceVideoOutUnregisterBuffers" (handle group) 0)
(defhle "libSceVideoOut" "sceVideoOutSetFlipRate" (handle rate) 0)
(defhle "libSceVideoOut" "sceVideoOutSetWindowModeMargins" (handle top bottom) 0)
(defhle "libSceVideoOut" "sceVideoOutAdjustColor" (handle settings) 0)
(defhle "libSceVideoOut" "sceVideoOutColorSettingsSetGamma" (settings)
  (mem-write 32 settings #x3F800000 :le)     ; the gamma, a float argument (XMM0), taken as 1.0
  0)
(defhle "libSceVideoOut" "sceVideoOutGetDeviceCapabilityInfo" (handle info)
  (mem-write 64 info 0 :le)
  0)

(defhle "libSceVideoOut" "sceVideoOutAddFlipEvent" (eq handle udata)
  (sys.orbis::equeue-add eq +vo-flip-ident+ +vo-filter+ #x21 udata))     ; EV_ADD | EV_CLEAR
(defhle "libSceVideoOut" "sceVideoOutAddVblankEvent" (eq handle udata)
  (sys.orbis::equeue-add eq +vo-vblank-ident+ +vo-filter+ #x21 udata))
(defhle "libSceVideoOut" "sceVideoOutDeleteFlipEvent" (eq handle)
  (sys.orbis::equeue-delete eq +vo-flip-ident+ +vo-filter+))
(defhle "libSceVideoOut" "sceVideoOutDeleteVblankEvent" (eq handle)
  (sys.orbis::equeue-delete eq +vo-vblank-ident+ +vo-filter+))

(defun vo-flip (index arg)
  "flip to buffer INDEX with argument ARG, and its events"
  (declare (type u64 index arg))
  (display-flip (wrap 32 index) arg)
  (sys.orbis::equeue-trigger +vo-flip-ident+ +vo-filter+ (wrap 64 (ash arg 16)))
  (sys.orbis::equeue-trigger +vo-vblank-ident+ +vo-filter+ 0)
  0)

;; (handle index mode arg)
(defhle "libSceVideoOut" "sceVideoOutSubmitFlip" (handle index mode arg)
  (if (/= handle +vo-handle+) +vo-error-invalid-handle+ (vo-flip index arg)))

;; FlipStatus {u64 count, process_time, tsc; s64 flip_arg; u64 submit_tsc, reserved0;
;;             s32 gc_queue_num, flip_pending_num, current_buffer; u32 reserved1}
(defhle "libSceVideoOut" "sceVideoOutGetFlipStatus" (handle status)
  (mem-write 64 status *dsp-flips* :le) (mem-write 64 (+ status 8) (floor *cpu-insns* 1600) :le)
  (mem-write 64 (+ status 16) *cpu-insns* :le) (mem-write 64 (+ status 24) *dsp-flip-arg* :le)
  (mem-write 64 (+ status 32) *cpu-insns* :le) (mem-write 64 (+ status 40) 0 :le)
  (mem-write 32 (+ status 48) 0 :le) (mem-write 32 (+ status 52) 0 :le)
  (mem-write 32 (+ status 56) *dsp-current* :le) (mem-write 32 (+ status 60) 0 :le)
  0)
(defhle "libSceVideoOut" "sceVideoOutIsFlipPending" (handle) 0)

;; VblankStatus {u64 count, process_time, tsc, reserved; u8 flags}
(defhle "libSceVideoOut" "sceVideoOutGetVblankStatus" (handle status)
  (mem-write 64 status *dsp-vblanks* :le) (mem-write 64 (+ status 8) (floor *cpu-insns* 1600) :le)
  (mem-write 64 (+ status 16) *cpu-insns* :le) (mem-write 64 (+ status 24) 0 :le)
  (mem-write 8 (+ status 32) 0 :le)
  0)
(defhle "libSceVideoOut" "sceVideoOutWaitVblank" (handle)
  (setq *cpu-insns* (wrap 64 (+ *cpu-insns* +vo-refresh-insns+)) *dsp-vblanks* (+ *dsp-vblanks* 1))
  (sys.orbis::equeue-trigger +vo-vblank-ident+ +vo-filter+ 0)
  0)

;; ResolutionStatus {s32 full_width, full_height, pane_width, pane_height; u64 refresh_rate;
;;                   f32 screen_size_in_inch; u16 flags, reserved0; u32 reserved1[3]}
(defhle "libSceVideoOut" "sceVideoOutGetResolutionStatus" (handle status)
  (mem-write 32 status 1920 :le) (mem-write 32 (+ status 4) 1080 :le)
  (mem-write 32 (+ status 8) 1920 :le) (mem-write 32 (+ status 12) 1080 :le)
  (mem-write 64 (+ status 16) 3 :le)                  ; 59.94 Hz
  (mem-write 32 (+ status 24) #x42480000 :le)         ; 50.0 inches
  (mem-write 32 (+ status 28) 0 :le) (mem-write 64 (+ status 32) 0 :le) (mem-write 32 (+ status 40) 0 :le)
  0)

;; (handle *label_addr) -> the number of labels
(defhle "libSceVideoOut" "sceVideoOutGetBufferLabelAddress" (handle out)
  (mem-write 64 out +display-labels+ :le)
  16)

(defhle "libSceVideoOut" "sceVideoOutGetEventId" (ev)
  (if (/= (mem-read 16 (+ ev 8) :le) +vo-filter+)
      +vo-error-invalid-event+
      (case (mem-read 64 ev :le) (6 0) (7 1) (otherwise +vo-error-invalid-event+))))
(defhle "libSceVideoOut" "sceVideoOutGetEventData" (ev out)
  (if (/= (mem-read 16 (+ ev 8) :le) +vo-filter+)
      +vo-error-invalid-event+
      (let ((d (mem-read 64 (+ ev 16) :le)))
        (mem-write 64 out (if (logbitp 63 d) (logior (ash d -16) #xFFFF000000000000) (ash d -16)) :le)
        0)))
(defhle "libSceVideoOut" "sceVideoOutGetEventCount" (ev)
  (if (/= (mem-read 16 (+ ev 8) :le) +vo-filter+)
      +vo-error-invalid-event+
      (ldb (byte 4 12) (mem-read 64 (+ ev 16) :le))))

;; Mode {u32 size; u8 encoding, range, colorimetry, depth; u64 refresh_rate, resolution; u8 reserved[8]}:
;; "any" is every byte all ones but the size [SHADPS4] (video_out.cpp)
(defhle "libSceVideoOut" "sceVideoOutModeSetAny_" (mode size)
  (dotimes (i (min size 64)) (mem-write 8 (+ mode i) #xFF :le))
  (mem-write 32 mode size :le)
  0)
;; (handle reserved *mode *options size-mode size-options): the one port takes any mode (SDR)
(defhle "libSceVideoOut" "sceVideoOutConfigureOutputMode_" (handle reserved mode options)
  (cond ((/= handle +vo-handle+) +vo-error-invalid-handle+)
        ((/= reserved 0) #x80290001)
        (t 0)))

;; the display's refresh: every 1/60 s of the guest's clock a vblank (its count, its event); the
;; machine's run loop calls DISPLAY-TICK (display.lisp's does nothing: the LLE has no events yet)
(declaim (type u64 *vo-next-vblank*))
(defparameter *vo-next-vblank* +vo-refresh-insns+)
(defun display-tick ()
  "a vblank when its time has come"
  (when (>= *cpu-insns* *vo-next-vblank*)
    (setq *dsp-vblanks* (+ *dsp-vblanks* 1)
          *vo-next-vblank* (wrap 64 (+ *cpu-insns* +vo-refresh-insns+)))
    (sys.orbis::equeue-trigger +vo-vblank-ident+ +vo-filter+ 0))
  nil)
