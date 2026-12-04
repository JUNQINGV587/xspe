;;;; vdcard.lisp - the Voodoo2 as the display on MS-DOS: found on PCI, set up, a picture swapped in
;;;; (tests/dos/tests.cmake, dos_vdcard: 86Box's Intel Classic/PCI, which has PCI configuration
;;;; mechanism #2 only, with its voodoo_2 card).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; It prints whether the card was found (vd-display-open: 1), the scale of a 320 x 240 picture
;;;; (2), then whether pixel (2, 3) of the picture reads back through the LFB ([SST1] 5.20,
;;;; lfbMode's read buffer) as a 2 x 2 block at (4, 6): from the back buffer before the swap,
;;;; from the front buffer after it. (86Box does not give the shown buffer in status bits 11:10,
;;;; so the LFB tells.)
(in-package :isa.voodoo)

(defun color (x y)
  (declare (type u32 x y))
  (vd-rgb565 (logior (ash (ldb (byte 8 0) (* x 40)) 24) (ash (ldb (byte 8 0) (* y 9)) 16) (ash 200 8))))

(defun read-block (buffer)
  "the two words of the 2 x 2 block at (4, 6) of BUFFER (0 front, 1 back): 1 when both are
   pixel (2, 3)'s colour twice"
  (declare (type u32 buffer))
  (vd-fifo-wait 1)
  (vd-out (vd-reg-at "lfbMode") (vd-set-field lfbMode read-buffer (vd-set-field lfbMode write-buffer 0 1) buffer))
  (vd-idle)
  (let ((want (* (color 2 3) #x10001))
        (a (+ +vd-lfb-base+ (ash 6 11) (ash 4 1))))
    (declare (type u32 want a))
    (if (and (= (vd-in a) want) (= (vd-in (+ a 2048)) want)) 1 0)))

(define-entry main "main" ()
  (host-write-string "card ")
  (host-write-dec (vd-display-open))
  (host-write-string " scale ")
  (host-write-dec (vd-display-begin 320 240))
  (dotimes (y 240)
    (dotimes (i 160)
      (vd-display-put2 (* 2 i) y (color (* 2 i) y) (color (+ (* 2 i) 1) y))))
  (host-write-string " back ")
  (host-write-dec (read-block 1))
  (vd-display-swap)
  (host-write-string " front ")
  (host-write-dec (read-block 0))
  (host-newline)
  (vd-display-close)
  (host-write-string "closed")
  (host-newline))
