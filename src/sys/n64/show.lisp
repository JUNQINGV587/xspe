;;;; show.lisp - the N64 through the presenter: the VI's picture shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter. The
;;;; picture the VI scans out (present.lisp) becomes a picture of its size
;;;; (src/present/picture.lisp), blitted to the window or, offscreen, to the
;;;; image the device layer reads back and, with --dump-frames, writes as
;;;; a PPM. A VI that shows nothing (blank, or not set up) shows black.

(in-package :sys.n64)

;; src/lib/picture.lisp: the presenter's picture from the pixels, or black
(define-picture-show n64-show (vi-picture-size) (x y) (vi-pixel x y))
