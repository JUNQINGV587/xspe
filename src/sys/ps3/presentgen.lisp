;;;; presentgen.lisp - backend-neutral PS3 RSX events to the presenter (Metal, D3DKMT, the i915's fills, future WebGPU).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded in builds whose GPU host uses the backend-neutral presenter
;;;; interface without a dedicated RSX shader/command pair (such as
;;;; XSPE_GPU=mtl before pair lowering lands in #184). Clears are
;;;; forwarded directly to PRESENT-CLEAR, CPU-written display buffers are
;;;; shown via PRESENT-PICTURE / PRESENT-SHOW, and unlowered RSX draws are
;;;; counted as skipped (reason 0).

(defpackage :sys.ps3.present
  (:use :cl :core :isa.rsx)
  (:export #:ps3-present-status #:ps3-present-forget-uploads #:ps3-trace-until))

(in-package :sys.ps3.present)

(declaim (type u32 *gen-flips* *gen-shown*))
(defvar *gen-flips* 0 "flips seen while the presenter is open")
(defvar *gen-shown* 0 "flips shown as a CPU display-buffer picture")

(defun gen-show-display (rsx)
  "Show the display buffer of the last flip via PRESENT-PICTURE and PRESENT-SHOW"
  (declare (type rsx rsx))
  (let* ((b (ldb (byte 3 0) (rsx-flip-buffer rsx)))
         (w (aref (rsx-display-width rsx) b)) (h (aref (rsx-display-height rsx) b))
         (pitch (aref (rsx-display-pitch rsx) b))
         (base (wrap 32 (+ (rsx-local-base rsx) (aref (rsx-display-offset rsx) b)))))
    (declare (type u32 b w h pitch base))
    (when (or (= w 0) (= h 0) (>= b (max 1 (rsx-display-count rsx))))
      (return-from gen-show-display nil))
    (when (= pitch 0) (setq pitch (* 4 w)))
    (when (= (present:present-picture w h) 1)
      (dotimes (y h)
        (let ((row (wrap 32 (+ base (* y pitch)))) (i (* y w)))
          (declare (type u32 row i))
          (dotimes (x w)
            (let ((v (mem-read 32 (wrap 32 (+ row (* x 4))))))
              (declare (type u32 v))
              (present:present-picture-put (+ i x)
                                           (logior #xFF000000 (ash (ldb (byte 8 0) v) 16)
                                                   (ash (ldb (byte 8 8) v) 8) (ldb (byte 8 16) v)))))))
      (present:present-show)
      (setq *gen-shown* (wrap 32 (+ *gen-shown* 1)))))
  nil)

(defun rsx-event (rsx kind)
  "Handle RSX events over the backend-neutral presenter interface"
  (declare (type rsx rsx) (type u8 kind))
  (let ((p present:*present*))
    (when (= (present:pr-open p) 1)
      (cond ((= kind +rsx-event-clear+) (present:present-clear p (rsx-gfx rsx)))
            ((= kind +rsx-event-draw+) (present:present-skip p 0))
            ((= kind +rsx-event-flip+)
             (setq *gen-flips* (wrap 32 (+ *gen-flips* 1)))
             (gen-show-display rsx))
            ((= kind +rsx-event-sync+) nil))))
  nil)

(defun ps3-present-status ()
  "the presenter's part of the control mode's status line"
  (let ((p present:*present*))
    (host-write-string " draws ") (host-write-udec (present:pr-draws p))
    (host-write-string " skipped ") (host-write-udec (present:pr-skipped p))
    (host-write-string " flips ") (host-write-udec *gen-flips*)
    (host-write-string " pictures ") (host-write-udec *gen-shown*))
  nil)

(defun ps3-present-forget-uploads ()
  (setf (present:pr-uploads present:*present*) (wrap 32 (+ (present:pr-uploads present:*present*) 1)))
  nil)

(defun ps3-trace-until (frames)
  (declare (type u64 frames) (ignore frames))
  nil)
