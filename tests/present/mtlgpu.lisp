;;;; mtlgpu.lisp - live Apple GPU test for the Metal 4 presenter (AIR triangle + picture).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :present)

(defun mtl-put-vertex (off x y z w r g b a)
  (declare (type u32 off x y z w r g b a))
  (host-mtlp-put32 off x)
  (host-mtlp-put32 (wrap 32 (+ off 4)) y)
  (host-mtlp-put32 (wrap 32 (+ off 8)) z)
  (host-mtlp-put32 (wrap 32 (+ off 12)) w)
  (host-mtlp-put32 (wrap 32 (+ off 16)) r)
  (host-mtlp-put32 (wrap 32 (+ off 20)) g)
  (host-mtlp-put32 (wrap 32 (+ off 24)) b)
  (host-mtlp-put32 (wrap 32 (+ off 28)) a)
  0)

(declaim (type core:gfx *mtl-gpu-gfx*))
(defvar *mtl-gpu-gfx* (make-gfx))

(define-entry main "main" ()
  (let ((rc (present-open 64 64 2)))
    (declare (type s32 rc))
    (when (< rc 0)
      (host-write-string "FAIL: present-open") (host-newline)
      (return-from main 1))
    (let* ((p *present*)
           (g *mtl-gpu-gfx*)
           (fmt (mtl-value MTLPixelFormatRGBA8Unorm)))
      (present-frame p)
      (let ((vb-off (present-align p)))
        (declare (type u32 vb-off))
        ;; Red triangle: (-0.5,-0.5), (0.5,-0.5), (0.0,0.5) -> covers (32,32), leaves (2,2) deep blue clear
        (mtl-put-vertex vb-off #xBF000000 #xBF000000 #x00000000 #x3F800000 #x3F800000 #x00000000 #x00000000 #x3F800000)
        (mtl-put-vertex (wrap 32 (+ vb-off 32)) #x3F000000 #xBF000000 #x00000000 #x3F800000 #x3F800000 #x00000000 #x00000000 #x3F800000)
        (mtl-put-vertex (wrap 32 (+ vb-off 64)) #x00000000 #x3F000000 #x00000000 #x3F800000 #x3F800000 #x00000000 #x00000000 #x3F800000)
        (setf (pr-upload p) (wrap 32 (+ vb-off 96)))
        (setf (gfx-ref g color-target count) 1
              (gfx-ref g pass width) 64
              (gfx-ref g pass height) 64
              (gfx-ref g attachment 0 address) #x10000000
              (gfx-ref g color-target 0 format) fmt
              (gfx-ref g blend 0 write-enable) 1
              (gfx-ref g blend 0 write-mask) #xF
              (gfx-ref g viewport count) 1
              (gfx-ref g viewport 0 x) 0.0
              (gfx-ref g viewport 0 y) 0.0
              (gfx-ref g viewport 0 width) 64.0
              (gfx-ref g viewport 0 height) 64.0
              (gfx-ref g viewport 0 min-depth) 0.0
              (gfx-ref g viewport 0 max-depth) 1.0
              (gfx-ref g scissor count) 1
              (gfx-ref g scissor 0 x) 0
              (gfx-ref g scissor 0 y) 0
              (gfx-ref g scissor 0 width) 64
              (gfx-ref g scissor 0 height) 64
              (gfx-ref g primitive topology) (gfx-code topology triangle-list)
              (gfx-ref g raster cull-mode) (gfx-code cull-mode none)
              (gfx-ref g raster front-face) (gfx-code front-face counter-clockwise)
              (gfx-ref g raster polygon-mode-front) (gfx-code polygon-mode fill)
              (gfx-ref g raster depth-clip) 1
              (gfx-ref g vertex-binding count) 1
              (gfx-ref g vertex-binding 0 stride) 32
              (gfx-ref g vertex-binding 0 input-rate) (gfx-code input-rate vertex)
              (gfx-ref g vertex-binding 0 divisor) 1
              (gfx-ref g vertex-buffer 0 buffer) (+ (pr-upload-buffer p) vb-off)
              (gfx-ref g vertex-attribute 0 enable) 1
              (gfx-ref g vertex-attribute 0 binding) 0
              (gfx-ref g vertex-attribute 0 format) (texfmt-code core::test-vtx-f32x4-le)
              (gfx-ref g vertex-attribute 0 offset) 0
              (gfx-ref g vertex-attribute 1 enable) 1
              (gfx-ref g vertex-attribute 1 binding) 0
              (gfx-ref g vertex-attribute 1 format) (texfmt-code core::test-vtx-f32x4-le)
              (gfx-ref g vertex-attribute 1 offset) 16
              (gfx-ref g clear aspects) 1
              (gfx-ref g clear attachment) 0
              (gfx-ref g clear write-mask) #xF
              (gfx-ref g clear r) 0.0
              (gfx-ref g clear g) 0.0
              (gfx-ref g clear b) 0.5
              (gfx-ref g clear a) 1.0
              (gfx-ref g clear x) 0
              (gfx-ref g clear y) 0
              (gfx-ref g clear width) 64
              (gfx-ref g clear height) 64)
        (present-clear p g)
        (present-draw p g 3 1 0 0 0 0 0 0 0 0)
        (let ((img (present-target p #x10000000 64 64 fmt)))
          (present-frame-end p img))
        (let ((bg (host-mtlp-pixel 2 2))
              (tri (host-mtlp-pixel 32 32)))
          (declare (type u32 bg tri))
          (if (= (present-picture 16 16) 1)
              (progn
                (dotimes (i 256) (present-picture-put i #xFF00FF00))
                (present-show))
              (progn
                (host-write-string "FAIL: present-picture") (host-newline)
                (present-close)
                (return-from main 1)))
          (let ((pic (host-mtlp-pixel 4 4)))
            (declare (type u32 pic))
            (host-write-string "bg=#x") (host-write-hex bg 8)
            (host-write-string " tri=#x") (host-write-hex tri 8)
            (host-write-string " pic=#x") (host-write-hex pic 8)
            (host-newline)
            (present-close)
            (when (or (/= bg #x000080FF) (/= tri #xFF0000FF) (/= pic #x00FF00FF))
              (host-write-string "FAIL: pixel mismatch") (host-newline)
              (return-from main 1)))))))
  0)
