;;;; opusdec.lisp - the Opus decoder: a packet's frames to 16-bit PCM ([RFC6716] 4, 4.5).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A packet's TOC byte gives the mode, the bandwidth, the frame size and
;;;; the channels of its frames (3.1). Each frame has its own range coder
;;;; (4.1), and its samples follow those of the frame before. A SILK-only
;;;; frame (4.2) is one call of the SILK layer for each 10 or 20 ms in it;
;;;; the SILK layer runs at 8, 12 or 16 kHz from the bandwidth and resamples
;;;; to the decoder's rate. The SILK state starts again after a CELT-only
;;;; frame (4.5.2).
;;;;
;;;; A hybrid frame (4.5) is SILK at 16 kHz for the band below 8 kHz and
;;;; CELT from band 17 up, from the same range coder. A SILK-only or hybrid
;;;; frame can carry a redundant CELT frame of 5 ms at its end (4.5.1), with
;;;; its own range coder: the final range is that of the frame XOR that of
;;;; the redundant frame.
;;;;
;;;; This step decodes SILK-only and CELT-only frames to samples. Of the
;;;; other frames (hybrid frames, frames with a redundant CELT frame, and
;;;; the first frame after a change to or from CELT-only) it reads every
;;;; symbol, so that the final range is exact, and keeps the state that the
;;;; symbols change; then it refuses the frame with OPUS-E-UNIMPLEMENTED.
;;;; Their samples, and the transitions between the modes (4.5.2: the
;;;; concealment of the frame before for a change to or from CELT-only, the
;;;; fade-out of CELT after a hybrid frame), come in the next step.
;;;;
;;;; A frame of 0 or 1 byte (DTX, 4.5.1 of the reference's opus_decode_frame:
;;;; the PLC of the frame before) gives silence for the frame's length here,
;;;; as the README says: this decoder has no packet loss concealment.
;;;;
;;;; The reference is opus_decoder_init, opus_decode_native and
;;;; opus_decode_frame of src/opus_decoder.c in Appendix A.

(in-package :lib.opus)

(defconstant opus-e-unimplemented -5)

(defstruct (opus-dec (:conc-name od-))
  (fs 48000 :type (unsigned-byte 32))          ; the output rate
  (channels 1 :type (integer 1 2))             ; the output channels
  (stream-channels 1 :type (integer 1 2))      ; the channels of the packet last read
  (mode 0 :type (unsigned-byte 2))
  (bandwidth 0 :type (unsigned-byte 3))
  (frame-size 0 :type (unsigned-byte 16))      ; the samples of one of its frames, at FS
  (prev-mode -1 :type (signed-byte 8))         ; the mode of the frame before; -1 at the start of a stream
  (prev-redundancy 0 :type (unsigned-byte 1))
  (range-final 0 :type (unsigned-byte 32))
  (silk (make-silk) :type silk)
  (celt (make-celt) :type celt)
  (pk (make-opkt) :type opkt)
  (ec (make-ec) :type ec)
  (ec-red (make-ec) :type ec)                  ; the range coder of a redundant CELT frame
  ;; a frame's SILK output, at FS, interleaved: 60 ms of stereo at 48 kHz
  (pcm-silk (make-array 5760 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (5760)))
  ;; a frame's CELT output, at FS, interleaved: 20 ms of stereo at 48 kHz, then 5 ms of a redundant frame
  (pcm-celt (make-array 2880 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (2880))))

(defun opus-reset (st)
  "OPUS_RESET_STATE: the state at the start of a stream (4.5.2); the rate and the channels stay"
  (declare (type opus-dec st))
  (silk-init (od-silk st))
  (celt-reset (od-celt st))
  (setf (od-stream-channels st) (od-channels st) (od-mode st) 0 (od-bandwidth st) 0
        (od-frame-size st) (truncate (od-fs st) 400) (od-prev-mode st) -1 (od-prev-redundancy st) 0
        (od-range-final st) 0)
  opus-ok)

(defun opus-init (st rate channels)
  "opus_decoder_init: ST prepared for RATE (8000, 12000, 16000, 24000 or 48000) and CHANNELS (1 or 2) -> OPUS-OK,
   or OPUS-E-BAD-ARG"
  (declare (type opus-dec st) (type (unsigned-byte 32) rate channels))
  (if (or (not (case rate ((8000 12000 16000 24000 48000) t) (t nil))) (< channels 1) (> channels 2))
      opus-e-bad-arg
      (progn
        (setf (od-fs st) rate (od-channels st) channels)
        ;; a new SILK decoder: no channels before it
        (setf (silk-channels-api (od-silk st)) 0 (silk-channels-internal (od-silk st)) 0)
        (celt-init (od-celt st) rate channels)
        (opus-reset st))))

