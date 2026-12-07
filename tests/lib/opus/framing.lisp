;;;; framing.lisp - the TOC byte and the frames of an Opus packet (src/lib/opus/packet.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each of the 32 configurations of Table 2 of [RFC6716] 3.1: its mode,
;;;; bandwidth and frame size at 48 and 8 kHz. Then packets made here in the
;;;; wide space, one for each framing code of 3.2 and each rule of 3.4
;;;; ([R1] to [R7]): the frame count, each frame's size and first byte and
;;;; the end, or "invalid". With the padding of 3.2.5 as RFC 8251 section 4
;;;; parses it, and the self-delimited framing of Appendix B. Then
;;;; OPUS-SAMPLES, the samples of a packet from its TOC and count alone.
;;;;
;;;; A packet is the bytes given, then FILL bytes of #xA5 up to its length.
;;;; The lines of the golden file are those of opus_packet_parse_impl and
;;;; opus_decoder_get_nb_samples of Appendix A (with the RFC 8251 change)
;;;; on the same packets.

(in-package :lib.opus)

(defconstant pkt-base #x10000000)

(defun write-modes ()
  (dotimes (c 32)
    (let ((toc (ash c 3)))
      (host-write-string "config ") (host-write-udec c)
      (host-write-string (case (toc-mode toc) (0 ": silk ") (1 ": hybrid ") (t ": celt ")))
      (host-write-string (case (toc-bandwidth toc) (0 "nb ") (1 "mb ") (2 "wb ") (3 "swb ") (t "fb ")))
      (host-write-udec (toc-frame-samples toc 48000)) (host-write-string " at 48k, ")
      (host-write-udec (toc-frame-samples toc 8000)) (host-write-string " at 8k, stereo ")
      (host-write-udec (toc-stereo (logior toc 4)))
      (host-newline))))

(declaim (type opkt *pk*))
(defparameter *pk* (make-opkt))

(defun write-parse (len sd)
  (declare (type (integer 1 #x7FFFFFFF) len) (type (unsigned-byte 1) sd))
  (let ((n (opus-parse *pk* pkt-base len sd)))
    (if (< n 0)
        (host-write-string "invalid")
        (progn (host-write-udec n) (host-write-string " frames:")
               (dotimes (i n)
                 (host-write-string " ") (host-write-udec (aref (opkt-size *pk*) i))
                 (host-write-string "@") (host-write-udec (aref (opkt-off *pk*) i)))
               (host-write-string ", end ") (host-write-udec (opkt-end *pk*))))
    (host-newline)))

;; (pkt name sd len b...): the packet of the bytes B and #xA5 up to LEN, parsed; SD 1 for self-delimited framing
(defmacro pkt (name sd len &rest bytes)
  `(progn
     (loop for i from ,(length bytes) below ,len do (wmem-write 8 (+ pkt-base i) #xA5))
     ,@(loop for b in bytes for i from 0 collect `(wmem-write 8 ,(+ pkt-base i) ,b))
     (host-write-string ,(concatenate 'string name ": "))
     (write-parse ,len ,sd)))

;; (nsamples name len b...): OPUS-SAMPLES at 48 kHz of the packet of the bytes B and #xA5 up to LEN
(defmacro nsamples (name len &rest bytes)
  `(progn
     (loop for i from ,(length bytes) below ,len do (wmem-write 8 (+ pkt-base i) #xA5))
     ,@(loop for b in bytes for i from 0 collect `(wmem-write 8 ,(+ pkt-base i) ,b))
     (host-write-string ,(concatenate 'string name ": "))
     (host-write-udec (opus-samples pkt-base ,len 48000))
     (host-newline)))

(defun write-framing ()
  ;; code 0: one frame, the rest of the packet; [R2] holds it to 1275 bytes
  (pkt "code 0" 0 10 #x00)
  (pkt "code 0, no frame bytes" 0 1 #x08)
  (pkt "code 0, 1275 bytes" 0 1276 #x78)
  (pkt "code 0, 1276 bytes (R2)" 0 1277 #x78)
  ;; code 1: two frames of equal size; [R3] the rest is even
  (pkt "code 1" 0 7 #x01)
  (pkt "code 1, no frame bytes" 0 1 #x01)
  (pkt "code 1, odd (R3)" 0 6 #x01)
  (pkt "code 1, 2 x 1275" 0 2551 #xF9)
  (pkt "code 1, 2 x 1276 (R2)" 0 2553 #xF9)
  ;; code 2: the first frame's size coded, the second the rest; [R4] the size fits
  (pkt "code 2" 0 9 #x02 3)
  (pkt "code 2, first empty" 0 5 #x02 0)
  (pkt "code 2, two-byte size" 0 300 #x02 252 1)
  (pkt "code 2, size 1275" 0 1280 #x02 255 255)
  (pkt "code 2, no size (R4)" 0 1 #x02)
  (pkt "code 2, half a size (R4)" 0 2 #x02 252)
  (pkt "code 2, size past the end (R4)" 0 6 #x02 5)
  (pkt "code 2, second 1277 (R2)" 0 1280 #x02 1)
  ;; code 3: a count byte; [R5] at least one frame and at most 120 ms
  (pkt "code 3, no count (R6)" 0 1 #x03)
  (pkt "code 3, count 0 (R5)" 0 2 #x03 #x00)
  (pkt "code 3 cbr, 12 x 10 ms" 0 26 #x03 12)
  (pkt "code 3 cbr, 13 x 10 ms (R5)" 0 28 #x03 13)
  (pkt "code 3 cbr, 48 x 2.5 ms" 0 50 #x83 48)
  (pkt "code 3 cbr, 49 x 2.5 ms (R5)" 0 51 #x83 49)
  (pkt "code 3 cbr, 2 x 60 ms" 0 10 #x1B 2)
  (pkt "code 3 cbr, 3 x 60 ms (R5)" 0 11 #x1B 3)
  (pkt "code 3 cbr" 0 11 #x03 3)
  (pkt "code 3 cbr, uneven (R6)" 0 12 #x03 3)
  (pkt "code 3 vbr" 0 13 #x03 #x83 2 3)
  (pkt "code 3 vbr, last empty" 0 9 #x03 #x83 2 3)
  (pkt "code 3 vbr, two-byte sizes" 0 900 #x03 #x83 252 2 253 3)
  (pkt "code 3 vbr, sizes past the end (R7)" 0 8 #x03 #x83 2 3)
  (pkt "code 3 vbr, a size past the end (R7)" 0 6 #x03 #x83 2 3)
  ;; padding (3.2.5): its bytes, 255 for 254 and one more
  (pkt "code 3 padding" 0 14 #x03 #x41 4)
  (pkt "code 3 padding 0" 0 10 #x03 #x41 0)
  (pkt "code 3 padding 255 10" 0 300 #x03 #x42 255 10)
  (pkt "code 3 padding 255 255 0" 0 513 #x03 #x41 255 255 0)
  (pkt "code 3 padding, all" 0 8 #x03 #x41 5)
  (pkt "code 3 padding, past the end (R6)" 0 8 #x03 #x41 6)
  (pkt "code 3 padding, no length (R6)" 0 2 #x03 #x41)
  (pkt "code 3 padding, a run of 255 (R6, RFC 8251)" 0 8 #x03 #x41 255 255 255 255 255 255)
  (pkt "code 3 padding, 255 past the end (R6, RFC 8251)" 0 300 #x03 #x41 255 255 0)
  (pkt "code 3 vbr padding" 0 20 #x03 #xC2 3 2)
  ;; self-delimited (Appendix B): the last size coded too, and the bytes after it are the next stream's
  (pkt "self-delimited code 0" 1 12 #x00 5)
  (pkt "self-delimited code 0, past the end" 1 5 #x00 5)
  (pkt "self-delimited code 0, no size" 1 1 #x00)
  (pkt "self-delimited code 1" 1 12 #x01 4)
  (pkt "self-delimited code 1, past the end" 1 8 #x01 4)
  (pkt "self-delimited code 2" 1 12 #x02 3 4)
  (pkt "self-delimited code 2, past the end" 1 8 #x02 3 4)
  (pkt "self-delimited code 3 cbr" 1 20 #x03 3 2)
  (pkt "self-delimited code 3 vbr" 1 20 #x03 #x83 2 3 4)
  (pkt "self-delimited code 3 vbr, last past the rest" 1 12 #x03 #x83 2 3 4)
  (pkt "self-delimited code 0, 1000 bytes" 1 1600 #x00 252 187))

(defun write-samples ()
  (nsamples "no bytes" 0)
  (nsamples "silk 20 ms" 1 #x08)
  (nsamples "silk 60 ms, code 1" 1 #x19)
  (nsamples "silk 60 ms, code 3 x 2" 2 #x1B 2)
  (nsamples "silk 60 ms, code 3 x 3" 2 #x1B 3)
  (nsamples "celt 2.5 ms, code 3 x 48" 2 #x83 48)
  (nsamples "celt 2.5 ms, code 3 x 63" 2 #x83 63)
  (nsamples "code 3, no count" 1 #x03)
  (nsamples "code 3, count 0" 2 #x03 0)
  (nsamples "hybrid 20 ms, code 2" 1 #x7A))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (write-modes)
  (write-framing)
  (write-samples))

#-ctil (main)
