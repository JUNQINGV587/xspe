;;;; hle.lisp - the RDP in an hle build: the LLE parts out, what games use unchanged.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after hlebuild.lisp, the RDP, asm.lisp and draw.lisp: a new
;;;; MAIN. Without the tail a Set Env Color after a fill rectangle colours
;;;; none of its pixels; a fill-mode triangle into a 32-bit image draws
;;;; its spans as the edges give them; the cases games use print the same
;;;; hashes as in rdp_draw. RDP-SYNC-FULL is defined again, as the machine
;;;; does, and counts the Sync Fulls.

(in-package :isa.rdp)

(declaim (type u32 *syncs*))
(defvar *syncs* 0)

(defun rdp-sync-full ()
  "the machine's Sync Full, here a count"
  (setq *syncs* (+ *syncs* 1))
  nil)

(defun case-hle-tail ()
  (setup +fmt-rgba+ +siz-32+ 64 +no-dither+)
  (emit (c-combine 8 8 16 5 7 7 7 6))
  (emit (c-env-color #xFFFFFFFF))
  (emit (c-fill-rect (* 4 4) (* 4 2) (* 4 24) (* 4 4)))
  (emit (c-env-color #xFF0000FF)) (emit (c-env-color #x00FF00FF)) (emit (c-env-color #x0000FFFF))
  (emit (c-sync-full))
  (run-list *r*)
  (dotimes (y 2)
    (dotimes (x 20)
      (check-at "hle tail" (+ x 4) (+ y 2) (ash (px32 64 (+ x 4) (+ y 2)) -8) #xFFFFFF)))
  (done "hle: no tail" (+ +fb+ (* 4 64 2)) (* 64 2 4)))

(define-entry main "main" ()
  (setq *bad* 0)
  (rdp-reset *r*)
  (case-fill)
  (case-rect)
  (case-shaded)
  (case-unshaded)
  (case-formats)
  (case-copy)
  (case-blend)
  (case-z)
  (case-hle-tail)
  (case-fill-triangle)
  (host-write-string "failed checks ") (host-write-udec *bad*)
  (host-write-string ", sync fulls ") (host-write-udec *syncs*) (host-newline))
#-ctil (main)