(defun opus-final-range (st)
  "the range coder's final state after the last packet (4.1): the encoder's, for a conformant decoder (6)"
  (declare (type opus-dec st))
  (od-range-final st))

(defun opus-put-pcm (out at v)
  "the 16-bit sample V as sample AT of the output at OUT, little-endian"
  (declare (type (unsigned-byte 64) out) (type (unsigned-byte 32) at) (type (signed-byte 16) v))
  (wmem-write 16 (+ out (* 2 at)) (wrap 16 v)))

(defun opus-decode-redundant (st ea len f5)
  "a redundant CELT frame of LEN bytes at EA, of F5 samples, all bands (4.5.1) -> its final range"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea) (type (unsigned-byte 32) len f5))
  (let ((cl (od-celt st)) (ec (od-ec-red st)))
    (setf (cl-start cl) 0)
    (ec-init ec ea len)
    (celt-decode-frame cl ec len f5 (od-pcm-celt st) 1920)
    (cl-rng cl)))

(defun opus-decode-frame (st ea len out at frame-size)
  "opus_decode_frame: the frame of LEN bytes at EA into the output at OUT from sample AT, room for FRAME-SIZE
   samples a channel -> its samples a channel, or an error"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea out) (type (signed-byte 32) len)
           (type (unsigned-byte 32) at frame-size))
  (let* ((fs (od-fs st)) (ch (od-channels st)) (f20 (truncate fs 50)) (f5 (truncate fs 200)) (f2-5 (truncate fs 400))
         (audiosize (od-frame-size st)) (mode (od-mode st)) (ec (od-ec st)) (pcm (od-pcm-silk st))
         (cl (od-celt st)) (prev-mode (od-prev-mode st))
         (redundancy 0) (celt-to-silk 0) (red-bytes 0) (red-rng 0) (celt-ret 0) (transition 0))
    (declare (type (unsigned-byte 32) red-bytes red-rng) (type bit redundancy celt-to-silk transition)
             (type (signed-byte 32) celt-ret))
    (when (< frame-size f2-5) (return-from opus-decode-frame opus-e-buffer-too-small))
    ;; DTX: silence for the frame's length (README.md)
    (when (<= len 1)
      (let ((n (min frame-size audiosize)))
        (dotimes (i (* n ch)) (opus-put-pcm out (+ (* at ch) i) 0))
        (setf (od-range-final st) 0)
        (return-from opus-decode-frame n)))
    ;; 4.5.2: a change to or from CELT-only, with no redundant frame for it
    (when (and (>= prev-mode 0)
               (or (and (= mode mode-celt) (/= prev-mode mode-celt) (= (od-prev-redundancy st) 0))
                   (and (/= mode mode-celt) (= prev-mode mode-celt))))
      (setq transition 1))
    (when (> audiosize frame-size) (return-from opus-decode-frame opus-e-bad-arg))
    (ec-init ec ea len)
    ;; 4.2: the SILK layer, again from a cleared state after a CELT-only frame; 16 kHz in a hybrid frame
    (when (/= mode mode-celt)
      (let ((silk (od-silk st))
            (payload-ms (max 10 (truncate (* 1000 audiosize) fs)))
            (fs-khz (if (= mode mode-silk) (case (od-bandwidth st) (0 8) (1 12) (t 16)) 16))
            (decoded 0))
        (declare (type (unsigned-byte 32) decoded))
        (when (= prev-mode mode-celt) (silk-init silk))
        (loop
          (setq decoded (+ decoded (silk-decode silk ec (if (= decoded 0) 1 0) ch (od-stream-channels st)
                                                payload-ms fs-khz fs pcm (* decoded ch))))
          (unless (< decoded audiosize) (return)))))
    ;; 4.5.1: the redundancy flag, its position and its size; a SILK-only frame with 17 bits left has one
    (when (and (/= mode mode-celt) (<= (+ (ec-tell ec) 17 (if (= mode mode-hybrid) 20 0)) (* 8 len)))
      (setq redundancy (if (= mode mode-hybrid) (ec-dec-bit-logp ec 12) 1))
      (when (= redundancy 1)
        (setq celt-to-silk (ec-dec-bit-logp ec 1)
              red-bytes (if (= mode mode-hybrid)
                            (+ (ec-dec-uint ec 256) 2)
                            (- len (ash (+ (ec-tell ec) 7) -3))))
        (setq len (- len red-bytes))
        ;; not in a valid packet; not normative
        (when (< (* 8 len) (ec-tell ec))
          (setq len 0 red-bytes 0 redundancy 0))
        (setf (ec-storage ec) (- (ec-storage ec) red-bytes))))
    ;; the bands of CELT from the bandwidth, and its channels
    (setf (cl-end cl) (case (od-bandwidth st) (0 13) ((1 2) 17) (3 19) (t 21))
          (cl-stream-channels cl) (od-stream-channels st))
    (when (and (= redundancy 1) (= celt-to-silk 1))
      (setq red-rng (opus-decode-redundant st (+ ea len) red-bytes f5)))
    ;; 4.3: CELT from band 17 in a hybrid frame, from band 0 in a CELT-only frame
    (when (/= mode mode-silk)
      (when (and (/= mode prev-mode) (>= prev-mode 0) (= (od-prev-redundancy st) 0))
        (celt-reset cl))
      (setf (cl-start cl) (if (= mode mode-hybrid) 17 0))
      (when (> len 1)
        (setq celt-ret (celt-decode-frame cl ec len (min f20 audiosize) (od-pcm-celt st) 0))))
    (when (and (= redundancy 1) (= celt-to-silk 0))
      (celt-reset cl)
      (setq red-rng (opus-decode-redundant st (+ ea len) red-bytes f5)))
    (setf (od-range-final st) (if (<= len 1) 0 (logxor (ec-rng ec) red-rng))
          (od-prev-mode st) mode
          (od-prev-redundancy st) (if (and (= redundancy 1) (= celt-to-silk 0)) 1 0))
    (when (< celt-ret 0) (return-from opus-decode-frame celt-ret))
    ;; not yet: the hybrid sum, the redundant frames and the transitions between the modes
    (when (or (= mode mode-hybrid) (= redundancy 1) (= transition 1))
      (return-from opus-decode-frame opus-e-unimplemented))
    (if (= mode mode-celt)
        (dotimes (i (* audiosize ch)) (opus-put-pcm out (+ (* at ch) i) (aref (od-pcm-celt st) i)))
        (dotimes (i (* audiosize ch)) (opus-put-pcm out (+ (* at ch) i) (aref pcm i))))
    audiosize))

