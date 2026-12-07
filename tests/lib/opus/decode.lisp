;;;; decode.lisp - an Opus test vector decoded by OPUS-DECODE, as opus_demo -d decodes it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The command line: pcm or range, the output rate and channels, as
;;;; opus_demo -d RATE CHANNELS takes them ([RFC6716] Appendix A,
;;;; src/opus_demo.c), then one or more segments of three arguments: a
;;;; .bit file (bitfile.lisp), the first packet and the count of packets
;;;; (0: to the end of the file). One decoder decodes the segments in
;;;; order, so that a test can join the packets of two vectors into a
;;;; stream with a change of mode that no vector has. Each packet goes to
;;;; OPUS-DECODE from the wide space, with room for 120 ms.
;;;;
;;;; - pcm: the samples go to stdout, 16-bit little-endian and interleaved,
;;;;   as opus_demo writes its output. tests/lib/opus/vectors.cmake judges
;;;;   them with opus_compare and keeps their SHA-1.
;;;; - range: one line of counts: the packets, those whose final range
;;;;   (opus-final-range) is the encoder's from the .bit file (section 6),
;;;;   and the refused ones by result.

(in-package :lib.opus)

(defconstant pkt-base #x10000000)
(defconstant out-base #x20000000)

(declaim (type opus-dec *dec*))
(defparameter *dec* (make-opus-dec))

(defun arg-number (i)
  "command-line argument I as a decimal number, or 0"
  (declare (type u32 i))
  (let* ((ea (stage-alloc 64)) (len (host-arg i ea 32)) (n 0))
    (declare (type s32 len) (type u32 n))
    (dotimes (k (max len 0))
      (let ((d (mem-read 8 (+ ea k))))
        (when (and (>= d 48) (<= d 57)) (setq n (+ (* n 10) (- d 48))))))
    n))

(defun decode-vector ()
  (let* ((mode-ea (stage-alloc 64)) (mode-len (host-arg 0 mode-ea 8))
         (pcm-mode (and (> mode-len 0) (= (mem-read 8 mode-ea) 112)))   ; "pcm"
         (rate (arg-number 1)) (channels (arg-number 2))
         (packets 0) (exact 0) (unimplemented 0) (refused 0) (seg 3))
    (declare (type u32 packets exact unimplemented refused seg))
    (unless (= (opus-init *dec* rate channels) opus-ok)
      (host-write-string "opus-init refused the rate or the channels") (host-newline)
      (return-from decode-vector nil))
    ;; each segment: BIT-OPEN clears the staging area, so the numbers are read first
    (loop
      (let ((fst (arg-number (+ seg 1))) (count (arg-number (+ seg 2))) (k 0))
        (declare (type u32 fst count k))
        (unless (>= (bit-open seg) 0) (return))
        (let ((buf (stage-alloc (* 5760 2 2))))
          (loop while (and (or (= count 0) (< k (+ fst count))) (= (bit-next) 1)) do
            (when (>= k fst)
              (dotimes (j *bit-len*) (wmem-write 8 (+ pkt-base j) (mem-read 8 (+ *bit-pkt* j))))
              (let ((n (opus-decode *dec* pkt-base *bit-len* out-base 5760)))
                (setq packets (+ packets 1))
                (cond ((= n opus-e-unimplemented) (setq unimplemented (+ unimplemented 1)))
                      ((< n 0) (setq refused (+ refused 1)))
                      (t
                       (when (= (opus-final-range *dec*) *bit-rng*) (setq exact (+ exact 1)))
                       (when pcm-mode
                         (dotimes (j (* n channels 2)) (mem-write 8 (+ buf j) (wmem-read 8 (+ out-base j))))
                         (host-write-bytes buf (* n channels 2)))))))
            (setq k (+ k 1)))))
      (setq seg (+ seg 3)))
    (unless pcm-mode
      (host-write-udec packets) (host-write-string " packets, ") (host-write-udec exact)
      (host-write-string " with the encoder's final range, ") (host-write-udec unimplemented)
      (host-write-string " in a mode not decoded yet, ") (host-write-udec refused) (host-write-string " refused")
      (host-newline))))


(define-entry main "main" ()
  (host-wmem-reserve 39)
  (decode-vector))

#-ctil (main)
