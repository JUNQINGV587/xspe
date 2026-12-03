;;;; show.lisp - the N64 through the presenter: the VI's picture shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter. The
;;;; picture the VI scans out (present.lisp) becomes a picture of its size
;;;; (src/present/picture.lisp), blitted to the window or, offscreen, to the
;;;; image the device layer reads back and, with --dump-frames, writes as
;;;; a PPM. A VI that shows nothing (blank, or not set up) shows black.

(in-package :sys.n64)

(defun n64-show ()
  "show the VI's picture, or black"
  (let* ((s (vi-picture-size)) (w (logand s #xFFFF)) (h (ash s -16)))
    (if (or (= w 0) (= h 0) (/= (present:present-picture w h) 1))
        (present:present-show-black)
        (let ((i 0))
          (declare (type u32 i))
          (dotimes (y h)
            (dotimes (x w)
              ;; #xRRGGBBAA to R G B A bytes (#xAABBGGRR)
              (present:present-picture-put i (bswap 32 (vi-pixel x y)))
              (setq i (+ i 1))))
          (present:present-show))))
  nil)
