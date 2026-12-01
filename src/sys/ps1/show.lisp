;;;; show.lisp - the PS1's picture through the presenter: the display area as the frame shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter: the
;;;; display area of VRAM (present.lisp) becomes a picture of its size
;;;; (src/present/picture.lisp), blitted to the window or, offscreen, to the
;;;; image the device layer reads back and, with --dump-frames, writes as a
;;;; PPM: the display area exactly.

(in-package :sys.ps1)

(defun ps1-show ()
  "show the display area (all of VRAM with *SHOW-VRAM*), or black with the display off"
  (let* ((s (if (= *show-vram* 1) (+ 1024 (* 65536 512)) (display-size))) (w (logand s #xFFFF)) (h (ash s -16)))
    (if (or (and (= *show-vram* 0) (not (gpu-display-enabled-p *gpu*))) (= w 0) (= h 0))
        (present:present-show-black)
        (when (= (present:present-picture w h) 1)
          (let ((i 0))
            (declare (type u32 i))
            (dotimes (y h)
              (dotimes (x w)
                (let ((c (if (= *show-vram* 1) (vram-rgb (vram-ref *gpu* x y)) (display-rgb *gpu* x y))))
                  ;; #xRRGGBB to R G B A bytes
                  (present:present-picture-put i (logior (ash (logand c #xFF) 16) (logand c #xFF00) (ash c -16)
                                                         #xFF000000))
                  (setq i (+ i 1))))))
          (present:present-show))))
  nil)
