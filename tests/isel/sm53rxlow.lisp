;;;; sm53rxlow.lisp - SM53's generated RDNA translator lowered to C (lower_sm53rdna): its kernels' sizes and hashes, and what it refuses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The programs of sm53rx.lisp (RX-PROGRAMS) translated by SM53RX: for
;;;; each, the kernel's dword count (0: refused), why and at which word,
;;;; the VGPRs and SGPRs the kernel uses, and an FNV-1a hash of its dwords.
;;;; Evaluated, (MAIN) prints the same: the lowered C and the evaluated
;;;; translator write the same kernels. isel_sm53rdna_gpu runs the ones it
;;;; takes on the device.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun low-rx-words () (loop for p in (rx-programs) append (rx-program (cdr p)))))

(defmacro low-rx-array ()
  (let ((w (low-rx-words)))
    `(make-array ,(length w) :element-type '(unsigned-byte 64) :initial-contents ',w)))
(defparameter *low-rx-words* (low-rx-array))
(defmacro low-rx-declaim ()
  `(declaim (type (simple-array (unsigned-byte 64) (,(length (low-rx-words)))) *low-rx-words*)))
(low-rx-declaim)
(defvar *low-rx* (make-sm53rx-xl))
(declaim (type sm53rx-xl *low-rx*))

(defun low-rx-run (name at n)
  "the program of N words from word AT of *LOW-RX-WORDS*, translated"
  (declare (type u32 at n))
  (let ((x *low-rx*) (h #xCBF29CE484222325))
    (declare (type (unsigned-byte 64) h))
    (dotimes (i n) (setf (aref (sm53rx-code x) i) (aref *low-rx-words* (+ at i))))
    (let ((m (sm53rx-translate x n)))
      (declare (type u32 m))
      (dotimes (i m) (setq h (wrap 64 (* (logxor h (aref (sm53rx-out x) i)) #x100000001B3))))
      (host-write-string name)
      (host-write-string " dwords ")
      (host-write-dec m)
      (host-write-string " why ")
      (host-write-dec (sm53rx-why x))
      (host-write-string " at ")
      (host-write-dec (sm53rx-fail-pc x))
      (host-write-string " vgprs ")
      (host-write-dec (sm53rx-vgprs x))
      (host-write-string " sgprs ")
      (host-write-dec (sm53rx-sgprs x))
      (host-write-string " hash ")
      (host-write-hex h 16)
      (host-newline))))

(defmacro low-rx-calls ()
  "a LOW-RX-RUN for each program, at its words"
  (let ((at 0) (calls nil))
    (dolist (p (rx-programs))
      (let ((n (length (rx-program (cdr p)))))
        (push `(low-rx-run ,(car p) ,at ,n) calls)
        (incf at n)))
    `(progn ,@(reverse calls))))

(define-entry main "main" ()
  (low-rx-calls))
