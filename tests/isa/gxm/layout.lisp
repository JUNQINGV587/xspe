;; The PS Vita GPU's layouts (src/isa/gxm/layout.lisp): swizzled elements (Z order, y in bit 0, the
;; larger side's bits above), tiled elements (32 x 32 tiles of rows), each a permutation of its
;; level; levels' offsets and cube faces; texture, colour, depth and attribute format codes.

(in-package :isa.gxm)

(format t "swizzle 4x4:")
(dolist (xy '((0 0) (0 1) (1 0) (1 1) (2 0) (0 2) (3 3)))
  (format t " (~D,~D)=~D" (first xy) (second xy) (gxm-swizzle-index (first xy) (second xy) 4 4)))
(terpri)
(format t "swizzle 8x2: (1,0)=~D (0,1)=~D (2,0)=~D (7,1)=~D~%"
        (gxm-swizzle-index 1 0 8 2) (gxm-swizzle-index 0 1 8 2) (gxm-swizzle-index 2 0 8 2) (gxm-swizzle-index 7 1 8 2))
(format t "tiled 64 wide: (33,1)=~D (0,32)=~D (31,31)=~D~%"
        (gxm-tiled-index 33 1 64) (gxm-tiled-index 0 32 64) (gxm-tiled-index 31 31 64))
(dolist (wh '((16 16) (32 8) (4 64)))
  (let* ((w (first wh)) (h (second wh)) (seen (make-array (* w h) :initial-element 0)) (dup 0) (out 0))
    (dotimes (y h)
      (dotimes (x w)
        (let ((i (gxm-swizzle-index x y w h)))
          (if (>= i (* w h)) (incf out) (progn (when (= (aref seen i) 1) (incf dup)) (setf (aref seen i) 1))))))
    (format t "swizzle ~Dx~D: duplicates ~D, outside ~D~%" w h dup out)))
(let ((seen (make-array (* 64 64) :initial-element 0)) (dup 0) (out 0))
  (dotimes (y 64)
    (dotimes (x 64)
      (let ((i (gxm-tiled-index x y 64)))
        (if (>= i (* 64 64)) (incf out) (progn (when (= (aref seen i) 1) (incf dup)) (setf (aref seen i) 1))))))
  (format t "tiled 64x64: duplicates ~D, outside ~D~%" dup out))
(format t "levels 64x16 of 7: ~D; offsets swizzled 4-byte:" (gxm-texture-levels 0 64 16 7))
(dotimes (l 5) (format t " ~D" (gxm-level-offset 0 0 64 16 4 1 l)))
(terpri)
(format t "linear 100x10 1-byte: stride ~D, level 1 at ~D; tight level stride ~D~%"
        (gxm-level-stride 3 0 100 1 1 0) (gxm-level-offset 3 0 100 10 1 1 1) (gxm-level-stride 3 0 100 1 1 0))
(format t "bc1 swizzled 64x64 level 1 at ~D, tiled 64x64 4-byte spans ~D~%"
        (gxm-level-offset 0 0 64 64 8 4 1) (gxm-level-bytes 4 0 64 64 4 1 0))
(format t "cube 32x32 4-byte face ~D, 8x8 4-byte ~D, one level 16x16 ~D~%"
        (gxm-cube-face-bytes 5 32 32 4 1) (gxm-cube-face-bytes 3 8 8 4 1) (gxm-cube-face-bytes 15 16 16 4 1))
(format t "codes: U8U8U8U8 ~X UBC3 ~X P8 ~X PVRT ~X; colour ABGR ~X ARGB ~X F16x4 ~X U16 ~X; depth S8D24 ~X D16 ~X S8 ~X; attr F32x3 ~X~%"
        (gxm-texture-format #x0C000000) (gxm-texture-format #x87000000) (gxm-texture-format #x95000000)
        (gxm-texture-format #x80000000) (gxm-color-format #x00000000) (gxm-color-format #x00100000)
        (gxm-color-format #x01000000) (gxm-color-format #x40800000) (gxm-depth-format #x01266000)
        (gxm-depth-format #x02444000) (gxm-depth-format #x00022000) (gxm-attribute-format 9 3))
(format t "swizzle ARGB of U8U8U8U8: ~{~D ~}; 1RGB: ~{~D ~}; RRRR of U8: ~{~D ~}~%"
        (loop for k below 4 collect (gxm-texture-swizzle #x0C001000 k))
        (loop for k below 4 collect (gxm-texture-swizzle #x0C005000 k))
        (loop for k below 4 collect (gxm-texture-swizzle #x00003000 k)))
(format t "bytes: U8U8U8 ~D UBC1 ~D side ~D F16x4 colour ~D~%"
        (gxm-format-bytes #x15038) (gxm-format-bytes #x15025) (gxm-format-block-side #x15025)
        (gxm-color-bytes #x01000000))