(defun opus-decode (st ea len out max)
  "opus_decode: the packet of LEN bytes at EA into interleaved 16-bit little-endian samples at OUT, room for MAX
   samples a channel -> the samples a channel, or OPUS-E-INVALID-PACKET (a malformed packet, or one of length 0:
   README.md), OPUS-E-BUFFER-TOO-SMALL or OPUS-E-UNIMPLEMENTED (a mode that this step does not decode)"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea out) (type (unsigned-byte 32) len max))
  (when (= len 0) (return-from opus-decode opus-e-invalid-packet))
  (let ((toc (wmem-read 8 ea)))
    (setf (od-mode st) (toc-mode toc) (od-bandwidth st) (toc-bandwidth toc)
          (od-frame-size st) (toc-frame-samples toc (od-fs st)) (od-stream-channels st) (+ 1 (toc-stereo toc))))
  (let* ((pk (od-pk st)) (count (opus-parse pk ea (min len #x7FFFFFFF) 0)) (n 0))
    (declare (type (unsigned-byte 32) n))
    (when (< count 0) (return-from opus-decode count))
    (when (> (* count (od-frame-size st)) max) (return-from opus-decode opus-e-buffer-too-small))
    ;; a frame not decoded yet still reads its symbols, and the next frames are read too: the final range is
    ;; that of the last frame
    (let ((unimplemented 0))
      (declare (type bit unimplemented))
      (dotimes (i count)
        (let ((ret (opus-decode-frame st (+ ea (aref (opkt-off pk) i)) (aref (opkt-size pk) i) out n (- max n))))
          (cond ((= ret opus-e-unimplemented)
                 (setq unimplemented 1 n (+ n (od-frame-size st))))
                ((< ret 0) (return-from opus-decode ret))
                (t (setq n (+ n ret))))))
      (if (= unimplemented 1) opus-e-unimplemented n))))
