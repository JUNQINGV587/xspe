;;;; rangesilk.lisp - the SILK symbols of the Opus test vectors against the encoder's final range.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each packet of each vector that the command line names goes through
;;;; the SILK layer (SILK-DECODE, src/lib/opus/silkdec.lisp) as
;;;; opus_decode_frame of [RFC6716] Appendix A calls it: each frame with
;;;; its own range decoder, silk_Decode called until the frame's samples
;;;; are read, and the SILK state cleared after a CELT-only packet. The
;;;; SILK part of a hybrid frame is read too, so that the state is right
;;;; for the SILK-only packets after it.
;;;;
;;;; The final range of a packet is that of its last frame (section 6). For
;;;; a SILK-only frame it is the range decoder's state after the SILK
;;;; symbols, unless the frame has room for a redundant CELT frame
;;;; (4.5.1): then the CELT frame's range is part of it, and the packet is
;;;; only counted here. Each other SILK-only packet's range must be the
;;;; encoder's, which the .bit file holds: it proves each symbol read.

(in-package :lib.opus)

(defconstant pkt-base #x10000000)

(declaim (type opkt *pk*) (type ec *ec*) (type silk *silk*) (type (simple-array (signed-byte 16) (5760)) *out*))
(defparameter *pk* (make-opkt))
(defparameter *out* (make-array 5760 :element-type '(signed-byte 16) :initial-element 0))
(defparameter *ec* (make-ec))
(defparameter *silk* (make-silk))

(defun silk-khz (toc)
  "the internal rate of a SILK or hybrid packet: 8, 12 or 16 kHz"
  (declare (type u8 toc))
  (if (= (toc-mode toc) mode-silk) (case (toc-bandwidth toc) (0 8) (1 12) (t 16)) 16))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (let ((i 0))
    (declare (type u32 i))
    (loop
      (when (< (bit-open i) 0) (return))
      (silk-init *silk*)
      (setf (silk-channels-api *silk*) 0 (silk-channels-internal *silk*) 0)
      (let ((silk-only 0) (exact 0) (redundant 0) (wrong 0) (prev-mode -1))
        (declare (type u32 silk-only exact redundant wrong) (type (signed-byte 8) prev-mode))
        (loop while (= (bit-next) 1) do
          (dotimes (k *bit-len*) (wmem-write 8 (+ pkt-base k) (mem-read 8 (+ *bit-pkt* k))))
          (let* ((toc (wmem-read 8 pkt-base))
                 (mode (toc-mode toc))
                 (n (opus-parse *pk* pkt-base *bit-len* 0))
                 (fsamples (toc-frame-samples toc 48000))
                 (payload-ms (max 10 (floor fsamples 48)))
                 (last-redundant 0))
            (declare (type (unsigned-byte 1) last-redundant))
            (when (/= mode mode-celt)
              (dotimes (f n)
                (let ((len (aref (opkt-size *pk*) f)))
                  (when (= prev-mode mode-celt) (silk-init *silk*))
                  (ec-init *ec* (+ pkt-base (aref (opkt-off *pk*) f)) len)
                  (let ((done 0))
                    (declare (type u32 done))
                    (loop
                      (setq done (+ done (silk-decode *silk* *ec* (if (= done 0) 1 0) 2 (+ 1 (toc-stereo toc))
                                                      payload-ms (silk-khz toc) 48000 *out* (* 2 done))))
                      (unless (< done fsamples) (return))))
                  ;; 4.5.1: a SILK-only frame with 17 bits left has a redundant CELT frame
                  (setq last-redundant
                        (if (and (= mode mode-silk) (<= (+ (ec-tell *ec*) 17) (* 8 len))) 1 0))
                  (setq prev-mode mode)))
              (when (= mode mode-silk)
                (setq silk-only (+ silk-only 1))
                (cond ((= last-redundant 1) (setq redundant (+ redundant 1)))
                      ((= (ec-rng *ec*) *bit-rng*) (setq exact (+ exact 1)))
                      (t (setq wrong (+ wrong 1))))))
            (when (= mode mode-celt) (setq prev-mode mode))))
        (host-write-string "vector ") (host-write-udec (+ i 1)) (host-write-string ": ")
        (host-write-udec silk-only) (host-write-string " SILK-only packets, ") (host-write-udec exact)
        (host-write-string " with the encoder's final range, ") (host-write-udec redundant)
        (host-write-string " with a redundant CELT frame, ") (host-write-udec wrong) (host-write-string " wrong")
        (host-newline))
      (setq i (+ i 1)))))

#-ctil (main)
