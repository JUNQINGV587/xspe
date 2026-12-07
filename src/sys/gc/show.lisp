;;;; show.lisp - the GameCube through the presenter: the VI's picture shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter. The
;;;; picture the VI scans out (present.lisp), or the display copy GX keeps on
;;;; the GPU whose lines it is, becomes a picture of its size
;;;; (src/present/picture.lisp), blitted to the window or, offscreen, to the
;;;; image the device layer reads back and, with --dump-frames, writes as a
;;;; PPM. A VI that shows nothing shows black.

(in-package :sys.gc)

;; src/lib/picture.lisp: the presenter's picture from the pixels, or black
(define-picture-show gc-show-memory (xfb-picture-size) (x y) (xfb-pixel x y))

;; a picture whose lines are a display copy GX keeps on the GPU is that copy's image, as the VI would show its
;; bytes (src/isel/gxvk.lisp, PRESENT-GX-XFB-IMAGE); any other is read from memory
(defun gc-show ()
  (let* ((s (xfb-picture-size))
         (image (if (= s 0)
                    0
                    (gxvk:present-gx-xfb-image (wrap 32 (vi-xfb-address 0)) (wrap 32 (vi-xfb-address 1)) (vi-stride-bytes)
                                               (logand s #xFFFF) (ash s -16) (if (vi-interlaced-p) 1 0)))))
    (declare (type u32 s image))
    (if (= image 0) (gc-show-memory) (present:present-show-image image)))
  nil)
