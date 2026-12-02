;;;; display.lisp - the PS4's display: the scan-out buffers, flips, vblanks, and showing a buffer.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The display controller scans out one of up to 16 registered buffers in
;;;; the guest's memory; a flip selects the next. What VideoOut's HLE
;;;; (src/sys/ps4/hle/videoout.lisp) asks for, an lle build's kernel driver
;;;; would: this file does not depend on the HLE.
;;;;
;;;; A buffer is an address, a pixel format (VideoOut's codes), a tiling
;;;; (0: the GPU's Display2DThin, tile mode 10; 1: linear), a size and a
;;;; pitch in pixels. A flip shows it through the presenter: a buffer the
;;;; GPU rendered on the device is shown from its image (src/isel/pm4vk.lisp);
;;;; otherwise its pixels are read from guest memory,
;;;; detiled (isa.pm4's tile-offset) and shown as a picture
;;;; (src/present/picture.lisp).
;;;;
;;;; Buffer labels: one u64 per buffer at +display-labels+ (VideoOut's
;;;; "buffer label address"), 1 while a flip to the buffer is pending and
;;;; 0 once shown.
;;;;
;;;; Vblanks and flips. The display refreshes every 1/60 s of the guest's
;;;; clock (+dsp-refresh-insns+ of *cpu-insns*): DISPLAY-TICK, from the run
;;;; loop and from the scheduler's timer (main.lisp's sched-timer-next/due,
;;;; so a guest whose threads all wait for the vblank is woken at it). A
;;;; flip is queued (DISPLAY-QUEUE-FLIP) and done at a vblank, one per
;;;; vblank (every RATE + 1 with a flip rate), as shadPS4's VideoOutDriver
;;;; does (src/core/libraries/videoout/driver.cpp: SubmitFlip queues, the
;;;; presenter's vblank thread flips, a full queue blocks the submitter
;;;; [SHADPS4]); a full queue here moves the guest's clock to the next
;;;; vblank (the submitter waits for it).
;;;;
;;;; Write-back (switch ps4-write-back, cmake -DXSPE_PS4_WRITE_BACK=ON; off by default:
;;;; it waits for the device at every flip): a flipped buffer the GPU drew is
;;;; copied from its image back into guest memory, laid out as the buffer is
;;;; (Display2DThin re-tiled by tile-offset, or linear), so the CPU reads what
;;;; was drawn. The image's texels are the colour buffer's bytes (the
;;;; target's Vulkan format follows CB_COLOR_INFO's FORMAT and COMP_SWAP:
;;;; src/isa/pm4/derive.lisp), written as they are.
;;;;
;;;; Pixel formats as shadPS4's src/core/libraries/videoout/buffer.h names
;;;; them [SHADPS4].

(in-package :sys.ps4)

(defconstant +display-labels+ (+ +kdata-base+ #xC0000))
(defconstant +display-buffers+ 16)
(defconstant +pf-a8r8g8b8-srgb+ #x80000000)
(defconstant +pf-a8b8g8r8-srgb+ #x80002200)
(defconstant +pf-a2r10g10b10+ #x88060000)
(defconstant +pf-a2r10g10b10-srgb+ #x88000000)
(defconstant +pf-a2r10g10b10-pq+ #x88740000)
(defconstant +pf-a16r16g16b16-float+ #xC1060000)
(defconstant +display-tile-mode+ 10)       ; Display2DThin

(declaim (type (simple-array u32 (16)) *dsp-address* *dsp-format* *dsp-tiling* *dsp-width* *dsp-height* *dsp-pitch*)
         (type u64 *dsp-flips* *dsp-vblanks* *dsp-flip-arg* *dsp-shown*) (type u32 *dsp-current*))
(defparameter *dsp-address* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *dsp-format* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *dsp-tiling* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *dsp-width* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *dsp-height* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *dsp-pitch* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *dsp-flips* 0)
(defparameter *dsp-vblanks* 0)
(defparameter *dsp-flip-arg* 0)
(defparameter *dsp-shown* 0)               ; flips shown through the presenter
(defparameter *dsp-current* #xFFFFFFFF)    ; the buffer on screen, all ones: none

(defconstant +dsp-refresh-insns+ 26666666)   ; 1/60 s of the guest's 1.6 GHz
(defconstant +dsp-queue+ 4)                    ; flips pending at most (shadPS4's driver: 4 per port)

(declaim (type (simple-array u32 (4)) *dsp-q-index*) (type (simple-array u64 (4)) *dsp-q-arg*)
         (type u32 *dsp-q-head* *dsp-q-count* *dsp-rate* *dsp-since-flip*) (type u64 *dsp-next-vblank*))
(defparameter *dsp-q-index* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *dsp-q-arg* (make-array 4 :element-type 'u64 :initial-element 0))
(defparameter *dsp-q-head* 0)
(defparameter *dsp-q-count* 0)
(defparameter *dsp-rate* 0)                    ; flip rate: a flip every RATE + 1 vblanks
(defparameter *dsp-since-flip* 0)
(defparameter *dsp-next-vblank* +dsp-refresh-insns+)

(defun display-vblank ()
  "a vblank: its count; the next pending flip done when the rate allows -> 1 when a flip was done
   (its argument in *dsp-flip-arg*)"
  (setq *dsp-vblanks* (+ *dsp-vblanks* 1) *dsp-since-flip* (+ *dsp-since-flip* 1))
  (if (and (> *dsp-q-count* 0) (> *dsp-since-flip* *dsp-rate*))
      (let ((h *dsp-q-head*))
        (setq *dsp-q-head* (mod (+ h 1) +dsp-queue+) *dsp-q-count* (- *dsp-q-count* 1) *dsp-since-flip* 0)
        (display-flip (aref *dsp-q-index* h) (aref *dsp-q-arg* h))
        1)
      0))

(defun display-vblank-due ()
  "the vblank whose time has come -> 0 none, 1 a vblank, 3 a vblank and a flip"
  (if (>= *cpu-insns* *dsp-next-vblank*)
      (progn
        (setq *dsp-next-vblank* (wrap 64 (+ *dsp-next-vblank* +dsp-refresh-insns+)))
        (when (< *dsp-next-vblank* *cpu-insns*)          ; a long run: no burst of vblanks
          (setq *dsp-next-vblank* (wrap 64 (+ *cpu-insns* +dsp-refresh-insns+))))
        (if (= (display-vblank) 1) 3 1))
      0))

(declaim (notinline display-tick))
(defun display-tick ()
  "the refresh, called by the run loop and the scheduler's timer (the HLE's VideoOut redefines it with
   its events: src/sys/ps4/hle/videoout.lisp)"
  (display-vblank-due)
  nil)

(defun display-queue-flip (i arg)
  "a flip to buffer I with ARG, done at a coming vblank; with the queue full the guest's clock moves to
   the vblanks that make room"
  (declare (type u32 i) (type u64 arg))
  (loop while (>= *dsp-q-count* +dsp-queue+)
        do (setq *cpu-insns* (max *cpu-insns* *dsp-next-vblank*))
           (display-tick))
  (let ((at (mod (+ *dsp-q-head* *dsp-q-count*) +dsp-queue+)))
    (setf (aref *dsp-q-index* at) i (aref *dsp-q-arg* at) arg)
    (setq *dsp-q-count* (+ *dsp-q-count* 1)))
  (when (< i +display-buffers+)
    (mem-write 64 (+ +display-labels+ (* 8 i)) 1 :le))
  nil)

(defun display-register (i address format tiling width height pitch)
  "register buffer I -> 0, or 1 when I is out of range"
  (declare (type u32 i address format tiling width height pitch))
  (if (>= i +display-buffers+)
      1
      (progn
        (setf (aref *dsp-address* i) address (aref *dsp-format* i) format (aref *dsp-tiling* i) tiling
              (aref *dsp-width* i) width (aref *dsp-height* i) height (aref *dsp-pitch* i) pitch)
        (mem-write 64 (+ +display-labels+ (* 8 i)) 0 :le)
        0)))

(defun display-rgba (format w)
  "a pixel word of FORMAT as R G B A bytes, R lowest"
  (declare (type u32 format w))
  (cond ((= format +pf-a8b8g8r8-srgb+) w)
        ((or (= format +pf-a2r10g10b10+) (= format +pf-a2r10g10b10-srgb+) (= format +pf-a2r10g10b10-pq+))
         (logior (ldb (byte 8 22) w) (ash (ldb (byte 8 12) w) 8) (ash (ldb (byte 8 2) w) 16)
                 (ash (* 85 (ldb (byte 2 30) w)) 24)))
        (t (logior (ldb (byte 8 16) w) (logand w #xFF00FF00) (ash (ldb (byte 8 0) w) 16)))))  ; A8R8G8B8

(defun half-unorm8 (h)
  "an IEEE half in [0, 1] as a byte"
  (declare (type u32 h))
  (let ((f (bits16-f32 h)))
    (cond ((not (> f 0.0)) 0) ((>= f 1.0) 255) (t (floor (+ (* f 255.0) 0.5))))))

(defun display-bits (i)
  "buffer I's bits a pixel"
  (declare (type u32 i))
  (if (= (aref *dsp-format* i) +pf-a16r16g16b16-float+) 64 32))

(defun display-pitch (i)
  "buffer I's pixels a row in memory (tiled: aligned as tile mode 10 needs)"
  (declare (type u32 i))
  (let ((p (max (aref *dsp-pitch* i) (aref *dsp-width* i))))
    (declare (type u32 p))
    (if (= (aref *dsp-tiling* i) 0)
        (let ((a (tile-pitch-align +display-tile-mode+ (display-bits i)))) (* a (ceiling p a)))
        p)))

(defun display-rows (i)
  "buffer I's rows in memory (tiled: aligned as tile mode 10 needs)"
  (declare (type u32 i))
  (let ((h (aref *dsp-height* i)))
    (declare (type u32 h))
    (if (= (aref *dsp-tiling* i) 0)
        (let ((a (tile-height-align +display-tile-mode+ (display-bits i)))) (* a (ceiling h a)))
        h)))

(defun display-pixel-at (i x y pitch rows bits)
  "the guest address of buffer I's pixel (X, Y)"
  (declare (type u32 i x y pitch rows bits))
  (wrap 32 (+ (aref *dsp-address* i)
              (if (= (aref *dsp-tiling* i) 0)
                  (tile-offset +display-tile-mode+ bits x y pitch rows)
                  (* (floor bits 8) (+ x (* y pitch)))))))

(defun display-write-back (i)
  "buffer I's image (the GPU drew it) into guest memory, laid out as the buffer is -> 1, or 0 when it
   has none. The frame recorded so far is submitted and waited for"
  (declare (type u32 i))
  (when (>= i +display-buffers+) (return-from display-write-back 0))
  (let* ((bits (display-bits i)) (pitch (display-pitch i)) (rows (display-rows i))
         (w (aref *dsp-width* i)) (h (aref *dsp-height* i)) (bytes (floor bits 8)))
    (declare (type u32 bits pitch rows w h bytes))
    (when (= (pm4vk:present-ps4-read-target (aref *dsp-address* i) w h bytes) 0)
      (return-from display-write-back 0))
    (present:present-flush present:*present*)
    (present:host-vkp-wait)
    (dotimes (y h)
      (dotimes (x w)
        (let ((at (display-pixel-at i x y pitch rows bits)) (o (* bytes (+ x (* y w)))))
          (declare (type u32 at o))
          (mem-write 32 at (present:host-vkp-get o 4) :le)
          (when (= bytes 8) (mem-write 32 (wrap 32 (+ at 4)) (present:host-vkp-get (+ o 4) 4) :le)))))
    1))

(defun display-show (i)
  "show buffer I through the presenter -> 1, or 0 when nothing was shown"
  (declare (type u32 i))
  (when (>= i +display-buffers+) (present:present-show-black) (return-from display-show 0))
  (let ((bits (display-bits i)) (pitch (display-pitch i)) (height (display-rows i)))
    (let* ((w (aref *dsp-width* i)) (h (aref *dsp-height* i)) (base (aref *dsp-address* i))
           (format (aref *dsp-format* i)) (wide (= format +pf-a16r16g16b16-float+)))
      (declare (type u32 w h base format bits pitch height))
      ;; a buffer the GPU drew: its image on the device (and with ps4-write-back in guest memory)
      (let ((image (pm4vk:present-ps4-target-image base)))
        (unless (= image 0)
          (build-case (:ps4-write-back (display-write-back i)))
          (present:present-frame-end present:*present* image)
          (setq *dsp-shown* (+ *dsp-shown* 1))
          (return-from display-show 1)))
      (when (or (= base 0) (= (present:present-picture w h) 0))
        (return-from display-show 0))
      (dotimes (y h)
        (dotimes (x w)
          (let ((at (display-pixel-at i x y pitch height bits)))
            (present:present-picture-put
             (+ x (* y w))
             (if wide
                 (let ((q (mem-read 64 at :le)))
                   (logior (half-unorm8 (ldb (byte 16 0) q)) (ash (half-unorm8 (ldb (byte 16 16) q)) 8)
                           (ash (half-unorm8 (ldb (byte 16 32) q)) 16) #xFF000000))
                 (display-rgba format (mem-read 32 at :le)))))))
      (present:present-show)
      (setq *dsp-shown* (+ *dsp-shown* 1))
      1)))

(defun display-flip (i arg)
  "flip to buffer I (all ones: blank) with the flip argument ARG now; the buffer is shown"
  (declare (type u32 i) (type u64 arg))
  (setq *dsp-flips* (+ *dsp-flips* 1) *dsp-flip-arg* arg *dsp-current* i)
  (say 2 "display: flip " (udec *dsp-flips*) " buffer " (hex i 1))
  (display-show i)
  (when (< i +display-buffers+)
    (mem-write 64 (+ +display-labels+ (* 8 i)) 0 :le))
  nil)
