;;;; presentvd.lisp - the PS3's RSX events to the presenter on a 3dfx Voodoo (XSPE_GPU=voodoo), present.lisp's
;;;; place in that build.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The baseline (docs/design.md, "The PS3 on a 32-bit host"): a flip shows the display buffer it selects, as
;;;; the machine holds it in RSX local memory, as a picture (src/present/vdframe.lisp: LFB writes into the
;;;; front buffer). The buffer is A8R8G8B8 (cellGcmSetDisplayBuffer's only colour format *(unverified)*), each
;;;; pixel a big-endian word A R G B; it is shrunk by the smallest whole step that fits the Voodoo's screen
;;;; (+VD-SCREEN-W+ x +VD-SCREEN-H+), one pixel in STEP of each row and column (nearest, no filter). So the
;;;; frames the CPU writes show; the RSX's draws do not reach the card yet (a pair of the RSX with the Voodoo,
;;;; src/isel/rsxvd.lisp, is to draw them): they are counted, and the run's summary says how many.

(defpackage :sys.ps3.present
  (:use :cl :core :lib :isa.rsx)
  (:export #:ps3-present-status #:ps3-present-forget-uploads #:ps3-trace-until))

(in-package :sys.ps3.present)

(declaim (type u32 *vd-flips* *vd-shown* *vd-draws*))
(defvar *vd-flips* 0 "flips seen while the presenter is open")
(defvar *vd-shown* 0 "flips shown as a picture")
(defvar *vd-draws* 0 "RSX draws, which the card does not draw yet")

(defun vd-show-display (rsx)
  "the display buffer of the last flip as the picture, shrunk to the screen; nothing for a buffer not registered"
  (declare (type rsx rsx))
  (let* ((b (ldb (byte 3 0) (rsx-flip-buffer rsx)))
         (w (aref (rsx-display-width rsx) b)) (h (aref (rsx-display-height rsx) b))
         (pitch (aref (rsx-display-pitch rsx) b))
         (base (wrap 32 (+ (rsx-local-base rsx) (aref (rsx-display-offset rsx) b)))))
    (declare (type u32 b w h pitch base))
    (when (or (= w 0) (= h 0) (>= b (max 1 (rsx-display-count rsx))))
      (return-from vd-show-display nil))
    (when (= pitch 0) (setq pitch (* 4 w)))
    (let* ((step (max 1 (max (ceiling w isa.voodoo::+vd-screen-w+) (ceiling h isa.voodoo::+vd-screen-h+))))
           (pw (floor w step)) (ph (floor h step)))
      (declare (type u32 step pw ph))
      (when (= (present:present-picture pw ph) 1)
        (dotimes (y ph)
          (let ((row (wrap 32 (+ base (* y step pitch)))) (i (* y pw)))
            (declare (type u32 row i))
            (dotimes (x pw)
              (let ((v (mem-read 32 (wrap 32 (+ row (* x step 4))))))
                (declare (type u32 v))
                (present:present-picture-put (+ i x)
                                             (logior #xFF000000 (ash (ldb (byte 8 0) v) 16)
                                                     (ash (ldb (byte 8 8) v) 8) (ldb (byte 8 16) v)))))))
        (present:present-show)
        (setq *vd-shown* (wrap 32 (+ *vd-shown* 1))))))
  nil)

(defun rsx-event (rsx kind)
  "the RSX's events while the presenter is open: a flip shows its display buffer; draws are counted"
  (declare (type rsx rsx) (type u8 kind))
  (when (= (present:pr-open present:*present*) 1)
    (cond ((= kind +rsx-event-draw+) (setq *vd-draws* (wrap 32 (+ *vd-draws* 1))))
          ((= kind +rsx-event-flip+)
           (setq *vd-flips* (wrap 32 (+ *vd-flips* 1)))
           (vd-show-display rsx))))
  nil)

(defun ps3-present-status ()
  "the presenter's part of the control mode's status line"
  (say-on 0 " voodoo flips " (udec *vd-flips*) " shown " (udec *vd-shown*) " draws not drawn " (udec *vd-draws*)))

(defun ps3-present-forget-uploads ()
  "a state was loaded: the Voodoo keeps nothing of guest memory"
  nil)

(defun ps3-trace-until (frames)
  "the control mode's trace N: no draws are traced on the Voodoo yet"
  (declare (type u64 frames) (ignore frames))
  nil)
