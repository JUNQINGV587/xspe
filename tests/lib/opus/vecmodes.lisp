;;;; vecmodes.lisp - the TOC bytes and the framing of the Opus test vectors' packets.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each packet of each vector that the command line names, copied into the
;;;; wide space and parsed by OPUS-PARSE (src/lib/opus/packet.lisp): the
;;;; packets of each mode, of each frame size, of each framing code, the
;;;; stereo ones, the frames, the samples at 48 kHz (OPUS-SAMPLES), and the
;;;; packets that the parse refuses, which must be none (every packet of
;;;; the vectors is well formed). The counts are those of
;;;; opus_packet_parse and opus_decoder_get_nb_samples of [RFC6716]
;;;; Appendix A on the same packets.

(in-package :lib.opus)

(defconstant pkt-base #x10000000)

(declaim (type opkt *pk*)
         (type (simple-array (unsigned-byte 32) (16)) *count*))
(defparameter *pk* (make-opkt))
;; 0-2 the modes, 3-8 the frame sizes (2.5, 5, 10, 20, 40, 60 ms), 9-12 the codes, 13 stereo, 14 frames, 15 refused
(defparameter *count* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0))

(defun bump (i)
  (declare (type (integer 0 15) i))
  (setf (aref *count* i) (+ (aref *count* i) 1)))

(defmacro write-counts (first &rest names)
  "each count from FIRST on, with its name"
  `(progn ,@(loop for name in names for k from first
                  collect `(progn (host-write-string " ") (host-write-udec (aref *count* ,k))
                                  (host-write-string ,name)))))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (let ((i 0))
    (declare (type u32 i))
    (loop
      (when (< (bit-open i) 0) (return))
      (dotimes (k 16) (setf (aref *count* k) 0))
      (let ((samples 0))
        (declare (type u32 samples))
        (loop while (= (bit-next) 1) do
          (dotimes (k *bit-len*) (wmem-write 8 (+ pkt-base k) (mem-read 8 (+ *bit-pkt* k))))
          (let ((toc (wmem-read 8 pkt-base)))
            (bump (toc-mode toc))
            (bump (case (toc-frame-samples toc 48000) (120 3) (240 4) (480 5) (960 6) (1920 7) (t 8)))
            (bump (+ 9 (logand toc 3)))
            (when (= (toc-stereo toc) 1) (bump 13))
            (let ((n (if (= *bit-len* 0) -1 (opus-parse *pk* pkt-base *bit-len* 0))))
              (if (< n 0)
                  (bump 15)
                  (setf (aref *count* 14) (+ (aref *count* 14) n))))
            (setq samples (+ samples (opus-samples pkt-base *bit-len* 48000)))))
        (host-write-string "vector ") (host-write-udec (+ i 1)) (host-write-string ":")
        (write-counts 0 " silk" " hybrid" " celt") (host-write-string ";")
        (write-counts 3 " x 2.5 ms" " x 5 ms" " x 10 ms" " x 20 ms" " x 40 ms" " x 60 ms")
        (host-write-string ";")
        (write-counts 9 " code 0" " code 1" " code 2" " code 3" " stereo" " frames" " refused")
        (host-write-string "; ") (host-write-udec samples) (host-write-string " samples")
        (host-newline))
      (setq i (+ i 1)))))

#-ctil (main)
