;;;; silkdec.lisp - the SILK layer of an Opus frame and the side information of a SILK frame ([RFC6716] 4.2).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SILK layer of a 10 to 60 ms Opus frame (4.2.1 to 4.2.6) is one to
;;;; three SILK frames of 10 or 20 ms for each channel. Its first call for
;;;; the Opus frame reads the header bits: a VAD flag for each SILK frame
;;;; and an LBRR flag for each channel (4.2.3), then the LBRR flags of
;;;; each frame of a 40 or 60 ms frame (4.2.4). The LBRR frames (4.2.5,
;;;; forward error correction) come next: they are parsed, so that the
;;;; regular frames after them are read at the right place, and they are
;;;; not decoded (README.md). Each call then reads one regular SILK frame
;;;; of each channel (4.2.6): for a stereo stream, the prediction weights
;;;; (4.2.7.1) and the mid-only flag (4.2.7.2) first. A side channel that
;;;; returns after mid-only frames starts from a reset state (RFC 8251
;;;; section 3).
;;;;
;;;; A SILK frame's side information (4.2.7.3 to 4.2.7.7) is its type and
;;;; quantization offset type, the gains of its subframes, the indices of
;;;; its NLSF vector (stage 1 and the residuals of stage 2), the NLSF
;;;; interpolation weight, and for a voiced frame the pitch lag, the pitch
;;;; contour, the LTP filters and the LTP scaling, then the seed of its LCG.
;;;; A frame coded conditionally (the frame before it in the packet was
;;;; coded) codes its first gain and its pitch lag against the frame before.
;;;; The excitation follows (silkexc.lisp).
;;;;
;;;; The reference is silk_Decode in silk/dec_API.c, silk_decoder_set_fs,
;;;; silk_init_decoder, silk_decode_indices, silk_NLSF_unpack and
;;;; silk_stereo_decode_pred and silk_stereo_decode_mid_only of Appendix A,
;;;; with RFC 8251's change of the stereo reset. The tables are in
;;;; gen/silktab.lisp. This file reads the symbols. The parameters that the
;;;; indices stand for, the synthesis and the resampling are the later parts
;;;; of the area.

(in-package :lib.opus)

(defconstant silk-max-frame 320)       ; MAX_FRAME_LENGTH: 20 ms at 16 kHz
(defconstant type-no-voice 0)
(defconstant type-unvoiced 1)
(defconstant type-voiced 2)
(defconstant code-independently 0)
(defconstant code-independently-no-ltp-scaling 1)
(defconstant code-conditionally 2)
(defconstant nlsf-max-amplitude 4)     ; NLSF_QUANT_MAX_AMPLITUDE

;;; ---- a channel's state (silk_decoder_state) --------------------------------------------------

