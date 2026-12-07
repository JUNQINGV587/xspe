;;;; filldev.lisp - the presenter's fill on the device, in steps of growing size, each timed and read back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Not a ctest (it needs the device): the target i915_filldev builds it, src/isa/i915/README.md says how
;;;; to run it. Each step is run only when the one before it held its value: 5 x 3 pixels (one batch),
;;;; 512 x 512 (one batch at the limit, 262144 pixels), 1280 x 720 (four batches). It writes guest memory
;;;; at 1000h on, and reads the last pixel and the one after the row back.

(in-package :present)

(defhost host-time-usec ((clock u32)) u64 0)

(defun filldev-step (w h v)
  "a W x H fill at guest 10000h, rows 4 W bytes apart: 1 when its first and last pixels hold V and the one
   past the last does not"
  (declare (type u32 w h v))
  (let ((t0 (host-time-usec 0)) (ok 0))
    (declare (type u64 t0) (type u32 ok))
    (mem-write 32 (+ #x10000 (* 4 w h)) 0 :le)
    (setq ok (present-i9-fill-guest #x10000 (* 4 w) w h v))
    (host-write-string "fill ") (host-write-udec w) (host-write-string " x ") (host-write-udec h)
    (host-write-string ": ") (host-write-udec ok)
    (host-write-string ", ") (host-write-udec (- (host-time-usec 0) t0)) (host-write-string " us, first ")
    (host-write-hex (mem-read 32 #x10000 :le) 8) (host-write-string ", last ")
    (host-write-hex (mem-read 32 (+ #x10000 (* 4 (- (* w h) 1))) :le) 8) (host-write-string ", past ")
    (host-write-hex (mem-read 32 (+ #x10000 (* 4 w h)) :le) 8)
    (host-newline)
    (if (and (= ok 1) (= (mem-read 32 #x10000 :le) v) (= (mem-read 32 (+ #x10000 (* 4 (- (* w h) 1))) :le) v)
             (= (mem-read 32 (+ #x10000 (* 4 w h)) :le) 0))
        1 0)))

(define-entry main "main" ()
  (when (= (present-open 64 64 2) 0)
    (when (and (= (present-i9-gpu) 1) (= (filldev-step 5 3 #x44332211) 1) (= (filldev-step 512 512 #x55667788) 1))
      (filldev-step 1280 720 #x99AABBCC))
    (present-i9-status)
    (i915-drm-close *i9*)))
