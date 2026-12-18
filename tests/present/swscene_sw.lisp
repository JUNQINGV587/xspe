;; swscene_sw.lisp - swscene.lisp's frame drawn by the software rasterizer (XSPE_GPU=sw's presenter and the PS3's
;; pair, src/sys/ps3/raster.lisp), offscreen: its counts, pixels, a hash of the frame, and the frame as
;; swscene.ppm (tests/present/swgpu.cmake compares them, and the frame with Vulkan's)

(defpackage :swscene-sw (:use :cl :core :swscene))
(in-package :swscene-sw)

(defun show (label x)
  (declare (type (unsigned-byte 32) x))
  (host-write-string label) (host-write-string " ") (host-write-hex x 8) (host-newline))

(defun count-line (label x)
  (declare (type (unsigned-byte 64) x))
  (host-write-string label) (host-write-string " ") (host-write-udec x) (host-newline))

(defun probe (label x y)
  "pixel X Y of the target as RRGGBBAA"
  (declare (type (unsigned-byte 32) x y))
  (let ((v (present:present-sw-surface-pixel #xC0000000 x y)))
    (declare (type (unsigned-byte 32) v))
    (show label (logior (ash (ldb (byte 8 0) v) 24) (ash (ldb (byte 8 8) v) 16) (ash (ldb (byte 8 16) v) 8)
                        (ldb (byte 8 24) v)))))

(defun frame-hash ()
  "FNV-1a over the target's pixels, RRGGBBAA, rows top first"
  (let ((h #x811C9DC5))
    (declare (type (unsigned-byte 32) h))
    (dotimes (y +scene-h+)
      (dotimes (x +scene-w+)
        (let ((v (present:present-sw-surface-pixel #xC0000000 x y)))
          (declare (type (unsigned-byte 32) v))
          (dotimes (k 4)
            (setq h (wrap 32 (* (logxor h (ldb (byte 8 (* 8 k)) v)) #x01000193)))))))
    h))

(define-entry main "main" ()
  (if (/= (present:present-open +scene-w+ +scene-h+ 2) 0)
      (progn (host-write-string "SKIP: no offscreen screen") (host-newline))
      (progn
        (count-line "commands" (scene-run))
        (count-line "frames" (present:pr-frames present:*present*))
        (probe "clear (2,2)" 2 2)
        (probe "smooth (20,20)" 20 20)
        (probe "depth (60,40)" 60 40)
        (probe "perspective (90,64)" 90 64)
        (probe "clipped (8,80)" 8 80)
        (probe "added (84,26)" 84 26)
        (probe "blended (70,80)" 70 80)
        (probe "scissored (100,20)" 100 20)
        (probe "flat (110,84)" 110 84)
        (show "hash" (frame-hash))
        (unless (= (present:present-shot "swscene.ppm") 0)
          (host-write-string "no shot") (host-newline))
        (present:present-close))))
