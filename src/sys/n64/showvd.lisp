;;;; showvd.lisp - the N64 on MS-DOS: the VI's picture shown on a 3dfx Voodoo2 through its LFB.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the DOS binary in place of show.lisp (XSPE_PLATFORM=dos, machine.cmake): no presenter
;;;; there (no Vulkan), the card is the display (src/isa/voodoo/display.lisp). At the first picture
;;;; the card is found and set up for 640x480 (vd-display-open); each picture is written to the
;;;; back buffer as RGB 565, doubled when it fits twice (320x240 -> 640x480), then swapped in. At
;;;; the end of the run the monitor goes back to the VGA card. Without a card the pictures are not
;;;; shown, said once; the frame hashes (--frame-hash) do not need a card.

(in-package :sys.n64)

(declaim (type u8 *vd-shown*))
(defparameter *vd-shown* 0 "0 not tried, 1 the card shows the pictures, 2 no card")

(defun n64-show ()
  "the VI's picture to the Voodoo2's back buffer, then shown"
  (when (= *vd-shown* 0)
    (setq *vd-shown* (if (= (isa.voodoo:vd-display-open) 1) 1 2))
    (when (= *vd-shown* 2)
      (say 0 "show: no Voodoo2 card: the pictures are not shown")))
  (when (= *vd-shown* 1)
    (let* ((s (vi-picture-size)) (w (logand s #xFFFF)) (h (ash s -16)))
      (declare (type u32 w h))
      (unless (or (= w 0) (= h 0))
        (isa.voodoo:vd-display-begin w h)
        (dotimes (y h)
          (let ((x 0))
            (declare (type u32 x))
            (loop
              (when (>= x w) (return))
              (isa.voodoo:vd-display-put2
               x y (isa.voodoo:vd-rgb565 (vi-pixel x y))
               (if (< (+ x 1) w) (isa.voodoo:vd-rgb565 (vi-pixel (+ x 1) y)) 0))
              (setq x (+ x 2)))))
        (isa.voodoo:vd-display-swap))))
  nil)

(defun n64-show-close ()
  "the monitor back to the VGA card"
  (when (= *vd-shown* 1)
    (isa.voodoo:vd-display-close)
    (setq *vd-shown* 0))
  nil)
