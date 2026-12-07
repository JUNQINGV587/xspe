;;;; range.lisp - every packet of the Opus test vectors through OPUS-DECODE, against the encoder's final range.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each packet of each vector that the command line names goes to
;;;; OPUS-DECODE (src/lib/opus/opusdec.lisp) at 48 kHz in stereo, as
;;;; opus_demo of [RFC6716] Appendix A decodes it. The final range of a
;;;; packet (OPUS-FINAL-RANGE) is that of its last frame, with the range of
;;;; a redundant CELT frame in it (4.5.1). It must be the encoder's, which
;;;; the .bit file holds (section 6): it proves each symbol of SILK, of the
;;;; redundancy and of CELT read, in every mode, also where the samples are
;;;; not decoded yet (OPUS-E-UNIMPLEMENTED).

(in-package :lib.opus)

(defconstant pkt-base #x10000000)
(defconstant out-base #x20000000)

(declaim (type opus-dec *dec*))
(defparameter *dec* (make-opus-dec))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (let ((i 0))
    (declare (type u32 i))
    (loop
      (when (< (bit-open i) 0) (return))
      (opus-init *dec* 48000 2)
      (let ((silk 0) (hybrid 0) (celt 0) (exact 0) (refused 0))
        (declare (type u32 silk hybrid celt exact refused))
        (loop while (= (bit-next) 1) do
          (dotimes (k *bit-len*) (wmem-write 8 (+ pkt-base k) (mem-read 8 (+ *bit-pkt* k))))
          (let ((mode (toc-mode (wmem-read 8 pkt-base)))
                (n (opus-decode *dec* pkt-base *bit-len* out-base 5760)))
            (case mode
              (0 (setq silk (+ silk 1)))
              (1 (setq hybrid (+ hybrid 1)))
              (t (setq celt (+ celt 1))))
            (if (and (< n 0) (/= n opus-e-unimplemented))
                (setq refused (+ refused 1))
                (when (= (opus-final-range *dec*) *bit-rng*) (setq exact (+ exact 1))))))
        (host-write-string "vector ") (host-write-udec (+ i 1)) (host-write-string ": ")
        (host-write-udec (+ silk hybrid celt)) (host-write-string " packets (") (host-write-udec silk)
        (host-write-string " SILK-only, ") (host-write-udec hybrid) (host-write-string " hybrid, ")
        (host-write-udec celt) (host-write-string " CELT-only), ") (host-write-udec exact)
        (host-write-string " with the encoder's final range, ") (host-write-udec refused)
        (host-write-string " refused") (host-newline))
      (setq i (+ i 1)))))
