;;;; show.lisp - the PS2's picture through the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter: the
;;;; picture present.lisp made in staging memory, R G B A bytes, becomes a
;;;; picture of its size (src/present/picture.lisp), blitted to the window
;;;; or, offscreen, to the image the device layer reads back and, with
;;;; --dump-frames, writes as a PPM.

(in-package :sys.ps2)

;; The console's output mode for the presenter (PRESENT-VIDEO-MODE), said again when SetGsCrt's mode or the
;; screen type changes: a TV's picture of the mode's lines, 640x480 for NTSC and 480p, 768x576 for PAL and
;; 576p, in the OSD's screen type (4:3, or 16:9 for full and 16:9); 720p 1280x720, 1080i and 1080p 1920x1080,
;; 16:9; the VESA modes their sizes, 4:3 (1280x1024: 5:4)
(declaim (type (unsigned-byte 16) *video-told*))
(defparameter *video-told* 0)             ; the mode | screen << 8 | 1 << 15 told last, 0 none

(defun ps2-video-mode ()
  (let* ((m *video-mode*) (key (logior m (ash *osd-screen* 8) #x8000)))
    (unless (= key *video-told*)
      (setq *video-told* key)
      (let* ((h (cond ((video-pal-mode-p m) 576) ((= m #x53) 576) ((= m #x52) 720) ((or (= m #x51) (= m #x54)) 1080)
                      ((and (>= m #x2A) (<= m #x2E)) 600) ((and (>= m #x3B) (<= m #x3E)) 768)
                      ((or (= m #x4A) (= m #x4B)) 1024) (t 480)))
             (vesa (and (>= m #x1A) (<= m #x4B)))
             (wide (or (= h 720) (= h 1080) (and (not vesa) (/= *osd-screen* 0))))
             (aw (cond (wide 16) ((= h 1024) 5) (t 4))) (ah (cond (wide 9) ((= h 1024) 4) (t 3))))
        (present:present-video-mode (floor (+ (* h aw) (floor ah 2)) ah) h aw ah))))
  nil)

(defun ps2-show ()
  "show the last picture"
  (ps2-video-mode)
  (when (= (present:present-picture *pic-w* *pic-h*) 1)
    (present:present-picture-guest *pic-buf*)
    (present:present-show))
  nil)
