;;;; mtltrace.lisp - eval/trace test for the Metal 4 presenter against defmtl reference semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :present)

(defun run-mtl-trace-test ()
  (present-mtl-trace-reset t)
  (let* ((m (make-mtl-model :arena *present-arena*))
         (*mtl-reference-model* m)
         (*mtl-trace* *present-arena*))
    (let ((rc (present-open 64 64 2))
          (p *present*)
          (g (make-gfx)))
      (present-video-mode 64 64 16 9)
      (setf (gfx-color-target-count g) 1
            (gfx-ref g pass width) 64
            (gfx-ref g pass height) 64
            (gfx-ref g attachment 0 address) #x10000000
            (gfx-ref g color-target 0 format) (mtl-value MTLPixelFormatRGBA8Unorm)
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
            (gfx-ref g vertex-buffer 0 buffer) (pr-upload-buffer p)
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
      ;; frame 1: full clear via MTLLoadActionClear, masked clear quad, and cached draw
      (present-clear p g)
      (setf (gfx-ref g clear write-mask) #x5
            (gfx-ref g clear r) 1.0
            (gfx-ref g clear b) 1.0)
      (present-clear p g)
      (present-draw p g 3 1 0 0 0 0 0 0 0 0)
      (let ((k1 (present-pipeline p *present-clear-gfx*))
            (k2 (present-pipeline p *present-clear-gfx*))
            (unmutated (and (= (gfx-ref g program (gfx-code shade-stage vertex) identity) 0)
                            (= (gfx-ref g program (gfx-code shade-stage fragment) identity) 0))))
        (declare (type u64 k1 k2))
        ;; the guest's vertex format as Metal reads it; one whose bytes need a swap refuses the draw (reason 3)
        (let ((vfmt (gfx-ref *present-clear-gfx* vertex-attribute 0 format)) (be 0))
          (setf (gfx-ref g vertex-attribute 1 format) (texfmt-code core::test-vtx-f32x4-be))
          (setq be (present-draw p g 3 1 0 0 0 0 0 0 0 0))
          (setf (gfx-ref g vertex-attribute 1 format) (texfmt-code core::test-vtx-f32x4-le))
          (format t "vertex: f32x4-le as ~D (MTLVertexFormatFloat4 ~D), f32x4-be drawn ~D, skipped for vertex input ~D~%"
                  vfmt (mtl-value MTLVertexFormatFloat4) be (aref (pr-skip-why p) 3)))
        (let ((img (present-target p #x10000000 64 64 (mtl-value MTLPixelFormatRGBA8Unorm))))
          (present-frame-end p img))
        ;; frame 2: CPU-drawn picture
        (when (= (present-picture 16 16) 1)
          (dotimes (i 256) (present-picture-put i #xFF00FF00))
          (present-show))
        (present-close)
        (format t "open=~D vs-ok=~D fs-ok=~D pipe-hit=~D gfx-unmutated=~D frames=~D clears=~D draws=~D skipped=~D~%"
                rc
                (if (> (pr-vs-len p) 100) 1 0)
                (if (> (pr-fs-len p) 100) 1 0)
                (if (and (/= k1 0) (= k1 k2)) 1 0)
                (if unmutated 1 0)
                (pr-frames p)
                (pr-clears p)
                (pr-draws p)
                (pr-skipped p))
        (dolist (e (reverse (butlast *present-mtl-trace*)))
          (format t "mtlp: ~{~S~^ ~}~%" e)))
      ;; verify depth-stencil cache eviction retires through pr-pipe-retired instead of immediate release
      (present-mtl-trace-reset nil)
      (let* ((*mtl-trace* nil)
             (*mtl-reference-model* (make-mtl-model :arena *present-arena*))
             (rc2 (present-open 64 64 2)))
        (when (= rc2 0)
          (let ((ds1 (present-depth-stencil p g)))
            (loop for i from 1 below (present-ds-states) do
              (setf (aref (pr-ds-key p) i) (+ #xBEEF0000 i)
                    (aref (pr-ds-handle p) i) 0))
            (setf (pr-ds-count p) (present-ds-states)
                  (pr-ds-next p) 0
                  (gfx-ref g stencil-face 0 write-mask) #xAA)
            (present-mtl-trace-reset t)
            (let* ((ds2 (present-depth-stencil p g))
                   (no-imm (not (find "release" (butlast *present-mtl-trace*) :key #'car :test #'equal)))
                   (retired-ok (and (= (pr-pipe-retired-count p) 1)
                                    (= (aref (pr-pipe-retired p) 0) ds1))))
              ;; the evicted state may be in any of the frames in flight: it is released at the rotation that
              ;; retires the oldest of them, not before
              (let ((in-flight (pr-in-flight p)) (released 0))
                (dotimes (k in-flight)
                  (present-destroy-retired p)
                  (when (and (= released 0)
                             (find (list "release" ds1) (butlast *present-mtl-trace*) :test #'equal))
                    (setq released (+ k 1))))
                (let ((rel-ok (and (= (pr-pipe-retired-count p) 0) (/= released 0))))
                  (present-close)
                  (format t "ds-retire-ok=~D~%"
                          (if (and (/= ds1 0) (/= ds2 0) no-imm retired-ok rel-ok) 1 0))
                  (format t "ds-held: released at rotation ~D of ~D frames in flight~%" released in-flight))))))))))

(run-mtl-trace-test)
