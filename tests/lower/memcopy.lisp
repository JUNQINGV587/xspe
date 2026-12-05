;;;; memcopy.lisp - a byte loop between a byte array that wraps and guest memory, as an SPU's DMA is written
;; SPDX-License-Identifier: GPL-3.0-or-later
;; ctil lowers (dotimes (i n) (setf (aref ls (logand (+ b i) m)) (mem-read 8 (+ e i)))) and the store the other way
;; to one copy (byte_copy_rewrite, lower.c) where the array does not wrap; the loop stays where it wraps, and the
;; resolute copies a byte at a time where guest memory's range runs past the top. Each case prints a sum of what
;; landed, the same as the reference's loop (lower_memcopy; lower_memcopy_c checks the C has the copies).
(in-package :core)

(defvar *mc-ls* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 8) (256)) *mc-ls*))

(defun mc-get (b e n)
  (declare (type (unsigned-byte 32) b e n))
  (dotimes (i n) (setf (aref *mc-ls* (logand (+ b i) 255)) (mem-read 8 (+ e i))))
  nil)

(defun mc-put (b e n)
  (declare (type (unsigned-byte 32) b e n))
  (dotimes (i n) (mem-write 8 (+ e i) (aref *mc-ls* (logand (+ b i) 255))))
  nil)

(defun mc-ls-sum ()
  (let ((s 0))
    (declare (type (unsigned-byte 32) s))
    (dotimes (i 256) (setq s (wrap 32 (+ (* s 31) (aref *mc-ls* i)))))
    s))

(defun mc-mem-sum (e n)
  (declare (type (unsigned-byte 32) e n))
  (let ((s 0))
    (declare (type (unsigned-byte 32) s))
    (dotimes (i n) (setq s (wrap 32 (+ (* s 31) (mem-read 8 (+ e i))))))
    s))

(defun mc-say (what v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string what) (host-write-udec v) (host-newline))

(define-entry main "main" ()
  (dotimes (i 256) (setf (aref *mc-ls* i) (wrap 8 (+ (* i 7) 3))))
  (dotimes (i 512) (mem-write 8 (+ #x2000 i) (wrap 8 (+ (* i 13) 1))))
  (mc-put 16 #x1000 64)
  (mc-say "put 64 from 16: " (mc-mem-sum #x1000 64))
  (mc-put 240 #x1100 32)
  (mc-say "put 32 from 240, the array wrapping: " (mc-mem-sum #x1100 32))
  (mc-get 8 #x2000 100)
  (mc-say "get 100 to 8: " (mc-ls-sum))
  (mc-get 200 #x2100 100)
  (mc-say "get 100 to 200, the array wrapping: " (mc-ls-sum))
  (mc-put 0 #xFFFFFFF0 32)
  (mc-say "put 32 at FFFFFFF0, guest memory wrapping: " (wrap 32 (+ (mc-mem-sum #xFFFFFFF0 16) (mc-mem-sum 0 16))))
  (mc-get 64 #xFFFFFFF8 16)
  (mc-say "get 16 from FFFFFFF8: " (mc-ls-sum))
  (mc-put 0 #x3000 0)
  (mc-say "put 0: " (mc-mem-sum #x3000 4))
  0)
