;; Liverpool's memory layouts (src/isa/pm4/tile.lisp): the macro tile of
;; every 2D tile mode for each texel size (pitch x height alignment: AMD's
;; addrlib computes the same table, shadPS4's texture_cache/tile.h lists
;; it), and the byte offsets of texels of the display's Display2DThin
;; buffers and of a 1D-tiled and a linear surface.

(in-package :isa.pm4)

(dolist (mode '(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 31))
  (format t "mode ~2D array ~2D:" mode (tile-mode-array-mode mode))
  (dolist (bits '(8 16 32 64 128))
    (format t " ~Dx~D" (tile-pitch-align mode bits) (tile-height-align mode bits)))
  (terpri))

;; a 256 x 128 Display2DThin buffer of 32-bit pixels: where the first texels
;; of a few micro tiles and pixels within one are
(format t "display 32:")
(dolist (xy '((0 0) (1 0) (2 0) (0 1) (4 0) (0 2) (0 4) (8 0) (0 8) (16 0) (64 0) (127 0) (128 0)
              (0 64) (255 127) (100 50)))
  (format t " (~D,~D)=~X" (first xy) (second xy) (tile-offset 10 32 (first xy) (second xy) 256 128)))
(terpri)
;; every texel lands on its own offset: a 256 x 128 buffer is a permutation of its bytes / 4
(let ((seen (make-array (* 256 128) :initial-element 0)) (dup 0) (out 0))
  (dotimes (y 128)
    (dotimes (x 256)
      (let ((o (floor (tile-offset 10 32 x y 256 128) 4)))
        (if (>= o (* 256 128))
            (incf out)
            (progn (when (= (aref seen o) 1) (incf dup)) (setf (aref seen o) 1))))))
  (format t "display 32 256x128: duplicates ~D, outside ~D~%" dup out))
(let ((seen (make-array (* 128 64 2) :initial-element 0)) (dup 0) (out 0))
  (dotimes (y 64)
    (dotimes (x 128)
      (let ((o (floor (tile-offset 14 64 x y 128 64) 8)))
        (if (>= o (* 128 64))
            (incf out)
            (progn (when (= (aref seen o) 1) (incf dup)) (setf (aref seen o) 1))))))
  (format t "thin 64 128x64: duplicates ~D, outside ~D~%" dup out))
(format t "1D thin 16 (9,3)=~X (17,9)=~X; linear 32 (5,2) pitch 64=~X~%"
        (tile-offset 13 16 9 3 64 16) (tile-offset 13 16 17 9 64 16) (tile-offset 8 32 5 2 64 4))
