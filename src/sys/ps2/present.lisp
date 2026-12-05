;;;; present.lisp - the PS2's picture: the GS's display circuits read from local memory, hashed, handed to whoever shows it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; At each vertical blank the picture the GS's read circuits make
;;;; (src/isa/gs/priv.lisp) is read pixel by pixel into staging memory as
;;;; RGBA bytes, when anything that could change it changed (drawing,
;;;; transfers, the display registers). A new picture is hashed (64-bit
;;;; FNV-1a of its bytes: what the tests compare) and shown by PS2-SHOW,
;;;; which the binary defines again over the presenter (show.lisp); the
;;;; machine alone (its tests) shows nothing. With the GS's local memory on
;;;; the GPU (show.lisp, --gs gpu) the picture is made there: *PIC-CPU* 0
;;;; leaves the CPU's out, and its hash is the GPU picture's, read back only
;;;; when asked (--frame-hashes, the run's summary).

(in-package :sys.ps2)

(declaim (type (unsigned-byte 32) *pic-buf* *pic-w* *pic-h* *pictures* *pic-log* *pic-cpu*)
         (type (unsigned-byte 64) *pic-key* *pic-hash*))
(defparameter *pic-buf* 0)               ; staging: 1024 x 1024 RGBA at most
(defparameter *pic-w* 0)
(defparameter *pic-h* 0)
(defparameter *pic-key* 0)               ; what the last picture was made from
(defparameter *pic-hash* 0)
(defparameter *pictures* 0)              ; pictures made
(defparameter *pic-log* 0)               ; 1: say each picture's hash (--frame-hashes)
(defparameter *pic-cpu* 1)               ; 1: the CPU makes the picture; 0: the GPU does (show.lisp)

;; the binary defines it again (show.lisp): no direct calls
(declaim (notinline ps2-show))
(declaim (notinline ps2-frame-hash))
(defun ps2-show ()
  "show the last picture: nothing without a presenter"
  nil)

(defun pic-say ()
  "--frame-hashes: the last picture's size and hash"
  (when (= *pic-log* 1)
    (say 0 "frame " (udec *pictures*) " " (udec *pic-w*) "x" (udec *pic-h*) " hash " (hex *pic-hash* 16)))
  nil)

(defun pic-key ()
  "what the picture depends on, folded: drawn pixels, transfers, the display registers"
  ;; a GPU that draws counts no pixels here: its primitives then
  (let ((h (logxor (if (= *pic-cpu* 1) (gsm-pixels *gsm*) (gsm-prims *gsm*)) (ash (gsm-xfers *gsm*) 20))))
    (declare (type (unsigned-byte 64) h))
    (dotimes (k 11)
      (when (or (= k 0) (= k 2) (>= k 7))
        (setq h (wrap 64 (* (logxor h (aref (gsm-priv *gsm*) k)) #x100000001B3)))))
    h))

(defun ps2-picture ()
  "make the picture when it may have changed -> 1 when a new one was made"
  (let ((key (pic-key)))
    (when (and (= key *pic-key*) (/= *pictures* 0))
      (return-from ps2-picture 0))
    (setq *pic-key* key))
  (when (= *pic-buf* 0)
    (setq *pic-buf* (stage-alloc (* 4 1024 1024))))
  (let* ((size (gs-display-size *gsm*)) (w (min 1024 (ldb (byte 16 0) size))) (h (min 1024 (ldb (byte 16 16) size)))
         (hash #xCBF29CE484222325))
    (declare (type (unsigned-byte 64) hash))
    (setq *pic-w* w *pic-h* h)
    (when (= *pic-cpu* 0)
      (setq *pictures* (+ *pictures* 1))
      (return-from ps2-picture 1))
    (dotimes (y h)
      (dotimes (x w)
        (let ((c (gs-display-pixel *gsm* x y)) (a (+ *pic-buf* (* 4 (+ x (* y w))))))
          ;; bytes R G B A (the opaque picture: alpha 255)
          (let ((rgba (logior (ash (ldb (byte 8 0) c) 24) (ash (ldb (byte 8 8) c) 16) (ash (ldb (byte 8 16) c) 8) #xFF)))
            (mem-write 32 a rgba)
            (setq hash (wrap 64 (* (logxor hash (ldb (byte 24 8) rgba)) #x100000001B3)))))))
    (setq *pic-hash* hash *pictures* (+ *pictures* 1))
    (pic-say))
  1)

(defun ps2-frame-hash () *pic-hash*)
