;; mtl-limit, mtl-feature, mtl-family, and mtl-family-at-least fold to constants
;; with zero trace of runtime tables (tests/isa/mtl/limits.cmake).
(in-package :isa.mtl)

(defun mtl-fits-setbytes (n)
  (declare (type (unsigned-byte 32) n))
  (if (<= n (mtl-limit max-set-bytes-length)) 1 0))

(defun mtl-cbo-align (n)
  (declare (type (unsigned-byte 32) n))
  (let ((a (mtl-limit min-constant-buffer-offset-alignment)))
    (* a (floor (+ n (- a 1)) a))))

(defun mtl-lim-say (label x)
  (declare (type (signed-byte 64) x))
  (host-write-string label)
  (host-write-dec x)
  (host-newline))

(define-entry mtl-lim-main "main" ()
  (mtl-lim-say "vtx-attrs " (mtl-limit max-vertex-attributes))
  (mtl-lim-say "setbytes " (mtl-limit max-set-bytes-length))
  (mtl-lim-say "fits-setbytes-2048 " (mtl-fits-setbytes 2048))
  (mtl-lim-say "cbo-align " (mtl-limit min-constant-buffer-offset-alignment))
  (mtl-lim-say "cbo-align-10 " (mtl-cbo-align 10))
  (mtl-lim-say "tex2d " (mtl-limit max-texture-dimension2d))
  (mtl-lim-say "tile4x-h " (mtl-limit max-tile-size-4x 1))
  (mtl-lim-say "arg-samplers " (mtl-limit max-argument-buffer-samplers))
  (mtl-lim-say "metal4 " (if (mtl-feature metal4) 1 0))
  (mtl-lim-say "depth24-s8 " (if (mtl-feature depth24-stencil8) 1 0))
  (mtl-lim-say "bc " (if (mtl-feature bc-pixel-formats) 1 0))
  (mtl-lim-say "fp32-denormals " (if (mtl-feature fp32-denormals) 1 0))
  (mtl-lim-say "apple9+ " (if (mtl-family-at-least :apple9) 1 0)))
