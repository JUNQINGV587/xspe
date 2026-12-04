;;;; hid.lisp - hid:USER: the shared memory the application reads its buttons, circle pad and touch screen from.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; After ScarletNX's src/3ds/services/hid.c ([SCARLETNX], from Azahar's
;;;; hid.cpp, checked against 3DBrew's "HID Shared Memory") (unverified):
;;;; GetIPCHandles gives the block and five events (pad 1, pad 2, the
;;;; accelerometer, the gyroscope, the debug pad). Each section of the block
;;;; starts with the tick of its last wrap of the index and the one before,
;;;; then the index last written: the pad's from 0 (its state at #x1C, eight
;;;; entries of #x10 bytes from #x28: held, pressed, released, the circle
;;;; pad's x and y), the touch screen's from #xA8 (eight of 8 bytes from #xC8:
;;;; x, y, valid). The sensors stay at rest (zeros).
;;;;
;;;; The console samples the pad 234 times a second; here once a frame, at the
;;;; vblank, which is what a program that reads once a frame sees.
;;;;
;;;; The host's pad (src/lib/hosts.lisp: the DualShock's buttons) is the
;;;; 3DS's by position (unverified): circle A, cross B, triangle X, square Y,
;;;; L1 L, R1 R, L2 ZL, R2 ZR; the left stick is the circle pad (#x9C at its
;;;; rim, the direction bits past 40 of it, as Azahar's). The host's pointer
;;;; on the window's lower half, under the upper screen's middle 320 of 400, is
;;;; the touch screen (a pad script's touch front X Y, as the nds takes it).

(in-package :sys.ctr.hle)

(ctr-alias "hid:SPVR" "snx::ctr::hid")

(declaim (type u32 *hid-block* *hid-pad-index* *hid-touch-index* *hid-samples*)
         (type (simple-array u32 (6)) *hid-events*))
(defparameter *hid-block* 0)
(defparameter *hid-events* (make-array 6 :element-type 'u32 :initial-element 0))
(defparameter *hid-pad-index* 0)
(defparameter *hid-touch-index* 0)
(defparameter *hid-samples* 0)

(defun hid-reset ()
  (setq *hid-block* 0 *hid-pad-index* 0 *hid-touch-index* 0 *hid-samples* 0)
  (dotimes (i 6) (setf (aref *hid-events* i) 0))
  nil)

(defctr-service "snx::ctr::hid" get-ipc-handles
  (when (= *hid-block* 0)
    (setq *hid-block* (block-sys #x1000))
    (unless (= *hid-block* 0) (obj-ref *hid-block*))
    (dotimes (i 5) (setf (aref *hid-events* (+ i 1)) (event-new 0))))
  (setq memory (copy-handle *hid-block*) pad1 (copy-handle (aref *hid-events* 1))
        pad2 (copy-handle (aref *hid-events* 2)) accelerometer (copy-handle (aref *hid-events* 3))
        gyroscope (copy-handle (aref *hid-events* 4)) debug-pad (copy-handle (aref *hid-events* 5)))
  (if (= memory 0) +r-out-of-memory+ +ok+))

(defctr-service "snx::ctr::hid" enable-accelerometer +ok+)
(defctr-service "snx::ctr::hid" disable-accelerometer +ok+)
(defctr-service "snx::ctr::hid" enable-gyroscope-low +ok+)
(defctr-service "snx::ctr::hid" disable-gyroscope-low +ok+)
;; 14.375 as a float: a degree a second for each raw unit
(defctr-service "snx::ctr::hid" get-gyroscope-low-raw-to-dps-coefficient (setq coefficient #x41660000) +ok+)
(defctr-service "snx::ctr::hid" get-gyroscope-low-calibrate-param +ok+)
(defctr-service "snx::ctr::hid" get-sound-volume (setq volume #x3F) +ok+)

;;; ---- the samples -----------------------------------------------------------------------------------

(defun pad-buttons (pad)
  "the 3DS's buttons from the host pad's"
  (declare (type u64 pad))
  (logior (if (logbitp 13 pad) #x1 0)
            (if (logbitp 14 pad) #x2 0)
            (if (logbitp 0 pad) #x4 0)
            (if (logbitp 3 pad) #x8 0)
            (if (logbitp 5 pad) #x10 0)
            (if (logbitp 7 pad) #x20 0)
            (if (logbitp 4 pad) #x40 0)
            (if (logbitp 6 pad) #x80 0)
            (if (logbitp 11 pad) #x100 0)
            (if (logbitp 10 pad) #x200 0)
            (if (logbitp 12 pad) #x400 0)
            (if (logbitp 15 pad) #x800 0)
            (if (logbitp 8 pad) #x4000 0)
            (if (logbitp 9 pad) #x8000 0)))

(defun stick-directions (x y)
  "the circle pad's direction bits: right 28, left 29, up 30, down 31, within 60 degrees of an axis"
  (declare (type s32 x y))
  (let ((ax (abs x)) (ay (abs y)) (bits 0))
    (declare (type u32 ax ay bits))
    (when (> (+ (* ax ax) (* ay ay)) 1600)
      (when (and (/= ax 0) (< (* ay 1000) (* ax 1732))) (setq bits (if (> x 0) (ash 1 28) (ash 1 29))))
      (when (or (= ax 0) (> (* ay 1000) (* ax 577))) (setq bits (logior bits (if (> y 0) (ash 1 30) (ash 1 31))))))
    bits))

(defun hid-advance (va section index)
  "SECTION's index is INDEX: at a wrap to 0, the ticks move on"
  (declare (type u32 va section index))
  (when (= index 0)
    (wr64 (+ va section 8) (rd64 (+ va section)))
    (wr64 (+ va section) *ticks*))
  (wr32 (+ va section #x10) index)
  nil)

(defun axis (v)
  "a stick's byte (centred at #x80) as the circle pad's -#x9C..#x9C"
  (declare (type u32 v))
  (let ((d (- (sext 32 (logand v #xFF)) #x80)))
    (declare (type s32 d))
    (floor (* (max -127 d) #x9C) 127)))

;; the pen: the pointer on the window's lower half (the run interface's touch front, as the nds takes it),
;; the lower screen 320 pixels wide centred under the upper's 400
(defun pen-down (p)
  (declare (type u64 p))
  (let ((x (ash (* (ldb (byte 16 16) p) 400) -16)))
    (declare (type u32 x))
    (if (and (logbitp 32 p) (>= (ldb (byte 16 0) p) #x8000) (>= x 40) (< x 360)) 1 0)))

(defun hid-sample ()
  "a pad and touch sample in the block, the pad events signaled"
  (let ((va (if (= *hid-block* 0) 0 (oa *hid-block*))))
    (declare (type u32 va))
    (unless (= va 0)
      (setq *hid-samples* (+ *hid-samples* 1))
      (let* ((pad (host-pad-state 0)) (axes (host-pad-axes 0))
             (x (axis (ash axes -8))) (y (- 0 (axis axes)))
             (state (logior (pad-buttons pad) (stick-directions x y) (if (= (pen-down (host-pointer 0)) 1) #x100000 0)))
             (i *hid-pad-index*) (e (+ va #x28 (* i #x10)))
             (old (rd32 (+ va #x28 (* (logand (+ i 7) 7) #x10)))) (changed (logxor state old)))
        (declare (type u64 pad) (type u32 axes state i e old changed) (type s32 x y))
        (wr32 e state)
        (wr32 (+ e 4) (logand changed state))
        (wr32 (+ e 8) (logand changed old))
        (wr16 (+ e 12) (wrap 16 x))
        (wr16 (+ e 14) (wrap 16 y))
        (wr32 (+ va #x1C) state)
        (hid-advance va 0 i)
        (setq *hid-pad-index* (logand (+ i 1) 7)))
      (let* ((p (host-pointer 0)) (i *hid-touch-index*) (e (+ va #xA8 #x20 (* i 8))) (down (= (pen-down p) 1)))
        (declare (type u64 p) (type u32 i e))
        (wr16 e (if down (- (ash (* (ldb (byte 16 16) p) 400) -16) 40) 0))
        (wr16 (+ e 2) (if down (ash (* (- (ldb (byte 16 0) p) #x8000) 480) -16) 0))
        (wr32 (+ e 4) (if down 1 0))
        (hid-advance va #xA8 i)
        (setq *hid-touch-index* (logand (+ i 1) 7)))
      (signal-obj (aref *hid-events* 1))
      (signal-obj (aref *hid-events* 2))))
  nil)