(defstruct (silk-ch (:conc-name sch-))
  (fs-khz 0 :type (unsigned-byte 8))              ; 0 until silk-set-fs: 8, 12 or 16
  (nb-subfr 0 :type (unsigned-byte 8))            ; 2 (10 ms) or 4 (20 ms)
  (subfr-length 0 :type (unsigned-byte 8))
  (frame-length 0 :type (unsigned-byte 16))
  (lpc-order 0 :type (unsigned-byte 8))           ; 10 for NB and MB, 16 for WB
  (frames-per-packet 0 :type (unsigned-byte 8))
  (frames-decoded 0 :type (unsigned-byte 8))
  (vad-flags (make-array 3 :element-type '(unsigned-byte 1) :initial-element 0)
   :type (simple-array (unsigned-byte 1) (3)))
  (lbrr-flag 0 :type (unsigned-byte 1))
  (lbrr-flags (make-array 3 :element-type '(unsigned-byte 1) :initial-element 0)
   :type (simple-array (unsigned-byte 1) (3)))
  (ec-prev-signal-type 0 :type (unsigned-byte 2))
  (ec-prev-lag-index 0 :type (signed-byte 16))
  (pitch-lag-low-bits-icdf 0 :type (unsigned-byte 16))   ; offsets in *SILK-U8*
  (pitch-contour-icdf 0 :type (unsigned-byte 16))
  (first-frame-after-reset 1 :type (unsigned-byte 1))
  (lag-prev 0 :type (signed-byte 32))
  (last-gain-index 0 :type (signed-byte 8))
  (prev-signal-type 0 :type (unsigned-byte 2))
  ;; the indices of the frame last read (SideInfoIndices)
  (signal-type 0 :type (unsigned-byte 2))
  (quant-offset-type 0 :type (unsigned-byte 1))
  (gains-indices (make-array 4 :element-type '(signed-byte 8) :initial-element 0)
   :type (simple-array (signed-byte 8) (4)))
  (nlsf-indices (make-array 17 :element-type '(signed-byte 8) :initial-element 0)
   :type (simple-array (signed-byte 8) (17)))
  (nlsf-interp-coef-q2 0 :type (signed-byte 8))
  (lag-index 0 :type (signed-byte 16))
  (contour-index 0 :type (signed-byte 8))
  (per-index 0 :type (signed-byte 8))
  (ltp-index (make-array 4 :element-type '(signed-byte 8) :initial-element 0)
   :type (simple-array (signed-byte 8) (4)))
  (ltp-scale-index 0 :type (signed-byte 8))
  (seed 0 :type (signed-byte 8))
  ;; the excitation of the frame last read (silkexc.lisp): 16 more than a frame, for 10 ms at 12 kHz
  (pulses (make-array 336 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (336)))
  ;; silkexc.lisp's work: each shell block's pulse count and LSB count
  (sums (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (shifts (make-array 21 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (21))))

;;; ---- the decoder (silk_decoder) ---------------------------------------------------------------

(defstruct (silk (:conc-name silk-))
  (ch0 (make-silk-ch) :type silk-ch)
  (ch1 (make-silk-ch) :type silk-ch)
  (channels-api 0 :type (unsigned-byte 2))
  (channels-internal 0 :type (unsigned-byte 2))
  (prev-decode-only-middle 0 :type (unsigned-byte 1))
  (decode-only-middle 0 :type (unsigned-byte 1))  ; of the frame last read
  (ms-pred-q13 (make-array 2 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (2))))

(defun silk-chan (s n)
  "channel N (0 mid or mono, 1 side) of S"
  (declare (type silk s) (type (integer 0 1) n))
  (if (= n 0) (silk-ch0 s) (silk-ch1 s)))

(defun silk-ch-reset-frame (c)
  "the reset of a side channel that returns, and part of a change of rate: the state of the frame before"
  (declare (type silk-ch c))
  (setf (sch-first-frame-after-reset c) 1 (sch-lag-prev c) 100 (sch-last-gain-index c) 10
        (sch-prev-signal-type c) type-no-voice))

(defun silk-ch-init (c)
  "silk_init_decoder: a channel's state cleared"
  (declare (type silk-ch c))
  (setf (sch-fs-khz c) 0 (sch-nb-subfr c) 0 (sch-subfr-length c) 0 (sch-frame-length c) 0 (sch-lpc-order c) 0
        (sch-frames-per-packet c) 0 (sch-frames-decoded c) 0 (sch-lbrr-flag c) 0
        (sch-ec-prev-signal-type c) 0 (sch-ec-prev-lag-index c) 0
        (sch-pitch-lag-low-bits-icdf c) 0 (sch-pitch-contour-icdf c) 0
        (sch-first-frame-after-reset c) 1 (sch-lag-prev c) 0 (sch-last-gain-index c) 0
        (sch-prev-signal-type c) 0)
  (dotimes (i 3) (setf (aref (sch-vad-flags c) i) 0 (aref (sch-lbrr-flags c) i) 0)))

(defun silk-init (s)
  "silk_InitDecoder: both channels cleared. The channel counts of the last call stay (a new decoder starts with 0)"
  (declare (type silk s))
  (silk-ch-init (silk-ch0 s))
  (silk-ch-init (silk-ch1 s))
  (setf (silk-prev-decode-only-middle s) 0 (silk-decode-only-middle s) 0)
  (dotimes (i 2) (setf (aref (silk-ms-pred-q13 s) i) 0)))

(defun silk-set-fs (c fs-khz)
  "silk_decoder_set_fs: the internal rate FS-KHZ and the frame length of NB-SUBFR subframes"
  (declare (type silk-ch c) (type (integer 8 16) fs-khz))
  (let ((frame-length (* (sch-nb-subfr c) 5 fs-khz)))
    (setf (sch-subfr-length c) (* 5 fs-khz))
    (when (or (/= (sch-fs-khz c) fs-khz) (/= frame-length (sch-frame-length c)))
      (setf (sch-pitch-contour-icdf c)
            (if (= fs-khz 8)
                (if (= (sch-nb-subfr c) 4) silk-pitch-contour-nb-icdf silk-pitch-contour-10-ms-nb-icdf)
                (if (= (sch-nb-subfr c) 4) silk-pitch-contour-icdf silk-pitch-contour-10-ms-icdf)))
      (when (/= (sch-fs-khz c) fs-khz)
        (setf (sch-lpc-order c) (if (= fs-khz 16) 16 10)
              (sch-pitch-lag-low-bits-icdf c)
              (case fs-khz (16 silk-uniform8-icdf) (12 silk-uniform6-icdf) (t silk-uniform4-icdf)))
        (silk-ch-reset-frame c))
      (setf (sch-fs-khz c) fs-khz (sch-frame-length c) frame-length))))

;;; ---- the side information of a frame (4.2.7.1 to 4.2.7.7) -----------------------------------

(defmacro icdf (ec off)
  "a symbol of the table at OFF of *SILK-U8*, of a total 2^8 (every table of SILK)"
  `(ec-dec-icdf ,ec *silk-u8* ,off 8))

(defun silk-stereo-pred (ec pred)
  "4.2.7.1 silk_stereo_decode_pred: the two prediction weights, Q13, into PRED"
  (declare (type ec ec) (type (simple-array (signed-byte 32) (2)) pred))
  (let* ((n (icdf ec silk-stereo-pred-joint-icdf))
         (i2-0 (floor n 5)) (i2-1 (- n (* 5 i2-0)))
         (i0-0 (icdf ec silk-uniform3-icdf)) (i1-0 (icdf ec silk-uniform5-icdf))
         (i0-1 (icdf ec silk-uniform3-icdf)) (i1-1 (icdf ec silk-uniform5-icdf)))
    (dotimes (k 2)
      (let* ((ix0 (+ (if (= k 0) i0-0 i0-1) (* 3 (if (= k 0) i2-0 i2-1))))
             (ix1 (if (= k 0) i1-0 i1-1))
             (low (aref *silk-s16* (+ silk-stereo-pred-quant-q13 ix0)))
             ;; SILK_FIX_CONST(0.5 / STEREO_QUANT_SUB_STEPS, 16) = 6554
             (step (smulwb (- (aref *silk-s16* (+ silk-stereo-pred-quant-q13 ix0 1)) low) 6554)))
        (setf (aref pred k) (smlabb low step (+ (* 2 ix1) 1)))))
    (setf (aref pred 0) (- (aref pred 0) (aref pred 1)))))

(defun silk-decode-indices (c ec frame lbrr cond)
  "silk_decode_indices: the side information of the channel C's frame FRAME (LBRR 1 for an LBRR frame), coded
   as COND says"
  (declare (type silk-ch c) (type ec ec) (type (integer 0 2) frame) (type (unsigned-byte 1) lbrr)
           (type (integer 0 2) cond))
  ;; 4.2.7.3: the frame type and the quantization offset type
  (let ((ix (if (or (= lbrr 1) (= (aref (sch-vad-flags c) frame) 1))
                (+ (icdf ec silk-type-offset-vad-icdf) 2)
                (icdf ec silk-type-offset-no-vad-icdf))))
    (setf (sch-signal-type c) (ash ix -1) (sch-quant-offset-type c) (logand ix 1)))
  ;; 4.2.7.4: the gains, the first against the frame before when coded conditionally
  (let ((g (sch-gains-indices c)))
    (setf (aref g 0)
          (if (= cond code-conditionally)
              (icdf ec silk-delta-gain-icdf)
              (+ (ash (icdf ec (+ silk-gain-icdf (* 8 (sch-signal-type c)))) 3)
                 (icdf ec silk-uniform8-icdf))))
    (loop for i from 1 below (sch-nb-subfr c) do (setf (aref g i) (icdf ec silk-delta-gain-icdf))))
  ;; 4.2.7.5.1 and 4.2.7.5.2: the NLSF stage 1 index, and the stage 2 residuals with their tables from
  ;; silk_NLSF_unpack (each entry of CB2_SELECT names the tables of two coefficients)
  (let* ((wb (= (sch-lpc-order c) 16))
         (order (sch-lpc-order c))
         (cb1 (icdf ec (+ (if wb silk-nlsf-cb1-icdf-wb silk-nlsf-cb1-icdf-nb-mb) (* 32 (ash (sch-signal-type c) -1)))))
         (sel (+ (if wb silk-nlsf-cb2-select-wb silk-nlsf-cb2-select-nb-mb) (floor (* cb1 order) 2)))
         (cb2 (if wb silk-nlsf-cb2-icdf-wb silk-nlsf-cb2-icdf-nb-mb))
         (idx (sch-nlsf-indices c)))
    (setf (aref idx 0) cb1)
    (dotimes (i order)
      (let* ((entry (aref *silk-u8* (+ sel (ash i -1))))
             (ec-ix (* (logand (ash entry (if (logbitp 0 i) -5 -1)) 7) (+ (* 2 nlsf-max-amplitude) 1)))
             (ix (icdf ec (+ cb2 ec-ix))))
        (cond ((= ix 0) (setq ix (- ix (icdf ec silk-nlsf-ext-icdf))))
              ((= ix (* 2 nlsf-max-amplitude)) (setq ix (+ ix (icdf ec silk-nlsf-ext-icdf)))))
        (setf (aref idx (+ i 1)) (- ix nlsf-max-amplitude)))))
  ;; 4.2.7.5.5: the interpolation weight, of a 20 ms frame only
  (setf (sch-nlsf-interp-coef-q2 c) (if (= (sch-nb-subfr c) 4) (icdf ec silk-nlsf-interpolation-factor-icdf) 4))
  ;; 4.2.7.6: a voiced frame's pitch lag (absolute, or against the frame before), contour and LTP filters
  (when (= (sch-signal-type c) type-voiced)
    (let ((absolute 1))
      (declare (type (unsigned-byte 1) absolute))
      (when (and (= cond code-conditionally) (= (sch-ec-prev-signal-type c) type-voiced))
        (let ((delta (icdf ec silk-pitch-delta-icdf)))
          (when (> delta 0)
            (setf (sch-lag-index c) (+ (sch-ec-prev-lag-index c) (- delta 9)))
            (setq absolute 0))))
      (when (= absolute 1)
        (setf (sch-lag-index c) (+ (* (icdf ec silk-pitch-lag-icdf) (ash (sch-fs-khz c) -1))
                                   (icdf ec (sch-pitch-lag-low-bits-icdf c))))))
    (setf (sch-ec-prev-lag-index c) (sch-lag-index c)
          (sch-contour-index c) (icdf ec (sch-pitch-contour-icdf c))
          (sch-per-index c) (icdf ec silk-ltp-per-index-icdf))
    (let ((tab (case (sch-per-index c) (0 silk-ltp-gain-icdf-0) (1 silk-ltp-gain-icdf-1) (t silk-ltp-gain-icdf-2))))
      (dotimes (k (sch-nb-subfr c)) (setf (aref (sch-ltp-index c) k) (icdf ec tab))))
    ;; 4.2.7.6.3: the LTP scaling, of a frame coded independently only
    (setf (sch-ltp-scale-index c) (if (= cond code-independently) (icdf ec silk-ltpscale-icdf) 0)))
  (setf (sch-ec-prev-signal-type c) (sch-signal-type c))
  ;; 4.2.7.7: the seed
  (setf (sch-seed c) (icdf ec silk-uniform4-icdf)))

;;; ---- the SILK layer (4.2.1 to 4.2.6) ------------------------------------------------------

(defun silk-header (s ec channels)
  "4.2.3 to 4.2.5: the VAD and LBRR flags of the Opus frame, then its LBRR frames, parsed and dropped"
  (declare (type silk s) (type ec ec) (type (integer 1 2) channels))
  (dotimes (n channels)
    (let ((c (silk-chan s n)))
      (dotimes (i (sch-frames-per-packet c)) (setf (aref (sch-vad-flags c) i) (ec-dec-bit-logp ec 1)))
      (setf (sch-lbrr-flag c) (ec-dec-bit-logp ec 1))))
  (dotimes (n channels)
    (let ((c (silk-chan s n)))
      (dotimes (i 3) (setf (aref (sch-lbrr-flags c) i) 0))
      (when (= (sch-lbrr-flag c) 1)
        (if (= (sch-frames-per-packet c) 1)
            (setf (aref (sch-lbrr-flags c) 0) 1)
            (let ((sym (+ (icdf ec (if (= (sch-frames-per-packet c) 2) silk-lbrr-flags-2-icdf silk-lbrr-flags-3-icdf))
                          1)))
              (dotimes (i (sch-frames-per-packet c)) (setf (aref (sch-lbrr-flags c) i) (ldb (byte 1 i) sym))))))))
  (dotimes (i (sch-frames-per-packet (silk-ch0 s)))
    (dotimes (n channels)
      (let ((c (silk-chan s n)))
        (when (= (aref (sch-lbrr-flags c) i) 1)
          (when (and (= channels 2) (= n 0))
            (silk-stereo-pred ec (silk-ms-pred-q13 s))
            (when (= (aref (sch-lbrr-flags (silk-ch1 s)) i) 0)
              (setf (silk-decode-only-middle s) (icdf ec silk-stereo-only-code-mid-icdf))))
          (silk-decode-indices c ec i 1
                               (if (and (> i 0) (= (aref (sch-lbrr-flags c) (- i 1)) 1))
                                   code-conditionally
                                   code-independently))
          (silk-decode-pulses c ec))))))

(defun silk-read-frame (s ec first channels-api channels payload-ms fs-khz)
  "one call of silk_Decode, its symbols: the header when FIRST (the Opus frame's first call), then one SILK frame
   of each channel (into the channels' indices and pulses), for a PAYLOAD-MS ms Opus frame of CHANNELS at
   FS-KHZ, for CHANNELS-API output channels"
  (declare (type silk s) (type ec ec) (type (unsigned-byte 1) first) (type (integer 1 2) channels-api channels)
           (type (integer 10 60) payload-ms) (type (integer 8 16) fs-khz))
  (when (= first 1)
    (dotimes (n channels) (setf (sch-frames-decoded (silk-chan s n)) 0)))
  ;; a mono stream that turns stereo: the side channel starts cleared
  (when (> channels (silk-channels-internal s)) (silk-ch-init (silk-ch1 s)))
  (when (= (sch-frames-decoded (silk-ch0 s)) 0)
    (dotimes (n channels)
      (let ((c (silk-chan s n)))
        (setf (sch-frames-per-packet c) (case payload-ms (40 2) (60 3) (t 1))
              (sch-nb-subfr c) (if (= payload-ms 10) 2 4))
        (silk-set-fs c fs-khz))))
  (setf (silk-channels-api s) channels-api (silk-channels-internal s) channels)
  (when (= (sch-frames-decoded (silk-ch0 s)) 0)
    (setf (silk-decode-only-middle s) 0)
    (silk-header s ec channels))
  ;; 4.2.7.1 and 4.2.7.2: the stereo prediction and the mid-only flag of this frame
  (let ((frame (sch-frames-decoded (silk-ch0 s))))
    (if (= channels 2)
        (progn (silk-stereo-pred ec (silk-ms-pred-q13 s))
               (setf (silk-decode-only-middle s)
                     (if (= (aref (sch-vad-flags (silk-ch1 s)) frame) 0)
                         (icdf ec silk-stereo-only-code-mid-icdf)
                         0)))
        (setf (silk-decode-only-middle s) 0))
    ;; RFC 8251 section 3: a side channel that returns after mid-only frames starts from a reset state
    (when (and (= channels 2) (= (silk-decode-only-middle s) 0) (= (silk-prev-decode-only-middle s) 1))
      (silk-ch-reset-frame (silk-ch1 s)))
    (dotimes (n channels)
      (let ((c (silk-chan s n)))
        (when (or (= n 0) (= (silk-decode-only-middle s) 0))
          ;; FrameIndex: the reference counts the mid channel's frame before the side's, so both see FRAME
          (let ((index frame))
            (silk-decode-indices c ec frame 0
                                 (cond ((<= index 0) code-independently)
                                       ((and (> n 0) (= (silk-prev-decode-only-middle s) 1))
                                        code-independently-no-ltp-scaling)
                                       (t code-conditionally)))
            (silk-decode-pulses c ec)
            (setf (sch-prev-signal-type c) (sch-signal-type c) (sch-first-frame-after-reset c) 0)))
        (setf (sch-frames-decoded c) (+ (sch-frames-decoded c) 1)))))
  (setf (silk-prev-decode-only-middle s) (silk-decode-only-middle s)))
