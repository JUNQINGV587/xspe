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
;;;; The output of a hybrid frame is the sum of the two, saturated. A
;;;; change between CELT-only and SILK or hybrid (4.5.2) uses the
;;;; redundant frame where there is one: its first 2.5 ms take the place of
;;;; the frame's, then a fade of 2.5 ms (with the square of the CELT window)
;;;; goes from one to the other. With no redundant frame, the frame before
;;;; is concealed for 5 ms (2.5 ms before a frame of 2.5 ms) in its own mode
;;;; (celtplc.lisp, silkplc.lisp) and faded into the new frame in the same
;;;; way. After a hybrid frame, a SILK-only frame gets the samples of a
;;;; silent CELT frame of 2.5 ms, whose MDCT overlap fades out the CELT part
;;;; of the frame before.
;;;;
;;;; A frame of 0 or 1 byte (DTX, 4.5.1 of the reference's opus_decode_frame:
;;;; the PLC of the frame before) gives silence for the frame's length here,
;;;; as the README says: the concealment runs only for the transitions.
;;;;
;;;; The reference is opus_decoder_init, opus_decode_native,
;;;; opus_decode_frame and smooth_fade of src/opus_decoder.c in Appendix A.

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
  ;; a frame's CELT output, at FS, interleaved: 20 ms of stereo at 48 kHz, then 5 ms of a redundant frame and 5 ms
  ;; of the concealed frame before a transition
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

