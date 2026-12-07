;;;; silkpar.lisp - the parameters of a SILK frame from its indices ([RFC6716] 4.2.7.4 to 4.2.7.6).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; silkdec.lisp reads a frame's indices. This file turns them into the
;;;; values that the synthesis uses (silk_decoder_control):
;;;;
;;;; - the gain of each subframe, from the log-domain index and the index of
;;;;   the frame before (4.2.7.4);
;;;; - the normalized LSF vector: the stage 1 vector, the stage 2 residuals
;;;;   with their backward prediction and their weights (4.2.7.5.3), then
;;;;   the stabilization (4.2.7.5.4) and, for the first half of a 20 ms
;;;;   frame, the interpolation with the frame before (4.2.7.5.5);
;;;; - the LPC coefficients from the LSFs (4.2.7.5.6), with their range
;;;;   limited (4.2.7.5.7) and their prediction gain limited (4.2.7.5.8);
;;;; - for a voiced frame, the pitch lag of each subframe (4.2.7.6.1), the
;;;;   LTP filter of each subframe (4.2.7.6.2) and the LTP scaling
;;;;   (4.2.7.6.3).
;;;;
;;;; The reference is silk_decode_parameters (silk/decode_parameters.c),
;;;; with silk_gains_dequant (gain_quant.c), silk_NLSF_decode,
;;;; silk_NLSF_unpack and silk_NLSF_VQ_weights_laroia, silk_NLSF_stabilize
;;;; (with silk_insertion_sort_increasing_all_values_int16 of sort.c),
;;;; silk_NLSF2A, silk_bwexpander_32, silk_LPC_inverse_pred_gain and
;;;; silk_decode_pitch of Appendix A, with RFC 8251 section 6 (the inverse
;;;; prediction gain saturates, and a coefficient that leaves 32 bits makes
;;;; the filter unstable) and section 7 (the fallback of the stabilization
;;;; saturates). The tables are in gen/silktab.lisp.

(in-package :lib.opus)

(defconstant lpc-max-order 16)
(defconstant ltp-order 5)

;;; ---- 4.2.7.4: the gains ---------------------------------------------------------------------

(defconstant gain-offset 2090)          ; OFFSET: (MIN_QGAIN_DB * 128) / 6 + 16 * 128
(defconstant gain-inv-scale-q16 1907825) ; INV_SCALE_Q16: 65536 * (((88 - 2) * 128) / 6) / (64 - 1)

(defun silk-gains-dequant (c cond)
  "silk_gains_dequant: the gains of the channel C's subframes, Q16, from its indices; the first index is a delta
   when the frame is coded conditionally"
  (declare (type silk-ch c) (type (integer 0 2) cond))
  (let ((prev (sch-last-gain-index c)))
    (declare (type (signed-byte 32) prev))
    (dotimes (k (sch-nb-subfr c))
      (let ((ind (aref (sch-gains-indices c) k)))
        (if (and (= k 0) (/= cond code-conditionally))
            ;; the index may not fall more than 16 steps (21.8 dB)
            (setq prev (max ind (- prev 16)))
            ;; MIN_DELTA_GAIN_QUANT -4; the step doubles above 2 * MAX_DELTA_GAIN_QUANT - N_LEVELS_QGAIN
            (let ((tmp (- ind 4)) (threshold (+ (- (* 2 36) 64) prev)))
              (setq prev (if (> tmp threshold) (+ prev (- (ash tmp 1) threshold)) (+ prev tmp)))))
        (setq prev (max 0 (min 63 prev)))
        (setf (aref (sch-gains-q16 c) k)
              (silk-log2lin (min (+ (smulwb gain-inv-scale-q16 prev) gain-offset) 3967)))))
    (setf (sch-last-gain-index c) prev)))

;;; ---- 4.2.7.5.3 and 4.2.7.5.4: the normalized LSFs ---------------------------------------------

