;;;; gpushow.lisp - the GBA's screen through the presenter: one picture of 240 x 160.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only, after the presenter (as src/sys/nds/gpushow.lisp
;;;; is). The frame is the display's own (gpu.lisp), 6 bits a channel, widened
;;;; to 8 as c << 2 | c >> 4 (a 5-bit colour c5 doubled gives c5 << 3 | c5 >> 2,
;;;; the usual widening). The colours are shown as the game writes them: the
;;;; console's unlit screen is not described.

(in-package :sys.gba)

(defun c6to8 (c) (declare (type u32 c)) (logior (ash c 2) (ash c -4)))

(defun gba-gpu-show ()
  (if (/= (present:present-picture 240 160) 1)
      (present:present-show-black)
      (progn
        (dotimes (i 38400)
          (let ((c (aref *gba-frame* i)))
            (declare (type u32 c))
            (present:present-picture-put i (logior #xFF000000 (c6to8 (bit-field c 0 8)) (ash (c6to8 (bit-field c 8 8)) 8)
                                                   (ash (c6to8 (bit-field c 16 8)) 16)))))
        (present:present-show)))
  nil)
