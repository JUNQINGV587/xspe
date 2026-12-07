;;;; mtlcleargpu.lisp - live Apple GPU test for masked colour clear (present-clear-masked).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :present)

(declaim (type core:gfx *mtl-clear-gfx*))
(defvar *mtl-clear-gfx* (make-gfx))

(define-entry main "main" ()
  (let ((rc (present-open 64 64 2)))
    (declare (type s32 rc))
    (when (< rc 0)
      (host-write-string "FAIL: present-open") (host-newline)
      (return-from main 1))
    (let* ((p *present*)
           (g *mtl-clear-gfx*)
           (fmt (mtl-value MTLPixelFormatRGBA8Unorm)))
      (setf (gfx-ref g color-target count) 1
            (gfx-ref g pass width) 64
            (gfx-ref g pass height) 64
            (gfx-ref g attachment 0 address) #x20000000
            (gfx-ref g color-target 0 format) fmt
            (gfx-ref g clear aspects) 1
            (gfx-ref g clear attachment) 0
            (gfx-ref g clear write-mask) #xF
            (gfx-ref g clear r) 0.0
            (gfx-ref g clear g) 1.0
            (gfx-ref g clear b) 0.0
            (gfx-ref g clear a) 1.0
            (gfx-ref g clear x) 0
            (gfx-ref g clear y) 0
            (gfx-ref g clear width) 64
            (gfx-ref g clear height) 64)
      ;; Full clear to green (0, 255, 0, 255) -> #x00FF00FF
      (present-clear p g)
      ;; Masked clear of R and B (#x5) with (1, 0, 1, 0) -> preserves G and A -> #xFFFFFFFF
      (setf (gfx-ref g clear write-mask) #x5
            (gfx-ref g clear r) 1.0
            (gfx-ref g clear g) 0.0
            (gfx-ref g clear b) 1.0
            (gfx-ref g clear a) 0.0)
      (present-clear p g)
      (let ((img (present-target p #x20000000 64 64 fmt)))
        (present-frame-end p img))
      (let ((px (host-mtlp-pixel 16 16)))
        (declare (type u32 px))
        (host-write-string "clearmask=#x") (host-write-hex px 8)
        (host-write-string " clears=") (host-write-udec (pr-clears p))
        (host-newline)
        (present-close)
        (when (or (/= px #xFFFFFFFF) (/= (pr-clears p) 2))
          (host-write-string "FAIL: clearmask mismatch") (host-newline)
          (return-from main 1)))))
  0)