(defun silk-nlsf-weights (nlsf wq d)
  "silk_NLSF_VQ_weights_laroia: the Laroia weight of each of the D coefficients of NLSF, Q2, into WQ: the sum of
   the inverses of its distances to its neighbours (and to 0 and pi at the ends)"
  (declare (type (simple-array (signed-byte 16) (16)) nlsf wq) (type (integer 10 16) d))
  (macrolet ((inv (dist) `(truncate 131072 (max ,dist 1))))   ; 1 << (15 + NLSF_W_Q)
    (let ((t1 (inv (aref nlsf 0))) (t2 (inv (- (aref nlsf 1) (aref nlsf 0)))))
      (declare (type (signed-byte 32) t1 t2))
      (setf (aref wq 0) (min (+ t1 t2) 32767))
      (loop for k from 1 below (- d 1) by 2 do
        (setq t1 (inv (- (aref nlsf (+ k 1)) (aref nlsf k))))
        (setf (aref wq k) (min (+ t1 t2) 32767))
        (setq t2 (inv (- (aref nlsf (+ k 2)) (aref nlsf (+ k 1)))))
        (setf (aref wq (+ k 1)) (min (+ t1 t2) 32767)))
      (setq t1 (inv (- 32768 (aref nlsf (- d 1)))))
      (setf (aref wq (- d 1)) (min (+ t1 t2) 32767)))))

(defun silk-nlsf-stabilize (nlsf dmin l)
  "silk_NLSF_stabilize (4.2.7.5.4): the L coefficients of NLSF moved apart until each distance is at least that of
   the table at DMIN in *SILK-S16* (L+1 values), 20 times at most, then the fallback that sorts and clamps"
  (declare (type (simple-array (signed-byte 16) (16)) nlsf) (type (unsigned-byte 16) dmin) (type (integer 10 16) l))
  (macrolet ((dm (i) `(aref *silk-s16* (+ dmin ,i))))
    (dotimes (loops 20)
      (let ((min-diff (- (aref nlsf 0) (dm 0))) (at 0))
        (declare (type (signed-byte 32) min-diff) (type (integer 0 16) at))
        (loop for i from 1 to (- l 1) do
          (let ((diff (- (aref nlsf i) (+ (aref nlsf (- i 1)) (dm i)))))
            (when (< diff min-diff) (setq min-diff diff at i))))
        (let ((diff (- 32768 (+ (aref nlsf (- l 1)) (dm l)))))
          (when (< diff min-diff) (setq min-diff diff at l)))
        (when (>= min-diff 0) (return-from silk-nlsf-stabilize nil))
        (cond ((= at 0) (setf (aref nlsf 0) (dm 0)))
              ((= at l) (setf (aref nlsf (- l 1)) (- 32768 (dm l))))
              (t
               ;; move the two apart around their center, which stays inside the room that the others leave
               (let ((min-center (ash (dm at) -1)) (max-center (- 32768 (ash (dm at) -1))))
                 (declare (type (signed-byte 32) min-center max-center))
                 (dotimes (k at) (setq min-center (+ min-center (dm k))))
                 (loop for k from l above at do (setq max-center (- max-center (dm k))))
                 (let ((center (fit (signed-byte 16)
                                    (silk-limit (rshift-round (+ (aref nlsf (- at 1)) (aref nlsf at)) 1)
                                                min-center max-center))))
                   (setf (aref nlsf (- at 1)) (fit (signed-byte 16) (- center (ash (dm at) -1))))
                   (setf (aref nlsf at) (fit (signed-byte 16) (+ (aref nlsf (- at 1)) (dm at))))))))))
    ;; the fallback: an insertion sort, then the distances from each end (RFC 8251 section 7: saturating)
    (loop for i from 1 below l do
      (let ((value (aref nlsf i)) (j (- i 1)))
        (declare (type (signed-byte 8) j))
        (loop while (and (>= j 0) (< value (aref nlsf j))) do
          (setf (aref nlsf (+ j 1)) (aref nlsf j))
          (setq j (- j 1)))
        (setf (aref nlsf (+ j 1)) value)))
    (setf (aref nlsf 0) (max (aref nlsf 0) (dm 0)))
    (loop for i from 1 below l do
      (setf (aref nlsf i) (max (aref nlsf i) (add-sat16 (aref nlsf (- i 1)) (dm i)))))
    (setf (aref nlsf (- l 1)) (min (aref nlsf (- l 1)) (- 32768 (dm l))))
    (loop for i from (- l 2) downto 0 do
      (setf (aref nlsf i) (fit (signed-byte 16) (min (aref nlsf i) (- (aref nlsf (+ i 1)) (dm (+ i 1)))))))))

