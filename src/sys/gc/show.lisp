;;;; show.lisp - the GameCube through the presenter: the VI's picture shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter. The
;;;; picture the VI scans out (present.lisp) becomes a picture of its size
;;;; (src/present/picture.lisp), blitted to the window or, offscreen, to the
;;;; image the device layer reads back and, with --dump-frames, writes as a
;;;; PPM. A VI that shows nothing shows black.

(in-package :sys.gc)

;; src/lib/picture.lisp: the presenter's picture from the pixels, or black
(define-picture-show gc-show (xfb-picture-size) (x y) (xfb-pixel x y))
