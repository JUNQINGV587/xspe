;;;; decode.lisp - an Opus test vector decoded by OPUS-DECODE, as opus_demo -d decodes it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The command line: a vector's .bit file (bitfile.lisp), then pcm or
;;;; range, then the output rate and channels, as opus_demo -d RATE
;;;; CHANNELS takes them ([RFC6716] Appendix A, src/opus_demo.c). Each
;;;; packet goes to OPUS-DECODE from the wide space, with room for 120 ms.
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
  (let* ((mode-ea (stage-alloc 64)) (mode-len (host-arg 1 mode-ea 8))
         (pcm-mode (and (> mode-len 0) (= (mem-read 8 mode-ea) 112)))   ; "pcm"
         (rate (arg-number 2)) (channels (arg-number 3))
         (buf (stage-alloc (* 5760 2 2)))
         (packets 0) (exact 0) (unimplemented 0) (refused 0))
    (declare (type u32 packets exact unimplemented refused))
    (unless (= (opus-init *dec* rate channels) opus-ok)
      (host-write-string "opus-init refused the rate or the channels") (host-newline)
      (return-from decode-vector nil))
    (loop while (= (bit-next) 1) do
      (dotimes (k *bit-len*) (wmem-write 8 (+ pkt-base k) (mem-read 8 (+ *bit-pkt* k))))
      (let ((n (opus-decode *dec* pkt-base *bit-len* out-base 5760)))
        (setq packets (+ packets 1))
        (cond ((= n opus-e-unimplemented) (setq unimplemented (+ unimplemented 1)))
              ((< n 0) (setq refused (+ refused 1)))
              (t
               (when (= (opus-final-range *dec*) *bit-rng*) (setq exact (+ exact 1)))
               (when pcm-mode
                 (dotimes (k (* n channels 2)) (mem-write 8 (+ buf k) (wmem-read 8 (+ out-base k))))
                 (host-write-bytes buf (* n channels 2)))))))
    (unless pcm-mode
      (host-write-udec packets) (host-write-string " packets, ") (host-write-udec exact)
      (host-write-string " with the encoder's final range, ") (host-write-udec unimplemented)
      (host-write-string " in a mode not decoded yet, ") (host-write-udec refused) (host-write-string " refused")
      (host-newline))))


(define-entry main "main" ()
  (host-wmem-reserve 39)
  (when (>= (bit-open 0) 0) (decode-vector)))

#-ctil (main)
