;;;; present.lisp - the Game Boy's picture: the screen's shades, hashed and handed to whoever shows it, once a frame.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; At each frame's end the 160 x 144 screen (ppu.lisp) is hashed every
;;;; *HASH-EVERY* frames (--frame-hash: what the tests compare, with no GPU) and
;;;; shown by GB-SHOW, which the binary defines again over the presenter
;;;; (show.lisp), both through src/lib/picture.lisp as the other machines' are. The monochrome's four shades are shown as greys, white to black
;;;; (a choice: the console's own screen is a green-tinted grey). The Color's
;;;; pixels are RGB555 (src/sys/gbc).

(in-package :sys.gb)

(declaim (type u64 *hash-every*))
(defparameter *hash-every* 0)

(defun shade-rgb (s)
  "a monochrome shade (0 to 3) or the Color's RGB555 pixel -> #xRRGGBB"
  (declare (type u16 s))
  (if (= +gb-color+ 1)
      (let ((r (logand s 31)) (g (logand (ash s -5) 31)) (b (logand (ash s -10) 31)))
        (logior (ash (logior (ash r 3) (ash r -2)) 16) (ash (logior (ash g 3) (ash g -2)) 8) (logior (ash b 3) (ash b -2))))
      (case (logand s 3) (0 #xFFFFFF) (1 #xAAAAAA) (2 #x555555) (t #x000000))))

(defun screen-pixel (x y)
  "the screen's pixel at X, Y as #xRRGGBB"
  (declare (type u32 x y))
  (shade-rgb (mem-read 16 (+ +screen+ (* 2 (+ x (* 160 y)))) :le)))

;; a 64-bit FNV-1a hash of the screen's RGB, row by row (src/lib/picture.lisp)
(define-picture-hash gb-frame-hash +screen-size+ (x y) (screen-pixel x y))

;; the binary defines it again (show.lisp): no direct calls
(declaim (notinline gb-show))
(defun gb-show ()
  "show the screen: nothing without a presenter"
  nil)

(defun gb-frame ()
  "a frame ended: shown, hashed when asked"
  (picture-frame-end *frames* 1 gb-show *hash-every* gb-frame-hash +screen-size+)
  nil)