;; the channel map of a decoder alone: its channel c is channel c of the output
(declaim (type (simple-array (unsigned-byte 8) (255)) *opus-map-id*))
(defparameter *opus-map-id*
  (let ((v (make-array 255 :element-type '(unsigned-byte 8) :initial-element 0))) (setf (aref v 1) 1) v))

(defun opus-put-frame (st out at n nch map base)
  "the frame's N samples a channel in PCM-SILK into the interleaved 16-bit little-endian output of NCH channels at
   OUT, from sample AT: each output channel c with MAP[c] = BASE + k gets the decoder's channel k (RFC7845 5.1.1),
   the others stay as they are"
  (declare (type opus-dec st) (type (unsigned-byte 64) out) (type (unsigned-byte 32) at n)
           (type (integer 1 255) nch) (type (simple-array (unsigned-byte 8) (255)) map) (type (unsigned-byte 8) base))
  (let ((ch (od-channels st)) (pcm (od-pcm-silk st)))
    (dotimes (c nch)
      (let ((m (aref map c)))
        (when (and (>= m base) (< m (+ base ch)))
          (let ((k (- m base)))
            (dotimes (i n)
              (wmem-write 16 (+ out (* 2 (+ (* (+ at i) nch) c))) (wrap 16 (aref pcm (+ (* i ch) k)))))))))))

(defun opus-decode-redundant (st ea len f5)
  "a redundant CELT frame of LEN bytes at EA, of F5 samples, all bands (4.5.1) -> its final range"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea) (type (unsigned-byte 32) len f5))
  (let ((cl (od-celt st)) (ec (od-ec-red st)))
    (setf (cl-start cl) 0)
    (ec-init ec ea len)
    (celt-decode-frame cl ec len f5 (od-pcm-celt st) 1920)
    (cl-rng cl)))

;;; the CELT output: PCM-CELT holds the CELT part of a frame from 0 (20 ms of stereo at 48 kHz), a redundant
;;; frame from PCM-RED and the concealed transition from PCM-TRANS (5 ms each)
(defconstant pcm-red 1920)
(defconstant pcm-trans 2400)

(defun opus-celt-silence (st f2-5)
  "the CELT frame {#xFF, #xFF} of all bands, of F2-5 samples into PCM-CELT from 0: a silent frame, whose MDCT fades
   out the CELT part of the hybrid frame before (4.5.2)"
  (declare (type opus-dec st) (type (unsigned-byte 32) f2-5))
  (let ((cl (od-celt st)) (ec (od-ec-red st)))
    (setf (cl-start cl) 0)
    (ec-init-fill ec 0 2 1)
    (celt-decode-frame cl ec 2 f2-5 (od-pcm-celt st) 0)))

(defun opus-celt-bands (st)
  "the bands of CELT from the bandwidth, and its channels"
  (declare (type opus-dec st))
  (let ((cl (od-celt st)))
    (setf (cl-end cl) (case (od-bandwidth st) (0 13) ((1 2) 17) (3 19) (t 21))
          (cl-stream-channels cl) (od-stream-channels st))))

(defun opus-decode-lost (st n)
  "the reference's opus_decode_frame with no data, for a transition only (4.5.2): N samples a channel of the frame
   before (2.5 or 5 ms) concealed in its mode into PCM-CELT from PCM-TRANS. SILK conceals 10 ms with its rate and
   channels of the frame before; the CELT part of a hybrid frame is noise, and a CELT-only frame comes from its
   pitch"
  (declare (type opus-dec st) (type (unsigned-byte 32) n))
  (let ((mode (od-prev-mode st)) (ch (od-channels st)) (cl (od-celt st)) (cp (od-pcm-celt st))
        (pcm (od-pcm-silk st)) (silk (od-silk st)))
    (when (/= mode mode-celt)
      (silk-decode silk (od-ec st) 1 ch (silk-channels-internal silk) 10 (sch-fs-khz (silk-ch0 silk)) (od-fs st)
                   pcm 0 1))
    (opus-celt-bands st)
    (setf (cl-start cl) (if (= mode mode-celt) 0 17))
    (if (/= mode mode-silk)
        (celt-decode-lost cl n cp pcm-trans)
        (dotimes (i (* n ch)) (setf (aref cp (+ pcm-trans i)) 0)))
    (when (/= mode mode-celt)
      (dotimes (i (* n ch)) (setf (aref cp (+ pcm-trans i)) (sat16 (+ (aref cp (+ pcm-trans i)) (aref pcm i))))))
    (setf (od-prev-redundancy st) 0)))

(defun opus-smooth-fade (st celt-off pcm-off n to-celt)
  "smooth_fade over N samples a channel, at PCM-OFF of PCM-SILK (the frame's output): from the frame's output to the
   CELT output at CELT-OFF of PCM-CELT when TO-CELT is 1, from the CELT output to the frame's output when it is 0;
   the weight of the second is the square of the window"
  (declare (type opus-dec st) (type (unsigned-byte 32) celt-off pcm-off n) (type bit to-celt))
  (let ((ch (od-channels st)) (inc (truncate 48000 (od-fs st))) (pcm (od-pcm-silk st)) (cp (od-pcm-celt st)))
    (dotimes (c ch)
      (dotimes (i n)
        (let* ((w (fit s16 (mult16-16-q15 (window (* i inc)) (window (* i inc)))))
               (k (+ (* i ch) c))
               (a (aref cp (+ celt-off k))) (b (aref pcm (+ pcm-off k)))
               (in1 (if (= to-celt 1) b a)) (in2 (if (= to-celt 1) a b)))
          (declare (type s16 w a b in1 in2))
          (setf (aref pcm (+ pcm-off k)) (fit s16 (ash (mac16-16 (mult16-16 w in2) (- 32767 w) in1) -15))))))))

(defun opus-decode-frame (st ea len frame-size)
  "opus_decode_frame: the frame of LEN bytes at EA into PCM-SILK from 0, interleaved, room for FRAME-SIZE samples a
   channel -> its samples a channel, or an error"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea) (type (signed-byte 32) len)
           (type (unsigned-byte 32) frame-size))
  (let* ((fs (od-fs st)) (ch (od-channels st)) (f20 (truncate fs 50)) (f5 (truncate fs 200)) (f2-5 (truncate fs 400))
         (audiosize (od-frame-size st)) (mode (od-mode st)) (ec (od-ec st)) (pcm (od-pcm-silk st))
         (cp (od-pcm-celt st)) (cl (od-celt st)) (prev-mode (od-prev-mode st))
         (redundancy 0) (celt-to-silk 0) (red-bytes 0) (red-rng 0) (celt-ret 0) (transition 0) (celt-len 0))
    (declare (type (unsigned-byte 32) red-bytes red-rng celt-len) (type bit redundancy celt-to-silk transition)
             (type (signed-byte 32) celt-ret))
    (when (< frame-size f2-5) (return-from opus-decode-frame opus-e-buffer-too-small))
    ;; DTX: silence for the frame's length (README.md)
    (when (<= len 1)
      (let ((n (min frame-size audiosize)))
        (dotimes (i (* n ch)) (setf (aref pcm i) 0))
        (setf (od-range-final st) 0)
        (return-from opus-decode-frame n)))
    ;; 4.5.2: a change to or from CELT-only; the frame before is concealed for 5 ms and faded into this one
    (when (and (>= prev-mode 0)
               (or (and (= mode mode-celt) (/= prev-mode mode-celt) (= (od-prev-redundancy st) 0))
                   (and (/= mode mode-celt) (= prev-mode mode-celt))))
      (setq transition 1)
      (when (= mode mode-celt)
        (opus-decode-lost st (min f5 audiosize))))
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
                                                payload-ms fs-khz fs pcm (* decoded ch) 0)))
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
    (opus-celt-bands st)
    (when (= redundancy 1) (setq transition 0))
    (when (and (= transition 1) (/= mode mode-celt))
      (opus-decode-lost st (min f5 audiosize)))
    ;; a redundant frame for a change from CELT-only: 5 ms decoded before this frame's CELT part
    (when (and (= redundancy 1) (= celt-to-silk 1))
      (setq red-rng (opus-decode-redundant st (+ ea len) red-bytes f5)))
    ;; 4.3: CELT from band 17 in a hybrid frame, from band 0 in a CELT-only frame
    (setf (cl-start cl) (if (= mode mode-celt) 0 17))
    (if (/= mode mode-silk)
        (progn
          (when (and (/= mode prev-mode) (>= prev-mode 0) (= (od-prev-redundancy st) 0))
            (celt-reset cl))
          (setq celt-len (min f20 audiosize))
          (setq celt-ret (celt-decode-frame cl ec len celt-len cp 0)))
        ;; after a hybrid frame, a silent CELT frame fades out its CELT part
        (when (and (= prev-mode mode-hybrid)
                   (not (and (= redundancy 1) (= celt-to-silk 1) (= (od-prev-redundancy st) 1))))
          (opus-celt-silence st f2-5)
          (setq celt-len f2-5)))
    ;; the frame's output in PCM-SILK: CELT alone, or SILK plus CELT, saturated (4.5)
    (if (= mode mode-celt)
        (dotimes (i (* audiosize ch)) (setf (aref pcm i) (aref cp i)))
        (dotimes (i (* celt-len ch)) (setf (aref pcm i) (sat16 (+ (aref pcm i) (aref cp i))))))
    ;; a redundant frame for a change to CELT-only: decoded after a reset, and faded in over the last 2.5 ms
    (when (and (= redundancy 1) (= celt-to-silk 0))
      (celt-reset cl)
      (setq red-rng (opus-decode-redundant st (+ ea len) red-bytes f5))
      (opus-smooth-fade st (+ pcm-red (* ch f2-5)) (* ch (- audiosize f2-5)) f2-5 1))
    ;; a redundant frame for a change from CELT-only: its first 2.5 ms, then faded out
    (when (and (= redundancy 1) (= celt-to-silk 1))
      (dotimes (i (* ch f2-5)) (setf (aref pcm i) (aref cp (+ pcm-red i))))
      (opus-smooth-fade st (+ pcm-red (* ch f2-5)) (* ch f2-5) f2-5 0))
    ;; the concealed frame before: its first 2.5 ms, then faded out
    (when (= transition 1)
      (if (>= audiosize f5)
          (progn
            (dotimes (i (* ch f2-5)) (setf (aref pcm i) (aref cp (+ pcm-trans i))))
            (opus-smooth-fade st (+ pcm-trans (* ch f2-5)) (* ch f2-5) f2-5 0))
          (opus-smooth-fade st pcm-trans 0 f2-5 0)))
    (setf (od-range-final st) (if (<= len 1) 0 (logxor (ec-rng ec) red-rng))
          (od-prev-mode st) mode
          (od-prev-redundancy st) (if (and (= redundancy 1) (= celt-to-silk 0)) 1 0))
    (if (< celt-ret 0) celt-ret audiosize)))


