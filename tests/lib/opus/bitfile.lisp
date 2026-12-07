;;;; bitfile.lisp - the .bit files of the Opus test vectors, read packet by packet.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A vector's .bit file is what opus_demo writes ([RFC6716] Appendix A,
;;;; src/opus_demo.c, its int_to_char and the loop that writes a packet):
;;;; for each packet, its length and the encoder's final range, each 32
;;;; bits big-endian, then the packet's bytes. A test names the file on its
;;;; command line; BIT-OPEN reads it whole into the staging area, and
;;;; BIT-NEXT steps from one packet to the next.

(in-package :lib.opus)

(declaim (type u32 *bit-at* *bit-end* *bit-pkt* *bit-len* *bit-rng*))
(defparameter *bit-at* 0)       ; the next packet's header
(defparameter *bit-end* 0)
(defparameter *bit-pkt* 0)      ; the packet BIT-NEXT found: its bytes, its length
(defparameter *bit-len* 0)
(defparameter *bit-rng* 0)      ; and the encoder's final range after it

(defun bit-open (i)
  "read the .bit file that command-line argument I names -> its size, or a negative FMT-E- code (FMT-E-NOTFOUND,
   said by no one, past the last argument)"
  (declare (type u32 i))
  (stage-reset)
  (if (< (host-arg i stage-base 0) 0)
      fmt-e-notfound
      (bit-load i)))

(defun bit-load (i)
  (declare (type u32 i))
  (arg-file-load (size i (stage-alloc size) 8 #x1000000) "opus" ".bit file"
    (setq *bit-end* (+ (- *stage-top* (* 64 (ceiling size 64))) size)
          *bit-at* (- *bit-end* size))
    size))

(defun bit-next ()
  "the next packet into *BIT-PKT*, *BIT-LEN* and *BIT-RNG* -> 1, or 0 at the file's end; a header
   that runs past the end is said and ends the file"
  (cond ((>= *bit-at* *bit-end*) 0)
        ((> (+ *bit-at* 8 (mem-read 32 *bit-at*)) *bit-end*)
         (say 0 "opus: a packet runs past the end of the .bit file") 0)
        (t (setq *bit-len* (mem-read 32 *bit-at*)
                 *bit-rng* (mem-read 32 (+ *bit-at* 4))
                 *bit-pkt* (+ *bit-at* 8))
           (setq *bit-at* (+ *bit-pkt* *bit-len*))
           1)))
