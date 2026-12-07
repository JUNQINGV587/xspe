;;;; silkplc.lisp - the concealment of a SILK frame and the comfort noise ([RFC6716] 4.4).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The decoder conceals a SILK frame only for a change from SILK or hybrid
;;;; to CELT-only that has no redundant frame (4.5.2): the frame before is
;;;; extended by 10 ms, and opusdec.lisp fades its first 5 ms into the CELT
;;;; frame. A lost packet is still refused (README.md).
;;;;
;;;; Each good frame keeps what a concealment needs (silk_PLC_update): the
;;;; LPC filter of its second half, its strongest LTP filter as one tap at
;;;; its pitch lag, its LTP scaling and the gains of its last two
;;;; subframes. The concealed frame (silk_PLC_conceal) is the LTP synthesis
;;;; of the whitened past output at the pitch lag, plus a random part of
;;;; the last excitation, both attenuated in each subframe, then the LPC
;;;; synthesis with the filter expanded. The comfort noise (silk_CNG) keeps
;;;; a smoothed NLSF vector, a gain and 20 ms of excitation from the frames
;;;; with no voice activity, and adds its noise to a concealed frame. The
;;;; first good frame after a concealed one is faded in, when its energy is
;;;; higher (silk_PLC_glue_frames).
;;;;
;;;; The reference is silk/PLC.c, silk/CNG.c, silk_sum_sqr_shift
;;;; (silk/fixed/sum_sqr_shift_FIX.c) and silk_bwexpander (bwexpander.c)
;;;; of Appendix A.

(in-package :lib.opus)

;;; where silk-plc-conceal puts the scaled excitation of the last two subframes: the PCM work's resampled frame,
;;; free until the frame is resampled
(defconstant pcm-plc-exc pcm-out2)

