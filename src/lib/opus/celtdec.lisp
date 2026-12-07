;;;; celtdec.lisp - the CELT decoder's state and the order of a CELT frame's symbols ([RFC6716] 4.3).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; CELT codes a frame of 2.5, 5, 10 or 20 ms (120 << LM samples at 48
;;;; kHz) as the energy of each of 21 bands and the normalized shape of
;;;; each band. Table 56 gives the order of the symbols of a frame:
;;;;
;;;; - silence (4.3: a frame with no more bits, or the flag with a
;;;;   probability of 2^-15), and the post-filter's period, gain and tapset
;;;;   (4.3.7.1);
;;;; - the transient flag and the intra flag (4.3.1);
;;;; - the coarse energy (4.3.2.1, celtnrg.lisp);
;;;; - the TF changes (4.3.4.5) and the spreading (4.3.4.3);
;;;; - the band boosts (dynalloc) and the allocation trim, then the
;;;;   allocation with its skip, intensity and dual stereo symbols (4.3.3,
;;;;   celtalo.lisp);
;;;; - the fine energy (4.3.2.2), the shapes of the bands (4.3.4,
;;;;   celtpvq.lisp), the anti-collapse flag (4.3.5) and the last fine
;;;;   energy bits (4.3.2.2).
;;;;
;;;; The decoder keeps the energies of the frame before and their history
;;;; (oldBandE, oldLogE, oldLogE2, backgroundLogE), the post-filter of the
;;;; frame before, and the samples that the synthesis keeps (celtsyn.lisp).
;;;; The shapes of the bands become vectors (celtpvq.lisp), and the vectors
;;;; become the samples of the frame (4.3.5 to 4.3.7, celtsyn.lisp).
;;;;
;;;; The reference is celt_decode_with_ec, tf_decode, init_caps,
;;;; opus_custom_decoder_init and OPUS_RESET_STATE of celt/celt.c in
;;;; Appendix A, for the one mode of Opus (48 kHz, frames of 960 samples,
;;;; static_modes_fixed.h). The tables are in gen/celttab.lisp.

(in-package :lib.opus)

(defconstant opus-e-internal-error -3)

;;; the mode of 48 kHz (static_modes_fixed.h, mode48000_960_120)
(defconstant celt-nb-ebands 21)
(defconstant celt-max-lm 3)
(defconstant celt-short-mdct-size 120)
(defconstant celt-nb-alloc-vectors 11)
(defconstant celt-max-n 176)             ; the widest band: 22 bins of 2.5 ms, << 3

;;; the spreading (bands.h) and the allocation (rate.h)
(defconstant spread-none 0)
(defconstant spread-light 1)
(defconstant spread-normal 2)
(defconstant spread-aggressive 3)
(defconstant max-fine-bits 8)
(defconstant fine-offset 21)
(defconstant qtheta-offset 4)
(defconstant qtheta-offset-twophase 16)
(defconstant log-max-pseudo 6)
(defconstant alloc-steps 6)

(defmacro ebands (i)
  "eBands[I]: the first bin of band I in a frame of 2.5 ms"
  `(aref *celt-s16* (+ celt-eband5ms ,i)))

(defmacro celt-icdf (ec off ftb)
  "a symbol of the table at OFF of *CELT-U8*, of a total 2^FTB"
  `(ec-dec-icdf ,ec *celt-u8* ,off ,ftb))