(defun silk-nlsf-decode (c w)
  "silk_NLSF_decode: the channel C's NLSF vector, Q15, into the work's NLSF"
  (declare (type silk-ch c) (type silk-work w))
  (let* ((order (sch-lpc-order c))
         (wb (= order 16))
         (idx (sch-nlsf-indices c))
         (cb1 (aref idx 0))
         (nlsf (sw-nlsf w)) (pred (sw-pred-q8 w)) (res (sw-res-q10 w)) (wq (sw-w-qw w))
         (cb (+ (if wb silk-nlsf-cb1-wb-q8 silk-nlsf-cb1-nb-mb-q8) (* cb1 order)))
         (sel (+ (if wb silk-nlsf-cb2-select-wb silk-nlsf-cb2-select-nb-mb) (floor (* cb1 order) 2)))
         (pred-tab (if wb silk-nlsf-pred-wb-q8 silk-nlsf-pred-nb-mb-q8))
         (step (if wb 9830 11796)))       ; quantStepSize_Q16: SILK_FIX_CONST(0.15 or 0.18, 16)
    ;; stage 1, and the predictors of silk_NLSF_unpack
    (dotimes (i order)
      (setf (aref nlsf i) (ash (aref *silk-u8* (+ cb i)) 7)))
    (dotimes (i order)
      (let ((entry (aref *silk-u8* (+ sel (ash i -1)))))
        ;; each entry: bit 0 the predictor table of an even coefficient, bit 4 that of the odd one after it
        (setf (aref pred i)
              (aref *silk-u8* (+ pred-tab i (* (logand (ash entry (if (logbitp 0 i) -4 0)) 1) (- order 1)))))))
    ;; silk_NLSF_residual_dequant: backward prediction from the last coefficient
    (let ((out 0))
      (declare (type (signed-byte 32) out))
      (loop for i from (- order 1) downto 0 do
        (let ((p (ash (smulbb out (aref pred i)) -8)))
          (setq out (ash (aref idx (+ i 1)) 10))
          ;; NLSF_QUANT_LEVEL_ADJ: SILK_FIX_CONST(0.1, 10)
          (cond ((> out 0) (setq out (- out 102))) ((< out 0) (setq out (+ out 102))))
          (setq out (smlawb p out step))
          (setf (aref res i) (fit (signed-byte 16) out)))))
    (silk-nlsf-weights nlsf wq order)
    ;; the residuals, scaled by the inverse square roots of the weights
    (dotimes (i order)
      (let* ((w-q9 (silk-sqrt-approx (ash (aref wq i) 16)))
             (v (+ (aref nlsf i) (truncate (ash (aref res i) 14) w-q9))))
        (setf (aref nlsf i) (max 0 (min 32767 v)))))
    (silk-nlsf-stabilize nlsf (if wb silk-nlsf-delta-min-wb-q15 silk-nlsf-delta-min-nb-mb-q15) order)))

;;; ---- 4.2.7.5.6 to 4.2.7.5.8: the LPC coefficients --------------------------------------------