(defun silk-sum-sqr-shift (w x at len)
  "silk_sum_sqr_shift: the energy of the LEN samples of X from AT, shifted right so that two leading bits are 0,
   into SW-NRG, and the shift into SW-NRG-SHIFT"
  (declare (type silk-work w) (type (simple-array (signed-byte 16) (1980)) x) (type (unsigned-byte 16) at len))
  (let ((nrg 0) (shft 0) (i 0) (l (- len 1)))
    (declare (type s32 nrg) (type (integer 0 62) shft) (type (signed-byte 32) i l))
    ;; the reference leaves this loop before its increment, so the next loop adds the same pair again
    (loop
      (unless (< i l) (return))
      (setq nrg (sext 32 (+ nrg (* (aref x (+ at i)) (aref x (+ at i))))))
      (setq nrg (sext 32 (+ nrg (* (aref x (+ at i 1)) (aref x (+ at i 1))))))
      (when (< nrg 0)
        (setq nrg (ash (wrap 32 nrg) -2) shft 2)
        (return))
      (setq i (+ i 2)))
    (loop
      (unless (< i l) (return))
      (let ((tmp (sext 32 (+ (* (aref x (+ at i)) (aref x (+ at i))) (* (aref x (+ at i 1)) (aref x (+ at i 1)))))))
        (declare (type s32 tmp))
        (setq nrg (sext 32 (+ (wrap 32 nrg) (ash (wrap 32 tmp) (- shft)))))
        (when (< nrg 0)
          (setq nrg (ash (wrap 32 nrg) -2) shft (+ shft 2))))
      (setq i (+ i 2)))
    (when (= i l)
      (setq nrg (sext 32 (+ (wrap 32 nrg) (ash (* (aref x (+ at i)) (aref x (+ at i))) (- shft))))))
    (when (/= 0 (logand (wrap 32 nrg) #xC0000000))
      (setq nrg (ash (wrap 32 nrg) -2) shft (+ shft 2)))
    (setf (sw-nrg w) nrg (sw-nrg-shift w) shft)))

(defun silk-bwexpander (ar d chirp-q16)
  "silk_bwexpander: the D coefficients (Q12) of AR times the powers of the chirp CHIRP-Q16, rounded"
  (declare (type (simple-array (signed-byte 16) (32)) ar) (type (integer 10 16) d) (type (signed-byte 32) chirp-q16))
  (let ((chirp chirp-q16) (minus-one (- chirp-q16 65536)))
    (declare (type (signed-byte 32) chirp minus-one))
    (dotimes (i (- d 1))
      (setf (aref ar i) (fit s16 (rshift-round (fit s32 (* chirp (aref ar i))) 16)))
      (setq chirp (+ chirp (rshift-round (fit s32 (* chirp minus-one)) 16))))
    (setf (aref ar (- d 1)) (fit s16 (rshift-round (fit s32 (* chirp (aref ar (- d 1)))) 16)))))

;;; ---- the state kept from the good frames ----------------------------------------------------

(defun silk-plc-reset (c)
  "silk_PLC_Reset: the concealment's state for a new rate"
  (declare (type silk-ch c))
  (setf (sch-plc-pitch-l-q8 c) (ash (sch-frame-length c) 7)
        (aref (sch-plc-prev-gain-q16 c) 0) 65536 (aref (sch-plc-prev-gain-q16 c) 1) 65536
        (sch-plc-subfr-length c) 20 (sch-plc-nb-subfr c) 2))

(defun silk-plc-update (c)
  "silk_PLC_update: what the concealment needs of the good frame just decoded"
  (declare (type silk-ch c))
  (let ((nb (sch-nb-subfr c)) (sl (sch-subfr-length c)) (b (sch-plc-ltp-coef-q14 c)) (ltp-gain 0))
    (declare (type (signed-byte 32) ltp-gain))
    (setf (sch-prev-signal-type c) (sch-signal-type c))
    (if (= (sch-signal-type c) type-voiced)
        (progn
          ;; the subframe with the strongest LTP filter, from the last, within one pitch lag of the end; the
          ;; reference copies its filter and then clears it, so that only its gain and lag stay
          (let ((j 0))
            (declare (type (signed-byte 32) j))
            (loop
              (unless (and (< (* j sl) (aref (sch-pitch-l c) (- nb 1))) (/= j nb)) (return))
              (let ((tmp 0))
                (declare (type (signed-byte 32) tmp))
                (dotimes (i ltp-order)
                  (setq tmp (+ tmp (aref (sch-ltp-coef-q14 c) (+ (* (- nb 1 j) ltp-order) i)))))
                (when (> tmp ltp-gain)
                  (setq ltp-gain tmp)
                  (setf (sch-plc-pitch-l-q8 c) (fit s32 (ash (aref (sch-pitch-l c) (- nb 1 j)) 8)))))
              (setq j (+ j 1))))
          (dotimes (i ltp-order) (setf (aref b i) 0))
          (setf (aref b 2) (fit s16 ltp-gain))
          ;; the gain held between V_PITCH_GAIN_START_MIN_Q14 and V_PITCH_GAIN_START_MAX_Q14 (SMULBB takes the
          ;; low 16 bits of the scale)
          (cond ((< ltp-gain 11469)
                 (let ((scale (truncate (ash 11469 10) (max ltp-gain 1))))
                   (dotimes (i ltp-order)
                     (setf (aref b i) (fit s16 (ash (smulbb (aref b i) (sext 16 scale)) -10))))))
                ((> ltp-gain 15565)
                 (let ((scale (truncate (ash 15565 14) (max ltp-gain 1))))
                   (dotimes (i ltp-order)
                     (setf (aref b i) (fit s16 (ash (smulbb (aref b i) (sext 16 scale)) -14))))))))
        (progn
          (setf (sch-plc-pitch-l-q8 c) (ash (smulbb (sch-fs-khz c) 18) 8))
          (dotimes (i ltp-order) (setf (aref b i) 0))))
    (dotimes (i (sch-lpc-order c))
      (setf (aref (sch-plc-prev-lpc-q12 c) i) (aref (sch-pred-coef-q12 c) (+ 16 i))))
    (setf (sch-plc-prev-ltp-scale-q14 c) (fit s16 (sch-ltp-scale-q14 c))
          (aref (sch-plc-prev-gain-q16 c) 0) (aref (sch-gains-q16 c) (- nb 2))
          (aref (sch-plc-prev-gain-q16 c) 1) (aref (sch-gains-q16 c) (- nb 1))
          (sch-plc-subfr-length c) sl (sch-plc-nb-subfr c) nb)))

;;; ---- the concealed frame ---------------------------------------------------------------------

(defun silk-plc-conceal (c w pcm xq)
  "silk_PLC_conceal: the channel C's frame extended from the frames before, into PCM at XQ"
  (declare (type silk-ch c) (type silk-work w) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) xq))
  (let* ((nb (sch-plc-nb-subfr c)) (sl (sch-plc-subfr-length c)) (exc (sch-exc-q14 c))
         (pg0 (ash (aref (sch-plc-prev-gain-q16 c) 0) -6)) (pg1 (ash (aref (sch-plc-prev-gain-q16 c) 1) -6))
         (b (sch-plc-ltp-coef-q14 c)) (lpc (sch-plc-prev-lpc-q12 c)) (a (sw-plc-a w))
         (order (sch-lpc-order c)) (ltp-mem (sch-ltp-mem-length c)) (loss (min 1 (sch-loss-cnt c)))
         (sltp (sw-sltp w)) (sltp-q14 (sw-sltp-q15 w)) (rand-at 0) (rand-scale (sch-plc-rand-scale-q14 c))
         (harm-gain (if (= loss 0) 32440 31130))
         (rand-gain (if (= (sch-prev-signal-type c) type-voiced)
                        (if (= loss 0) 31130 26214)
                        (if (= loss 0) 32440 29491))))
    (declare (type s32 pg0 pg1) (type (signed-byte 32) rand-at rand-gain) (type s16 rand-scale harm-gain))
    (when (= (sch-first-frame-after-reset c) 1)
      (dotimes (i 16) (setf (aref lpc i) 0)))
    ;; the excitation of the last two subframes at their gains; the random part comes from the weaker one's end
    (dotimes (k 2)
      (dotimes (i sl)
        (setf (aref pcm (+ pcm-plc-exc (* k sl) i))
              (sat16 (ash (smulww (aref exc (+ i (* (+ k nb -2) sl))) (if (= k 0) pg0 pg1)) -8)))))
    (silk-sum-sqr-shift w pcm pcm-plc-exc sl)
    (let ((e1 (sw-nrg w)) (s1 (sw-nrg-shift w)))
      (silk-sum-sqr-shift w pcm (+ pcm-plc-exc sl) sl)
      (setq rand-at (if (< (ash e1 (- (sw-nrg-shift w))) (ash (sw-nrg w) (- s1)))
                        (max 0 (- (* (- nb 1) sl) 128))       ; RAND_BUF_SIZE
                        (max 0 (- (* nb sl) 128)))))
    ;; BWE_COEF 0.99 in Q16
    (silk-bwexpander lpc order 64881)
    (dotimes (i order) (setf (aref a i) (aref lpc i)))
    (when (= (sch-loss-cnt c) 0)
      (setq rand-scale 16384)
      (if (= (sch-prev-signal-type c) type-voiced)
          (progn
            (dotimes (i ltp-order) (setq rand-scale (fit s16 (- rand-scale (aref b i)))))
            (setq rand-scale (max 3277 rand-scale))
            (setq rand-scale (fit s16 (ash (smulbb rand-scale (sch-plc-prev-ltp-scale-q14 c)) -14))))
          ;; the noise of an unvoiced frame lower for a filter of a high prediction gain
          (let ((down (min (ash (ash 1 30) -3) (silk-lpc-inverse-pred-gain lpc 0 order w))))
            (declare (type s32 down))
            (setq down (ash (max (ash (ash 1 30) -8) down) 3))
            (setq rand-gain (ash (smulwb down rand-gain) -14)))))
    (let* ((seed (sch-plc-rand-seed c)) (lag (rshift-round (sch-plc-pitch-l-q8 c) 8)) (at ltp-mem)
           (idx (- ltp-mem lag order 2))
           (inv-gain (min (silk-inverse32-varq (aref (sch-plc-prev-gain-q16 c) 1) 46) (ash #x7FFFFFFF -1))))
      (declare (type s32 seed inv-gain) (type (signed-byte 32) lag at idx))
      ;; the past output whitened (SLTP holds sLTP from IDX), then at the inverse of the gain
      (silk-lpc-analysis-filter sltp (sch-out-buf c) idx a 0 (- ltp-mem idx) order)
      (loop for i from (+ idx order) below ltp-mem do
        (setf (aref sltp-q14 i) (smulwb inv-gain (aref sltp (- i idx)))))
      ;; the LTP synthesis with the random part, attenuated after each subframe, the lag drifting up
      (dotimes (k (sch-nb-subfr c))
        (let ((p (+ (- at lag) 2)))
          (declare (type (signed-byte 32) p))
          (dotimes (i (sch-subfr-length c))
            (let ((pred 2))
              (declare (type s32 pred))
              (dotimes (j ltp-order) (setq pred (smlawb pred (aref sltp-q14 (- p j)) (aref b j))))
              (setq p (+ p 1) seed (silk-rand seed))
              (setf (aref sltp-q14 at)
                    (fit s32 (ash (smlawb pred (aref exc (+ rand-at (logand (ash seed -25) 127))) rand-scale) 2)))
              (setq at (+ at 1)))))
        (dotimes (j ltp-order) (setf (aref b j) (fit s16 (ash (smulbb harm-gain (aref b j)) -15))))
        (setq rand-scale (fit s16 (ash (smulbb rand-scale (fit s16 rand-gain)) -15)))
        (setf (sch-plc-pitch-l-q8 c) (smlawb (sch-plc-pitch-l-q8 c) (sch-plc-pitch-l-q8 c) 655))   ; PITCH_DRIFT_FAC_Q16
        ;; MAX_PITCH_LAG_MS 18
        (setf (sch-plc-pitch-l-q8 c) (min (sch-plc-pitch-l-q8 c) (ash (smulbb 18 (sch-fs-khz c)) 8)))
        (setq lag (rshift-round (sch-plc-pitch-l-q8 c) 8)))
      ;; the LPC synthesis from the LPC state, at the last gain
      (let ((base (- ltp-mem lpc-max-order)))
        (declare (type (signed-byte 32) base))
        (dotimes (i lpc-max-order) (setf (aref sltp-q14 (+ base i)) (aref (sch-slpc-q14-buf c) i)))
        (dotimes (i (sch-frame-length c))
          (let ((pred (ash order -1)) (k (+ base lpc-max-order i)))
            (declare (type s32 pred) (type (signed-byte 32) k))
            (dotimes (j order) (setq pred (smlawb pred (aref sltp-q14 (- k j 1)) (aref a j))))
            (setf (aref sltp-q14 k) (fit s32 (+ (aref sltp-q14 k) (fit s32 (ash pred 4)))))
            (setf (aref pcm (+ xq i)) (sat16 (rshift-round (smulww (aref sltp-q14 k) pg1) 8)))))
        (dotimes (i lpc-max-order)
          (setf (aref (sch-slpc-q14-buf c) i) (aref sltp-q14 (+ base (sch-frame-length c) i)))))
      (setf (sch-plc-rand-seed c) seed (sch-plc-rand-scale-q14 c) rand-scale)
      (dotimes (i 4) (setf (aref (sch-pitch-l c) i) lag)))))

(defun silk-plc (c w pcm xq lost)
  "silk_PLC: the frame at XQ of PCM concealed when LOST is 1, else the state of the good frame kept"
  (declare (type silk-ch c) (type silk-work w) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) xq) (type (unsigned-byte 1) lost))
  (when (/= (sch-fs-khz c) (sch-plc-fs-khz c))
    (silk-plc-reset c)
    (setf (sch-plc-fs-khz c) (sch-fs-khz c)))
  (if (= lost 1)
      (progn (silk-plc-conceal c w pcm xq)
             (setf (sch-loss-cnt c) (+ (sch-loss-cnt c) 1)))
      (silk-plc-update c)))

(defun silk-plc-glue-frames (c w pcm xq len)
  "silk_PLC_glue_frames: the energy of a concealed frame kept; the good frame after it faded in from that energy
   when it is louder"
  (declare (type silk-ch c) (type silk-work w) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) xq len))
  (if (> (sch-loss-cnt c) 0)
      (progn
        (silk-sum-sqr-shift w pcm xq len)
        (setf (sch-plc-conc-energy c) (sw-nrg w) (sch-plc-conc-energy-shift c) (sw-nrg-shift w)
              (sch-plc-last-frame-lost c) 1))
      (progn
        (when (= (sch-plc-last-frame-lost c) 1)
          (silk-sum-sqr-shift w pcm xq len)
          (let ((energy (sw-nrg w)) (shift (sw-nrg-shift w)) (conc-shift (sch-plc-conc-energy-shift c)))
            (declare (type s32 energy))
            (cond ((> shift conc-shift)
                   (setf (sch-plc-conc-energy c) (ash (sch-plc-conc-energy c) (- conc-shift shift))))
                  ((< shift conc-shift)
                   (setq energy (ash energy (- shift conc-shift)))))
            (when (> energy (sch-plc-conc-energy c))
              (let ((lz (- (silk-clz32 (sch-plc-conc-energy c)) 1)))
                (setf (sch-plc-conc-energy c) (fit s32 (ash (sch-plc-conc-energy c) lz)))
                (setq energy (ash energy (- (max (- 24 lz) 0))))
                (let* ((frac (truncate (sch-plc-conc-energy c) (max energy 1)))
                       (gain (fit s32 (ash (silk-sqrt-approx frac) 4)))
                       (slope (ash (truncate (- 65536 gain) len) 2))
                       (i 0))
                  (declare (type s32 gain slope) (type (signed-byte 32) i))
                  (loop
                    (unless (< i len) (return))
                    (setf (aref pcm (+ xq i)) (fit s16 (smulwb gain (aref pcm (+ xq i)))))
                    (setq gain (+ gain slope) i (+ i 1))
                    (when (> gain 65536) (return))))))))
        (setf (sch-plc-last-frame-lost c) 0))))

