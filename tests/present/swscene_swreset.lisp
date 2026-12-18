;; swscene_swreset.lisp - swscene.lisp's frame drawn twice by the software rasterizer with the fragment programs as
;; grv code (src/present/swlanes.lisp), the code region reset between the frames as the recompiler resets it
;; (src/rec/block.lisp's REC-RESET): the second frame's programs are compiled again (their old code is gone), so
;; the frame is the first one's (tests/present/swgpu.cmake compares the output)

(defpackage :swscene-swreset (:use :cl :core :swscene))
(in-package :swscene-swreset)

;; the recompiler's reset of the code region (src/rec/hosts.lisp's; that file needs the recompiler's tables)
(defhost host-code-reset () nil nil)

(defun show (label x)
  (declare (type (unsigned-byte 32) x))
  (host-write-string label) (host-write-string " ") (host-write-hex x 8) (host-newline))

(defun count-line (label x)
  (declare (type (unsigned-byte 64) x))
  (host-write-string label) (host-write-string " ") (host-write-udec x) (host-newline))

(defun frame-hash ()
  "FNV-1a over the target's pixels, RRGGBBAA, rows top first (swscene_sw.lisp's)"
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
        (show "hash" (frame-hash))
        (host-code-reset)
        (count-line "commands after the reset" (scene-run))
        (count-line "frames" (present:pr-frames present:*present*))
        ;; each program twice: once a frame
        (count-line "programs compiled" present::*swl-fp-compiled*)
        (count-line "vertex programs compiled" present::*swl-vp-compiled*)
        (count-line "vertex programs refused" present::*swl-vp-refused*)
        (show "hash" (frame-hash))
        (present:present-close))))