(defun opus-decode-native (st ea len self-delimited out max nch map base)
  "opus_decode_native: the packet of LEN bytes at EA (self-delimited when SELF-DELIMITED is 1, [RFC6716] Appendix B)
   into the output of NCH channels at OUT through MAP and BASE (OPUS-PUT-FRAME), room for MAX samples a channel ->
   the samples a channel, or OPUS-E-INVALID-PACKET, OPUS-E-BUFFER-TOO-SMALL or OPUS-E-UNIMPLEMENTED. The packet's
   bytes end at (OPKT-END (OD-PK ST)) from EA"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea out) (type (unsigned-byte 32) len max)
           (type bit self-delimited) (type (integer 1 255) nch) (type (simple-array (unsigned-byte 8) (255)) map)
           (type (unsigned-byte 8) base))
  (when (= len 0) (return-from opus-decode-native opus-e-invalid-packet))
  (let ((toc (wmem-read 8 ea)))
    (setf (od-mode st) (toc-mode toc) (od-bandwidth st) (toc-bandwidth toc)
          (od-frame-size st) (toc-frame-samples toc (od-fs st)) (od-stream-channels st) (+ 1 (toc-stereo toc))))
  (let* ((pk (od-pk st)) (count (opus-parse pk ea (min len #x7FFFFFFF) self-delimited)) (n 0))
    (declare (type (unsigned-byte 32) n))
    (when (< count 0) (return-from opus-decode-native count))
    (when (> (* count (od-frame-size st)) max) (return-from opus-decode-native opus-e-buffer-too-small))
    ;; a frame not decoded yet still reads its symbols, and the next frames are read too: the final range is
    ;; that of the last frame
    (let ((unimplemented 0))
      (declare (type bit unimplemented))
      (dotimes (i count)
        (let ((ret (opus-decode-frame st (+ ea (aref (opkt-off pk) i)) (aref (opkt-size pk) i) (- max n))))
          (cond ((= ret opus-e-unimplemented)
                 (setq unimplemented 1 n (+ n (od-frame-size st))))
                ((< ret 0) (return-from opus-decode-native ret))
                (t (opus-put-frame st out n ret nch map base)
                   (setq n (+ n ret))))))
      (if (= unimplemented 1) opus-e-unimplemented n))))

(defun opus-decode (st ea len out max)
  "opus_decode: the packet of LEN bytes at EA into interleaved 16-bit little-endian samples at OUT, room for MAX
   samples a channel -> the samples a channel, or OPUS-E-INVALID-PACKET (a malformed packet, or one of length 0:
   README.md), OPUS-E-BUFFER-TOO-SMALL or OPUS-E-UNIMPLEMENTED (a mode that this step does not decode)"
  (declare (type opus-dec st) (type (unsigned-byte 64) ea out) (type (unsigned-byte 32) len max))
  (opus-decode-native st ea len 0 out max (od-channels st) *opus-map-id* 0))
