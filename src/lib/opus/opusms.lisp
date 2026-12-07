;;;; opusms.lisp - the multistream decoder: one Opus packet of several streams to many channels ([RFC7845] 5.1.1).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A multistream packet is the packets of its streams, one after the
;;;; other. Each but the last uses the self-delimited framing of [RFC6716]
;;;; Appendix B, so that its end is known; the last takes the rest. The
;;;; first COUPLED streams are stereo and the others mono, and each has its
;;;; own decoder (opusdec.lisp). The mapping of [RFC7845] 5.1.1 gives each
;;;; output channel its source: a value below 2*COUPLED is the left (even)
;;;; or right (odd) channel of a stereo stream, a value from 2*COUPLED is a
;;;; mono stream, and 255 is silence. Two output channels can have the same
;;;; source.
;;;;
;;;; Each stream after the first must give as many samples as the first,
;;;; else the packet is invalid. The final range of the packet is the XOR
;;;; of those of its streams.
;;;;
;;;; The caller owns the decoders: a pool (an array of OPUS-DEC), and the
;;;; state keeps the index of each stream's decoder in it. Thus the state
;;;; is small, and the caller decides how many decoders exist (hwopus keeps
;;;; one pool for all its decoders). STREAMS + COUPLED is at most 255
;;;; (validate_layout), so a state has room for 255 indexes. POOL is any
;;;; simple array of OPUS-DEC; its type is not declared here, so that
;;;; ctil makes the functions for the array that each caller has.
;;;;
;;;; The reference is opus_multistream_decoder_init, validate_layout,
;;;; opus_multistream_decode_native, get_left_channel, get_right_channel,
;;;; get_mono_channel and the OPUS_GET_FINAL_RANGE and OPUS_RESET_STATE
;;;; requests of opus_multistream_decoder_ctl in src/opus_multistream.c of
;;;; Appendix A. Its opus_multistream_decoder_create does not check the
;;;; counts; OPUS-MS-INIT refuses what hwopus refuses before it makes a
;;;; decoder (0 or more than 255 channels, no stream, more coupled streams
;;;; than streams), as [SCARLETNX]'s hwopus_open does.

(in-package :lib.opus)

;; the most streams of a state: STREAMS + COUPLED is at most 255, as validate_layout asks
(defconstant opus-ms-streams 255)

(defstruct (opus-ms (:conc-name oms-))
  (channels 1 :type (integer 1 255))           ; the output channels
  (streams 1 :type (integer 1 255))
  (coupled 0 :type (unsigned-byte 8))          ; the stereo streams, the first ones
  ;; each output channel's source: 2s or 2s + 1 for stereo stream s, s + COUPLED for mono stream s, 255: silence
  (mapping (make-array 255 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (255)))
  ;; the index of each stream's decoder in the caller's pool
  (dec (make-array 255 :element-type '(unsigned-byte 16) :initial-element 0)
   :type (simple-array (unsigned-byte 16) (255))))

(defun opus-ms-init (ms pool rate channels streams coupled map-ea)
  "opus_multistream_decoder_init: MS prepared for RATE, CHANNELS output channels, STREAMS streams of which the
   first COUPLED are stereo, and the mapping of CHANNELS bytes at MAP-EA. Stream s decodes with the decoder of POOL
   whose index the caller put at (AREF (OMS-DEC MS) s) before the call -> OPUS-OK, or OPUS-E-BAD-ARG for a rate,
   counts or a mapping that the reference or hwopus refuses"
  (declare (type opus-ms ms)
           (type (unsigned-byte 32) rate channels streams coupled) (type (unsigned-byte 64) map-ea))
  (when (or (< channels 1) (> channels 255) (< streams 1) (> coupled streams) (> (+ streams coupled) 255))
    (return-from opus-ms-init opus-e-bad-arg))
  ;; validate_layout: each source a channel of a stream, or 255
  (dotimes (c channels)
    (let ((m (wmem-read 8 (+ map-ea c))))
      (when (and (>= m (+ streams coupled)) (/= m 255)) (return-from opus-ms-init opus-e-bad-arg))))
  (dotimes (c channels) (setf (aref (oms-mapping ms) c) (wmem-read 8 (+ map-ea c))))
  (setf (oms-channels ms) channels (oms-streams ms) streams (oms-coupled ms) coupled)
  (dotimes (s streams)
    (let ((r (opus-init (aref pool (aref (oms-dec ms) s)) rate (if (< s coupled) 2 1))))
      (unless (= r opus-ok) (return-from opus-ms-init r))))
  opus-ok)

(defun opus-ms-reset (ms pool)
  "OPUS_RESET_STATE: each stream at the start of a stream (4.5.2)"
  (declare (type opus-ms ms))
  (dotimes (s (oms-streams ms)) (opus-reset (aref pool (aref (oms-dec ms) s))))
  opus-ok)

(defun opus-ms-final-range (ms pool)
  "OPUS_GET_FINAL_RANGE: the XOR of the final ranges of the streams"
  (declare (type opus-ms ms))
  (let ((r 0))
    (declare (type (unsigned-byte 32) r))
    (dotimes (s (oms-streams ms)) (setq r (logxor r (opus-final-range (aref pool (aref (oms-dec ms) s))))))
    r))

(defun opus-ms-decode (ms pool ea len out max)
  "opus_multistream_decode: the packet of LEN bytes at EA into interleaved 16-bit little-endian samples of each
   output channel at OUT, room for MAX samples a channel -> the samples a channel, or OPUS-E-INVALID-PACKET (a
   malformed stream, too few bytes for the streams, streams of different lengths, or a packet of length 0:
   README.md) or OPUS-E-BUFFER-TOO-SMALL"
  (declare (type opus-ms ms) (type (unsigned-byte 64) ea out)
           (type (unsigned-byte 32) len max))
  (let ((streams (oms-streams ms)) (coupled (oms-coupled ms)) (nch (oms-channels ms)) (map (oms-mapping ms))
        (at 0) (left len) (fs max))
    (declare (type (unsigned-byte 32) at left fs))
    (when (or (= len 0) (< len (- (* 2 streams) 1))) (return-from opus-ms-decode opus-e-invalid-packet))
    (dotimes (s streams)
      (when (= left 0) (return-from opus-ms-decode opus-e-invalid-packet))
      (let* ((dec (aref pool (aref (oms-dec ms) s)))
             (ret (opus-decode-native dec (+ ea at) left (if (= s (- streams 1)) 0 1) out fs nch map
                                      (if (< s coupled) (* 2 s) (+ s coupled)))))
        ;; after the first, a stream of another length or with an error is invalid; the first sets the length
        (when (and (> s 0) (/= ret fs)) (return-from opus-ms-decode opus-e-invalid-packet))
        (when (<= ret 0) (return-from opus-ms-decode ret))
        (let ((used (opkt-end (od-pk dec))))
          (setq fs ret at (+ at used) left (- left used)))))
    ;; the channels of no stream are silent
    (dotimes (c nch)
      (when (= (aref map c) 255)
        (dotimes (i fs) (wmem-write 16 (+ out (* 2 (+ (* i nch) c))) 0))))
    fs))