(defstruct (celt (:conc-name cl-))
  (channels 1 :type (integer 1 2))              ; the output channels
  (stream-channels 1 :type (integer 1 2))       ; the channels coded in the frame
  (downsample 1 :type (integer 1 6))            ; 48 kHz / the output rate
  (start 0 :type (integer 0 21))                ; the first band coded: 17 in a hybrid frame
  (end 21 :type (integer 0 21))                 ; the band after the last coded, from the bandwidth
  ;; from here, OPUS_RESET_STATE clears the state
  (rng 0 :type (unsigned-byte 32))              ; the final range of the last frame
  (error 0 :type (unsigned-byte 1))
  (pf-period 0 :type (signed-byte 32))          ; the post-filter of the frame before and of the one before it
  (pf-period-old 0 :type (signed-byte 32))
  (pf-gain 0 :type (signed-byte 16))
  (pf-gain-old 0 :type (signed-byte 16))
  (pf-tapset 0 :type (integer 0 2))
  (pf-tapset-old 0 :type (integer 0 2))
  ;; the concealment (celtplc.lisp): the frames concealed since the last decoded one, the pitch found, and the LPC
  ;; filter of each channel (24 taps), then the 4 taps of the pitch search's whitening
  (loss-count 0 :type (signed-byte 32))
  (last-pitch-index 0 :type (signed-byte 32))
  (lpc (make-array 52 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (52)))
  ;; the log energies (Q10) of each band of each channel, and their history
  (old-band-e (make-array 42 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (42)))
  (old-log-e (make-array 42 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (42)))
  (old-log-e2 (make-array 42 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (42)))
  (background-log-e (make-array 42 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (42)))
  ;; the frame being decoded
  (lm 0 :type (integer 0 3))
  (silence 0 :type (unsigned-byte 1))
  (pf-pitch 0 :type (signed-byte 32))
  (pf-gain-new 0 :type (signed-byte 16))
  (pf-tapset-new 0 :type (integer 0 2))
  (transient 0 :type (unsigned-byte 1))
  (intra 0 :type (unsigned-byte 1))
  (spread 0 :type (integer 0 3))
  (alloc-trim 5 :type (integer 0 10))
  (intensity 0 :type (integer 0 21))
  (dual-stereo 0 :type (unsigned-byte 1))
  (coded-bands 0 :type (integer 0 21))
  (balance 0 :type (signed-byte 32))
  (anti-collapse-on 0 :type (unsigned-byte 1))
  (remaining-bits 0 :type (signed-byte 32))     ; quant_all_bands' remaining_bits, in eighths of a bit
  ;; per band: the TF change, the cap, the boost, the bits of the shape, the fine energy bits and their priority
  (tf-res (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (cap (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (offsets (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (pulses (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (fine-quant (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (fine-priority (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  ;; the work of the allocation (compute_allocation)
  (bits1 (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (bits2 (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (thresh (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  (trim-offset (make-array 21 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (21)))
  ;; the pulses of one PVQ codeword, and a row of U(N,K) (cwrs.c)
  (iy (make-array 176 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (176)))
  (u (make-array 130 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (130)))
  ;; the two best lags of the pitch search (celtplc.lisp)
  (pitch-best (make-array 2 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (2)))
  ;; the synthesis (celtpvq.lisp, celtsyn.lisp): the normalized vectors and their work, the collapse mask of
  ;; each band of each channel, the amplitudes of the bands, the bins of each channel (Q12)
  (nrm (make-array 3872 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (3872)))
  (collapse (make-array 42 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (42)))
  (band-e (make-array 42 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (42)))
  (freq (make-array 1920 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (1920)))
  ;; the work of the inverse MDCT: its output with the overlap, and the FFT's complex values (re, im)
  (imdct-x (make-array 1080 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (1080)))
  (fft-f (make-array 960 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (960)))
  (fft-f2 (make-array 960 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (960)))
  ;; kept from frame to frame: 2048 samples of each channel and the overlap after them (decode_mem), and the
  ;; de-emphasis memory
  (decode-mem (make-array 4336 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (4336)))
  (preemph-mem (make-array 2 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (2))))

(defun celt-reset (cl)
  "OPUS_RESET_STATE: the state after the rate and the bands cleared; the history energies at -28 dB"
  (declare (type celt cl))
  (setf (cl-rng cl) 0 (cl-error cl) 0
        (cl-pf-period cl) 0 (cl-pf-period-old cl) 0 (cl-pf-gain cl) 0 (cl-pf-gain-old cl) 0
        (cl-pf-tapset cl) 0 (cl-pf-tapset-old cl) 0 (cl-loss-count cl) 0 (cl-last-pitch-index cl) 0)
  (dotimes (i 52) (setf (aref (cl-lpc cl) i) 0))
  (dotimes (i 42)
    (setf (aref (cl-old-band-e cl) i) 0 (aref (cl-background-log-e cl) i) 0
          (aref (cl-old-log-e cl) i) (* -28 1024) (aref (cl-old-log-e2 cl) i) (* -28 1024)))
  (dotimes (i 4336) (setf (aref (cl-decode-mem cl) i) 0))
  (setf (aref (cl-preemph-mem cl) 0) 0 (aref (cl-preemph-mem cl) 1) 0))

(defun celt-init (cl rate channels)
  "celt_decoder_init: CL for the output RATE (8, 12, 16, 24 or 48 kHz) and CHANNELS, all bands, then reset"
  (declare (type celt cl) (type (unsigned-byte 32) rate) (type (integer 1 2) channels))
  (setf (cl-channels cl) channels (cl-stream-channels cl) channels
        (cl-downsample cl) (case rate (48000 1) (24000 2) (16000 3) (12000 4) (t 6))
        (cl-start cl) 0 (cl-end cl) celt-nb-ebands)
  (celt-reset cl))

(defun celt-tf-decode (cl ec start end lm)
  "4.3.4.5 tf_decode: the TF change of each band, as tf_select_table gives it, into TF-RES"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (integer 0 3) lm))
  (let* ((transient (cl-transient cl)) (res (cl-tf-res cl))
         (budget (* 8 (ec-storage ec))) (tell (ec-tell ec))
         (logp (if (= transient 1) 2 4))
         (rsv (if (and (> lm 0) (<= (+ tell logp 1) budget)) 1 0))
         (changed 0) (curr 0) (sel 0))
    (declare (type (signed-byte 32) budget tell) (type (integer 0 5) logp) (type bit rsv changed curr sel))
    (setq budget (- budget rsv))
    (loop for i from start below end do
      (when (<= (+ tell logp) budget)
        (setq curr (logxor curr (ec-dec-bit-logp ec logp)) tell (ec-tell ec) changed (logior changed curr)))
      (setf (aref res i) curr)
      (setq logp (if (= transient 1) 4 5)))
    (let ((row (+ celt-tf-select-table (* 8 lm) (* 4 transient))))
      (when (and (= rsv 1) (/= (aref *celt-s8* (+ row changed)) (aref *celt-s8* (+ row 2 changed))))
        (setq sel (ec-dec-bit-logp ec 1)))
      (loop for i from start below end do
        (setf (aref res i) (aref *celt-s8* (+ row (* 2 sel) (aref res i))))))))

(defun celt-init-caps (cl lm c)
  "init_caps: the most bits that each band can use (cache_caps50), into CAP"
  (declare (type celt cl) (type (integer 0 3) lm) (type (integer 1 2) c))
  (dotimes (i celt-nb-ebands)
    (let ((n (ash (- (ebands (+ i 1)) (ebands i)) lm)))
      (setf (aref (cl-cap cl) i)
            (ash (* (+ (aref *celt-u8* (+ celt-cache-caps50 (* celt-nb-ebands (+ (* 2 lm) c -1)) i)) 64) c n) -2)))))

(defun celt-decode-frame (cl ec len frame-size pcm at)
  "celt_decode_with_ec: the CELT frame of LEN bytes that EC reads, FRAME-SIZE samples at the output rate, into
   PCM from AT, interleaved -> FRAME-SIZE, or an error"
  (declare (type celt cl) (type ec ec) (type (unsigned-byte 32) len frame-size)
           (type (simple-array (signed-byte 16) (2880)) pcm) (type (signed-byte 32) at))
  (let* ((c (cl-stream-channels cl)) (start (cl-start cl)) (end (cl-end cl))
         (n (* frame-size (cl-downsample cl))) (lm -1) (old (cl-old-band-e cl)))
    (declare (type (signed-byte 32) lm))
    (dotimes (l (+ celt-max-lm 1))
      (when (and (< lm 0) (= (ash celt-short-mdct-size l) n)) (setq lm l)))
    (when (or (< lm 0) (> len 1275)) (return-from celt-decode-frame opus-e-bad-arg))
    (setf (cl-lm cl) lm)
    (celt-clear-x cl c n start end (ash 1 lm))
    ;; a mono frame predicts from the louder channel of the frame before
    (when (= c 1)
      (dotimes (i celt-nb-ebands)
        (setf (aref old i) (max (aref old i) (aref old (+ celt-nb-ebands i))))))
    (let* ((total-bits (* 8 len)) (tell (ec-tell ec))
           (silence (cond ((>= tell total-bits) 1) ((= tell 1) (ec-dec-bit-logp ec 15)) (t 0))))
      (declare (type (signed-byte 32) total-bits tell))
      (setf (cl-silence cl) silence)
      (when (= silence 1)
        ;; as if every bit were read
        (setf (ec-nbits-total ec) (+ (ec-nbits-total ec) (- total-bits (ec-tell ec))))
        (setq tell total-bits))
      ;; 4.3.7.1: the post-filter
      (setf (cl-pf-pitch cl) 0 (cl-pf-gain-new cl) 0 (cl-pf-tapset-new cl) 0)
      (when (and (= start 0) (<= (+ tell 16) total-bits))
        (when (= (ec-dec-bit-logp ec 1) 1)
          (let* ((octave (ec-dec-uint ec 6))
                 (pitch (- (+ (ash 16 octave) (ec-dec-bits ec (+ 4 octave))) 1))
                 (qg (ec-dec-bits ec 3)))
            (setf (cl-pf-pitch cl) pitch)
            (when (<= (+ (ec-tell ec) 2) total-bits)
              (setf (cl-pf-tapset-new cl) (celt-icdf ec celt-tapset-icdf 2)))
            (setf (cl-pf-gain-new cl) (* 3072 (+ qg 1)))))   ; QCONST16(.09375, 15)
        (setq tell (ec-tell ec)))
      ;; 4.3.1: the transient and intra flags
      (setf (cl-transient cl) 0)
      (when (and (> lm 0) (<= (+ tell 3) total-bits))
        (setf (cl-transient cl) (ec-dec-bit-logp ec 3))
        (setq tell (ec-tell ec)))
      (setf (cl-intra cl) (if (<= (+ tell 3) total-bits) (ec-dec-bit-logp ec 3) 0))
      (celt-unquant-coarse-energy cl ec start end c lm)
      (celt-tf-decode cl ec start end lm)
      (setq tell (ec-tell ec))
      (setf (cl-spread cl) (if (<= (+ tell 4) total-bits) (celt-icdf ec celt-spread-icdf 5) spread-normal))
      (celt-init-caps cl lm c)
      ;; 4.3.3: the boosts of the bands, in eighths of a bit
      (let ((dynalloc-logp 6) (total8 (ash total-bits bitres)) (tell8 (ec-tell-frac ec)))
        (declare (type (signed-byte 32) dynalloc-logp total8 tell8))
        (loop for i from start below end do
          (let* ((width (ash (* c (- (ebands (+ i 1)) (ebands i))) lm))
                 (quanta (min (ash width bitres) (max (ash 6 bitres) width)))
                 (loop-logp dynalloc-logp) (boost 0))
            (declare (type (signed-byte 32) width quanta loop-logp boost))
            (loop while (and (< (+ tell8 (ash loop-logp bitres)) total8) (< boost (aref (cl-cap cl) i))) do
              (let ((flag (ec-dec-bit-logp ec loop-logp)))
                (setq tell8 (ec-tell-frac ec))
                (when (= flag 0) (return))
                (setq boost (+ boost quanta) total8 (- total8 quanta) loop-logp 1)))
            (setf (aref (cl-offsets cl) i) boost)
            (when (> boost 0) (setq dynalloc-logp (max 2 (- dynalloc-logp 1))))))
        (setf (cl-alloc-trim cl) (if (<= (+ tell8 (ash 6 bitres)) total8) (celt-icdf ec celt-trim-icdf 7) 5)))
      ;; the bits left for the allocation, less the anti-collapse bit of a transient frame
      (let* ((bits (- (ash total-bits bitres) (ec-tell-frac ec) 1))
             (rsv (if (and (= (cl-transient cl) 1) (>= lm 2) (>= bits (ash (+ lm 2) bitres))) (ash 1 bitres) 0)))
        (declare (type (signed-byte 32) bits rsv))
        (setf (cl-coded-bands cl) (celt-compute-allocation cl ec start end (- bits rsv) c lm))
        (celt-unquant-fine-energy cl ec start end c)
        (celt-quant-all-bands cl ec start end c lm (- (ash total-bits bitres) rsv))
        (setf (cl-anti-collapse-on cl) (if (> rsv 0) (ec-dec-bits ec 1) 0)))
      (celt-unquant-energy-finalise cl ec start end (- total-bits (ec-tell ec)) c)
      ;; 4.3.5 to 4.3.7.1: the samples of the frame (celtsyn.lisp)
      (celt-synthesis cl c lm n)
      ;; the post-filter of this frame becomes that of the frame before
      (setf (cl-pf-period-old cl) (cl-pf-period cl) (cl-pf-gain-old cl) (cl-pf-gain cl)
            (cl-pf-tapset-old cl) (cl-pf-tapset cl)
            (cl-pf-period cl) (cl-pf-pitch cl) (cl-pf-gain cl) (cl-pf-gain-new cl)
            (cl-pf-tapset cl) (cl-pf-tapset-new cl))
      (when (/= lm 0)
        (setf (cl-pf-period-old cl) (cl-pf-period cl) (cl-pf-gain-old cl) (cl-pf-gain cl)
              (cl-pf-tapset-old cl) (cl-pf-tapset cl)))
      ;; the energy history
      (when (= c 1)
        (dotimes (i celt-nb-ebands) (setf (aref old (+ celt-nb-ebands i)) (aref old i))))
      (let ((log-e (cl-old-log-e cl)) (log-e2 (cl-old-log-e2 cl)) (bg (cl-background-log-e cl)))
        (if (= (cl-transient cl) 0)
            (dotimes (i 42)
              (setf (aref log-e2 i) (aref log-e i) (aref log-e i) (aref old i)
                    (aref bg i) (min (+ (aref bg i) (* (ash 1 lm) 1)) (aref old i))))   ; M*QCONST16(0.001, 10)
            (dotimes (i 42) (setf (aref log-e i) (min (aref log-e i) (aref old i)))))
        (dotimes (ch 2)
          (dotimes (i celt-nb-ebands)
            (when (or (< i start) (>= i end))
              (let ((k (+ (* ch celt-nb-ebands) i)))
                (setf (aref old k) 0 (aref log-e k) (* -28 1024) (aref log-e2 k) (* -28 1024)))))))
      (setf (cl-rng cl) (ec-rng ec) (cl-loss-count cl) 0)
      ;; 4.3.7.2: the de-emphasis, to the output rate
      (celt-deemphasis cl n (cl-channels cl) pcm at)
      (when (= (ec-error ec) 1) (setf (cl-error cl) 1))
      (if (> (ec-tell ec) total-bits) opus-e-internal-error frame-size))))