;;; ---- the comfort noise -----------------------------------------------------------------------

(defun silk-cng-reset (c)
  "silk_CNG_Reset: the NLSF vector spread evenly, no gain"
  (declare (type silk-ch c))
  (let ((step (truncate 32767 (+ (sch-lpc-order c) 1))) (acc 0))
    (declare (type (signed-byte 32) step acc))
    (dotimes (i (sch-lpc-order c))
      (setq acc (+ acc step))
      (setf (aref (sch-cng-smth-nlsf-q15 c) i) acc))
    (setf (sch-cng-smth-gain-q16 c) 0 (sch-cng-rand-seed c) 3176576)))

(defun silk-cng (c w pcm xq len)
  "silk_CNG: the noise's parameters from a good frame with no voice activity; its noise added to the LEN samples
   of a concealed frame at XQ of PCM"
  (declare (type silk-ch c) (type silk-work w) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) xq len))
  (let ((order (sch-lpc-order c)) (nb (sch-nb-subfr c)) (sl (sch-subfr-length c))
        (smth (sch-cng-smth-nlsf-q15 c)) (buf (sch-cng-exc-buf-q14 c)) (gains (sch-gains-q16 c)))
    (when (/= (sch-fs-khz c) (sch-cng-fs-khz c))
      (silk-cng-reset c)
      (setf (sch-cng-fs-khz c) (sch-fs-khz c)))
    (when (and (= (sch-loss-cnt c) 0) (= (sch-prev-signal-type c) type-no-voice))
      ;; CNG_NLSF_SMTH_Q16 and CNG_GAIN_SMTH_Q16
      (dotimes (i order)
        (setf (aref smth i)
              (fit s16 (+ (aref smth i) (smulwb (- (aref (sch-prev-nlsf-q15 c) i) (aref smth i)) 16348)))))
      (let ((max-gain 0) (subfr 0))
        (declare (type s32 max-gain) (type (signed-byte 32) subfr))
        (dotimes (i nb)
          (when (> (aref gains i) max-gain) (setq max-gain (aref gains i) subfr i)))
        ;; the buffer moves up a subframe, and the loudest subframe's excitation goes first
        (loop for i from (- (* (- nb 1) sl) 1) downto 0 do (setf (aref buf (+ sl i)) (aref buf i)))
        (dotimes (i sl) (setf (aref buf i) (aref (sch-exc-q14 c) (+ (* subfr sl) i)))))
      (dotimes (i nb)
        (setf (sch-cng-smth-gain-q16 c)
              (fit s32 (+ (sch-cng-smth-gain-q16 c) (smulwb (- (aref gains i) (sch-cng-smth-gain-q16 c)) 4634))))))
    (if (> (sch-loss-cnt c) 0)
        (let ((sig (sw-sltp-q15 w)) (a (sw-plc-a w)) (mask 255) (seed (sch-cng-rand-seed c))
              (gain (ash (sch-cng-smth-gain-q16 c) -4)))
          (declare (type s32 seed gain) (type (signed-byte 32) mask))
          ;; the excitation: random values of the buffer (CNG_BUF_MASK_MAX, down to the length), at the gain
          (loop (unless (> mask len) (return)) (setq mask (ash mask -1)))
          (dotimes (i len)
            (setq seed (silk-rand seed))
            (setf (aref sig (+ lpc-max-order i))
                  (sat16 (smulww (aref buf (logand (ash seed -24) mask)) gain))))
          (setf (sch-cng-rand-seed c) seed)
          (silk-nlsf2a a 0 smth order w)
          ;; the synthesis from the noise's own state, added to the frame
          (dotimes (i lpc-max-order) (setf (aref sig i) (aref (sch-cng-synth-state c) i)))
          (dotimes (i len)
            (let ((sum (ash order -1)) (k (+ lpc-max-order i)))
              (declare (type s32 sum) (type (signed-byte 32) k))
              (dotimes (j order) (setq sum (smlawb sum (aref sig (- k j 1)) (aref a j))))
              (setf (aref sig k) (fit s32 (+ (aref sig k) (fit s32 (ash sum 4)))))
              (setf (aref pcm (+ xq i)) (sat16 (+ (aref pcm (+ xq i)) (rshift-round sum 6))))))   ; silk_ADD_SAT16
          (dotimes (i lpc-max-order) (setf (aref (sch-cng-synth-state c) i) (aref sig (+ len i)))))
        (dotimes (i order) (setf (aref (sch-cng-synth-state c) i) 0)))))