;; the order in which silk_NLSF2A puts the cosines of a 16th-order (16 values) and a 10th-order (10 values) filter
(declaim (type (simple-array (unsigned-byte 8) (26)) *nlsf2a-ordering*))
(defparameter *nlsf2a-ordering*
  (make-array 26 :element-type '(unsigned-byte 8)
                 :initial-contents '(0 15 8 7 4 11 12 3 2 13 10 5 6 9 14 1  0 9 6 3 4 5 8 1 2 7)))

(defun silk-bwexpander-32 (ar d chirp-q16)
  "silk_bwexpander_32: the D coefficients of AR, Q16 times the powers of the chirp CHIRP-Q16"
  (declare (type (simple-array (signed-byte 32) (16)) ar) (type (integer 10 16) d) (type (signed-byte 32) chirp-q16))
  (let ((chirp chirp-q16) (minus-one (- chirp-q16 65536)))
    (declare (type (signed-byte 32) chirp minus-one))
    (dotimes (i (- d 1))
      (setf (aref ar i) (smulww chirp (aref ar i)))
      (setq chirp (+ chirp (rshift-round (fit (signed-byte 32) (* chirp minus-one)) 16))))
    (setf (aref ar (- d 1)) (smulww chirp (aref ar (- d 1))))))

(defun silk-nlsf2a-find-poly (out cos at dd)
  "silk_NLSF2A_find_poly: the polynomial (QA 16, DD+1 values) with the roots of the interleaved cosines of COS from
   AT (step 2), into OUT"
  (declare (type (simple-array (signed-byte 32) (9)) out) (type (simple-array (signed-byte 32) (16)) cos)
           (type (integer 0 1) at) (type (integer 5 8) dd))
  (setf (aref out 0) 65536 (aref out 1) (- (aref cos at)))
  (loop for k from 1 below dd do
    (let ((ftmp (aref cos (+ at (* 2 k)))))
      (setf (aref out (+ k 1))
            (fit (signed-byte 32) (- (ash (aref out (- k 1)) 1) (rshift-round64 (smull ftmp (aref out k)) 16))))
      (loop for n from k above 1 do
        (setf (aref out n)
              (fit (signed-byte 32) (+ (aref out n)
                                       (- (aref out (- n 2)) (rshift-round64 (smull ftmp (aref out (- n 1))) 16))))))
      (setf (aref out 1) (fit (signed-byte 32) (- (aref out 1) ftmp))))))

(defun silk-lpc-inverse-pred-gain (a a-at order w)
  "silk_LPC_inverse_pred_gain (4.2.7.5.8): the inverse of the prediction gain, Q30, of the ORDER coefficients
   (Q12) of A at A-AT, or 0 for a filter that is not stable; RFC 8251 section 6"
  (declare (type (simple-array (signed-byte 16) (32)) a) (type (unsigned-byte 8) a-at) (type (integer 10 16) order)
           (type silk-work w))
  (let ((qa (sw-aqa w)) (dc 0) (anew 0) (aold 0) (inv-gain (ash 1 30)))
    (declare (type (signed-byte 32) dc inv-gain) (type (unsigned-byte 8) anew aold))
    ;; Q24 (QA)
    (dotimes (k order)
      (setq dc (+ dc (aref a (+ a-at k))))
      (setf (aref qa k) (ash (aref a (+ a-at k)) 12)))
    (when (>= dc 4096) (return-from silk-lpc-inverse-pred-gain 0))
    ;; A_LIMIT: SILK_FIX_CONST(0.99975, 24)
    (loop for k from (- order 1) above 0 do
      (let ((ak (aref qa (+ anew k))))
        (when (or (> ak 16773022) (< ak -16773022)) (return-from silk-lpc-inverse-pred-gain 0))
        (let* ((rc-q31 (fit (signed-byte 32) (- (ash ak 7))))
               (rc-mult1-q30 (- (ash 1 30) (smmul rc-q31 rc-q31)))
               (mult2q (- 32 (silk-clz32 (abs rc-mult1-q30))))
               (rc-mult2 (silk-inverse32-varq rc-mult1-q30 (+ mult2q 30))))
          (setq inv-gain (fit (signed-byte 32) (ash (smmul inv-gain rc-mult1-q30) 2)))
          (setq aold anew anew (* 16 (logand k 1)))
          (dotimes (n k)
            (let* ((tmp (sub-sat32 (aref qa (+ aold n))
                                   (fit (signed-byte 32) (rshift-round64 (smull (aref qa (+ aold (- k n 1))) rc-q31) 31))))
                   (tmp64 (rshift-round64 (smull tmp rc-mult2) mult2q)))
              (when (or (> tmp64 #x7FFFFFFF) (< tmp64 #x-80000000)) (return-from silk-lpc-inverse-pred-gain 0))
              (setf (aref qa (+ anew n)) tmp64))))))
    (let ((a0 (aref qa anew)))
      (when (or (> a0 16773022) (< a0 -16773022)) (return-from silk-lpc-inverse-pred-gain 0))
      (let* ((rc-q31 (fit (signed-byte 32) (- (ash a0 7))))
             (rc-mult1-q30 (- (ash 1 30) (smmul rc-q31 rc-q31))))
        (fit (signed-byte 32) (ash (smmul inv-gain rc-mult1-q30) 2))))))

(defun silk-nlsf2a (a a-at nlsf d w)
  "silk_NLSF2A (4.2.7.5.6 to 4.2.7.5.8): the D LPC coefficients, Q12, of the NLSF vector into A at A-AT"
  (declare (type (simple-array (signed-byte 16) (32)) a) (type (unsigned-byte 8) a-at)
           (type (simple-array (signed-byte 16) (16)) nlsf) (type (integer 10 16) d) (type silk-work w))
  (let ((cos (sw-cos w)) (p (sw-p w)) (q (sw-q w)) (a32 (sw-a32 w))
        (ord (if (= d 16) 0 16)) (dd (ash d -1)))
    ;; 2 cos(LSF), QA 16, by linear interpolation in the 129-value table (Q12)
    (dotimes (k d)
      (let* ((f-int (ash (aref nlsf k) -8))
             (f-frac (- (aref nlsf k) (ash f-int 8)))
             (cos-val (aref *silk-s16* (+ silk-lsfcostab-fix-q12 f-int)))
             (delta (- (aref *silk-s16* (+ silk-lsfcostab-fix-q12 f-int 1)) cos-val)))
        (setf (aref cos (aref *nlsf2a-ordering* (+ ord k)))
              (rshift-round (+ (ash cos-val 8) (* delta f-frac)) 4))))
    (silk-nlsf2a-find-poly p cos 0 dd)
    (silk-nlsf2a-find-poly q cos 1 dd)
    (dotimes (k dd)
      (let ((ptmp (fit (signed-byte 32) (+ (aref p (+ k 1)) (aref p k))))
            (qtmp (fit (signed-byte 32) (- (aref q (+ k 1)) (aref q k)))))
        (setf (aref a32 k) (fit (signed-byte 32) (- (- qtmp) ptmp))
              (aref a32 (- d k 1)) (fit (signed-byte 32) (- qtmp ptmp)))))
    ;; 4.2.7.5.7: the coefficients held to 16 bits, by bandwidth expansion 10 times at most, then clipped
    (let ((i 0))
      (declare (type (integer 0 10) i))
      (loop while (< i 10) do
        (let ((maxabs 0) (idx 0))
          (declare (type (signed-byte 32) maxabs) (type (integer 0 15) idx))
          (dotimes (k d)
            (let ((absval (abs (aref a32 k))))
              (when (> absval maxabs) (setq maxabs absval idx k))))
          (setq maxabs (rshift-round maxabs 5))
          (unless (> maxabs 32767) (return))
          ;; ( silk_int32_MAX >> 14 ) + silk_int16_MAX = 163838; 0.999 in Q16 is 65470
          (setq maxabs (min maxabs 163838))
          (silk-bwexpander-32 a32 d (- 65470 (truncate (ash (- maxabs 32767) 14) (ash (* maxabs (+ idx 1)) -2)))))
        (setq i (+ i 1)))
      (if (= i 10)
          (dotimes (k d)
            (setf (aref a (+ a-at k)) (sat16 (rshift-round (aref a32 k) 5))
                  (aref a32 k) (ash (aref a (+ a-at k)) 5)))
          (dotimes (k d)
            (setf (aref a (+ a-at k)) (fit (signed-byte 16) (rshift-round (aref a32 k) 5))))))
    ;; 4.2.7.5.8: the prediction gain held below 1e4 (1/1e4 in Q30 is 107374), 16 expansions at most
    (dotimes (i 16)
      (unless (< (silk-lpc-inverse-pred-gain a a-at d w) 107374) (return))
      (silk-bwexpander-32 a32 d (- 65536 (ash 2 i)))
      (dotimes (k d)
        (setf (aref a (+ a-at k)) (fit (signed-byte 16) (rshift-round (aref a32 k) 5)))))))

;;; ---- 4.2.7.6: the pitch lags and the LTP filters -------------------------------------------------

(defun silk-decode-pitch (c)
  "silk_decode_pitch (4.2.7.6.1): the pitch lag of each subframe of C's frame from its lag and contour indices"
  (declare (type silk-ch c))
  (let* ((fs (sch-fs-khz c)) (four (= (sch-nb-subfr c) 4))
         ;; PE_NB_CBKS_STAGE2_EXT 11, _STAGE2_10MS 3, _STAGE3_MAX 34, _STAGE3_10MS 12
         (tab (if (= fs 8)
                  (if four silk-cb-lags-stage2 silk-cb-lags-stage2-10-ms)
                  (if four silk-cb-lags-stage3 silk-cb-lags-stage3-10-ms)))
         (cbk-size (if (= fs 8) (if four 11 3) (if four 34 12)))
         (min-lag (* 2 fs)) (max-lag (* 18 fs))       ; PE_MIN_LAG_MS 2, PE_MAX_LAG_MS 18
         (lag (+ min-lag (sch-lag-index c))))
    (dotimes (k (sch-nb-subfr c))
      (setf (aref (sch-pitch-l c) k)
            (silk-limit (+ lag (aref *silk-s8* (+ tab (* k cbk-size) (sch-contour-index c)))) min-lag max-lag)))))

;;; ---- silk_decode_parameters ------------------------------------------------------------------

(defun silk-decode-parameters (c w cond)
  "silk_decode_parameters: the gains, the LPC filters of the two halves, and for a voiced frame the pitch lags,
   the LTP filters and the LTP scaling, of the channel C's frame coded as COND"
  (declare (type silk-ch c) (type silk-work w) (type (integer 0 2) cond))
  (let ((order (sch-lpc-order c)) (nlsf (sw-nlsf w)) (nlsf0 (sw-nlsf0 w)) (prev (sch-prev-nlsf-q15 c))
        (a (sch-pred-coef-q12 c)))
    (silk-gains-dequant c cond)
    (silk-nlsf-decode c w)
    (silk-nlsf2a a 16 nlsf order w)
    ;; 4.2.7.5.5: no interpolation in the first frame after a reset
    (when (= (sch-first-frame-after-reset c) 1) (setf (sch-nlsf-interp-coef-q2 c) 4))
    (if (< (sch-nlsf-interp-coef-q2 c) 4)
        (progn
          (dotimes (i order)
            (setf (aref nlsf0 i)
                  (fit (signed-byte 16)
                       (+ (aref prev i) (ash (* (sch-nlsf-interp-coef-q2 c) (- (aref nlsf i) (aref prev i))) -2)))))
          (silk-nlsf2a a 0 nlsf0 order w))
        (dotimes (i order) (setf (aref a i) (aref a (+ 16 i)))))
    (dotimes (i order) (setf (aref prev i) (aref nlsf i)))
    (if (= (sch-signal-type c) type-voiced)
        (let ((cbk (case (sch-per-index c) (0 silk-ltp-gain-vq-0) (1 silk-ltp-gain-vq-1) (t silk-ltp-gain-vq-2))))
          (silk-decode-pitch c)
          ;; 4.2.7.6.2: the five taps of each subframe, Q7 in the codebook, Q14 here
          (dotimes (k (sch-nb-subfr c))
            (let ((ix (aref (sch-ltp-index c) k)))
              (dotimes (i ltp-order)
                (setf (aref (sch-ltp-coef-q14 c) (+ (* k ltp-order) i))
                      (ash (aref *silk-s8* (+ cbk (* ix ltp-order) i)) 7)))))
          ;; 4.2.7.6.3
          (setf (sch-ltp-scale-q14 c) (aref *silk-s16* (+ silk-ltpscales-table-q14 (sch-ltp-scale-index c)))))
        (progn
          (dotimes (k (sch-nb-subfr c)) (setf (aref (sch-pitch-l c) k) 0))
          (dotimes (i (* ltp-order (sch-nb-subfr c))) (setf (aref (sch-ltp-coef-q14 c) i) 0))
          (setf (sch-per-index c) 0 (sch-ltp-scale-q14 c) 0)))))
