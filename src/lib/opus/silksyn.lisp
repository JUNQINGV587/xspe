;;;; silksyn.lisp - the reconstruction of a SILK frame and the stereo unmixing ([RFC6716] 4.2.7.8.6 to 4.2.8).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A frame's samples come from its pulses and its parameters:
;;;;
;;;; - the excitation (4.2.7.8.6): each pulse in Q14, moved toward zero by
;;;;   the quantization level adjustment, offset by the frame type's
;;;;   quantization offset, and its sign flipped where the LCG says;
;;;; - for a voiced frame, the LTP synthesis (4.2.7.9.1): the five-tap
;;;;   filter on the past residual at the pitch lag. The residual of the
;;;;   frames before comes from the output again: the past output is
;;;;   whitened with the subframe's LPC filter (at the first subframe, and at
;;;;   the third when the first half had its own filter), and scaled by the
;;;;   inverse of the gain (with the LTP scaling at the first subframe);
;;;; - the LPC synthesis (4.2.7.9.2): the filter of the subframe's half on
;;;;   the residual, then the gain, rounded and saturated to 16 bits.
;;;;
;;;; A stereo frame's mid and side channels become left and right (4.2.8):
;;;; the side gets the prediction from the mid, with the weights moved from
;;;; the frame before's over the first 8 ms, and the output is one sample
;;;; late, so that the mid's low-pass filter has its next sample.
;;;;
;;;; The reference is silk_decode_core (silk/decode_core.c) with
;;;; silk_LPC_analysis_filter (LPC_analysis_filter.c), and
;;;; silk_stereo_MS_to_LR (stereo_MS_to_LR.c) of Appendix A. The frame's
;;;; samples are in the decoder's SILK-PCM work array (silkres.lisp).

(in-package :lib.opus)

;; silk_Quantization_Offsets_Q10 of tables_other.c: OFFSET_UVL_Q10, OFFSET_UVH_Q10, OFFSET_VL_Q10, OFFSET_VH_Q10
(declaim (type (simple-array (signed-byte 16) (4)) *silk-quant-offsets-q10*))
(defparameter *silk-quant-offsets-q10*
  (make-array 4 :element-type '(signed-byte 16) :initial-contents '(100 240 32 100)))

(defun silk-lpc-analysis-filter (out in in-at a a-at len d)
  "silk_LPC_analysis_filter: the residual of LEN samples of the 16-bit signal IN at IN-AT under the D coefficients
   (Q12) of A at A-AT, into OUT from 0; its first D samples are 0. Its sums wrap, as the reference allows"
  (declare (type (simple-array (signed-byte 16) (320)) out) (type (simple-array (signed-byte 16) (480)) in)
           (type (unsigned-byte 16) in-at len) (type (simple-array (signed-byte 16) (32)) a)
           (type (unsigned-byte 8) a-at) (type (integer 10 16) d))
  (loop for ix from d below len do
    (let ((p (+ in-at ix -1)) (sum 0))
      (declare (type (signed-byte 32) sum))
      (dotimes (j d)
        (setq sum (sext 32 (+ sum (* (aref in (- p j)) (aref a (+ a-at j)))))))   ; silk_SMLABB_ovflw
      (setq sum (sext 32 (- (ash (aref in (+ p 1)) 12) sum)))                      ; silk_SUB32_ovflw
      (setf (aref out ix) (sat16 (rshift-round sum 12)))))
  (dotimes (i d) (setf (aref out i) 0)))

(defun silk-decode-core (c w pcm xq)
  "silk_decode_core: the samples of the channel C's frame into PCM at XQ, from its pulses and parameters"
  (declare (type silk-ch c) (type silk-work w) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) xq))
  (let* ((exc (sch-exc-q14 c)) (pulses (sch-pulses c))
         (offset (aref *silk-quant-offsets-q10* (+ (* 2 (ash (sch-signal-type c) -1)) (sch-quant-offset-type c))))
         (interp (< (sch-nlsf-interp-coef-q2 c) 4))
         (slpc (sw-slpc w)) (sltp (sw-sltp w)) (sltp-q15 (sw-sltp-q15 w)) (res (sw-res-q14 w))
         (out-buf (sch-out-buf c)) (a (sch-pred-coef-q12 c)) (b (sch-ltp-coef-q14 c))
         (ltp-mem (sch-ltp-mem-length c)) (sub (sch-subfr-length c)) (order (sch-lpc-order c))
         (sltp-at ltp-mem) (seed (sch-seed c)) (lag 0))
    (declare (type (signed-byte 32) seed lag) (type (unsigned-byte 16) sltp-at))
    ;; 4.2.7.8.6: the excitation, Q14 (QUANT_LEVEL_ADJUST_Q10 80)
    (dotimes (i (sch-frame-length c))
      (setq seed (silk-rand seed))
      (let ((e (ash (aref pulses i) 14)))
        (declare (type (signed-byte 32) e))
        (cond ((> e 0) (setq e (- e (ash 80 4)))) ((< e 0) (setq e (+ e (ash 80 4)))))
        (setq e (+ e (ash offset 4)))
        (when (< seed 0) (setq e (- e)))
        (setf (aref exc i) e))
      (setq seed (sext 32 (+ seed (aref pulses i)))))                                ; silk_ADD32_ovflw
    (dotimes (i lpc-max-order) (setf (aref slpc i) (aref (sch-slpc-q14-buf c) i)))
    (dotimes (k (sch-nb-subfr c))
      (let* ((a-at (* 16 (ash k -1)))
             (gain (aref (sch-gains-q16 c) k))
             (gain-q10 (ash gain -6))
             (inv-gain-q31 (silk-inverse32-varq gain 47))
             (gain-adj-q16 (ash 1 16))
             (exc-at (* k sub))
             (res-from-exc 1))
        (declare (type (signed-byte 32) inv-gain-q31 gain-adj-q16) (type (integer 0 1) res-from-exc))
        ;; a new gain scales the LPC state
        (when (/= gain (sch-prev-gain-q16 c))
          (setq gain-adj-q16 (silk-div32-varq (sch-prev-gain-q16 c) gain 16))
          (dotimes (i lpc-max-order) (setf (aref slpc i) (smulww gain-adj-q16 (aref slpc i)))))
        (setf (sch-prev-gain-q16 c) gain)
        ;; (the voiced PLC to unvoiced change needs a loss: no loss here)
        (when (= (sch-signal-type c) type-voiced)
          (setq lag (aref (sch-pitch-l c) k))
          (if (or (= k 0) (and (= k 2) interp))
              ;; whiten the past output again with the new filter
              (let ((start (- ltp-mem lag order (ash ltp-order -1))))
                (when (= k 2)
                  (dotimes (i (* 2 sub)) (setf (aref out-buf (+ ltp-mem i)) (aref pcm (+ xq i)))))
                ;; SLTP[i] here is the reference's sLTP[start_idx + i]
                (silk-lpc-analysis-filter sltp out-buf (+ start (* k sub)) a a-at (- ltp-mem start) order)
                (when (= k 0)
                  (setq inv-gain-q31 (fit (signed-byte 32) (ash (smulwb inv-gain-q31 (sch-ltp-scale-q14 c)) 2))))
                (dotimes (i (+ lag (ash ltp-order -1)))
                  (setf (aref sltp-q15 (- sltp-at i 1))
                        (smulwb inv-gain-q31 (aref sltp (- (- ltp-mem start) i 1))))))
              (when (/= gain-adj-q16 (ash 1 16))
                (dotimes (i (+ lag (ash ltp-order -1)))
                  (setf (aref sltp-q15 (- sltp-at i 1)) (smulww gain-adj-q16 (aref sltp-q15 (- sltp-at i 1)))))))
          ;; 4.2.7.9.1: the LTP synthesis
          (let ((p (+ (- sltp-at lag) (ash ltp-order -1))) (bk (* k ltp-order)))
            (dotimes (i sub)
              (let ((pred 2))
                (declare (type (signed-byte 32) pred))
                (dotimes (j ltp-order)
                  (setq pred (smlawb pred (aref sltp-q15 (- (+ p i) j)) (aref b (+ bk j)))))
                (let ((r (fit (signed-byte 32) (+ (aref exc (+ exc-at i)) (fit (signed-byte 32) (ash pred 1))))))
                  (setf (aref res i) r
                        (aref sltp-q15 sltp-at) (fit (signed-byte 32) (ash r 1)))
                  (setq sltp-at (+ sltp-at 1))))))
          (setq res-from-exc 0))
        ;; 4.2.7.9.2: the LPC synthesis and the gain
        (dotimes (i sub)
          (let ((pred (ash order -1)))
            (declare (type (signed-byte 32) pred))
            (dotimes (j order)
              (setq pred (smlawb pred (aref slpc (+ lpc-max-order i (- j) -1)) (aref a (+ a-at j)))))
            (let ((v (fit (signed-byte 32) (+ (if (= res-from-exc 1) (aref exc (+ exc-at i)) (aref res i))
                                              (fit (signed-byte 32) (ash pred 4))))))
              (setf (aref slpc (+ lpc-max-order i)) v
                    (aref pcm (+ xq (* k sub) i)) (sat16 (rshift-round (smulww v gain-q10) 8))))))
        (dotimes (i lpc-max-order) (setf (aref slpc i) (aref slpc (+ sub i))))))
    (dotimes (i lpc-max-order) (setf (aref (sch-slpc-q14-buf c) i) (aref slpc i)))))

(defun silk-stereo-ms-to-lr (s pcm fs-khz frame-length)
  "silk_stereo_MS_to_LR (4.2.8): the mid (PCM at PCM-OUT1) and side (at PCM-OUT1 + PCM-OUT1-LEN) of a frame, two
   samples of the frame before at the start of each, into left and right, one sample late"
  (declare (type silk s) (type (simple-array (signed-byte 16) (1980)) pcm) (type (integer 8 16) fs-khz)
           (type (unsigned-byte 16) frame-length))
  (let ((x1 pcm-out1) (x2 (+ pcm-out1 pcm-out1-len)) (pred (silk-ms-pred-q13 s)) (prev (silk-pred-prev-q13 s))
        (s-mid (silk-s-mid s)) (s-side (silk-s-side s)))
    (dotimes (i 2)
      (setf (aref pcm (+ x1 i)) (aref s-mid i) (aref pcm (+ x2 i)) (aref s-side i))
      (setf (aref s-mid i) (aref pcm (+ x1 frame-length i)) (aref s-side i) (aref pcm (+ x2 frame-length i))))
    ;; STEREO_INTERP_LEN_MS 8
    (let* ((interp (* 8 fs-khz))
           (denom-q16 (truncate 65536 interp))
           (delta0 (rshift-round (smulbb (fit (signed-byte 16) (- (aref pred 0) (aref prev 0))) denom-q16) 16))
           (delta1 (rshift-round (smulbb (fit (signed-byte 16) (- (aref pred 1) (aref prev 1))) denom-q16) 16))
           (pred0 (aref prev 0)) (pred1 (aref prev 1)))
      (declare (type (signed-byte 32) pred0 pred1))
      (dotimes (n frame-length)
        (if (< n interp)
            (setq pred0 (+ pred0 delta0) pred1 (+ pred1 delta1))
            (setq pred0 (aref pred 0) pred1 (aref pred 1)))
        (let* ((m0 (aref pcm (+ x1 n))) (m1 (aref pcm (+ x1 n 1))) (m2 (aref pcm (+ x1 n 2)))
               (sum (ash (+ m0 m2 (ash m1 1)) 9))                                            ; Q11
               (sum1 (smlawb (ash (aref pcm (+ x2 n 1)) 8) sum (fit (signed-byte 16) pred0)))    ; Q8
               (sum2 (smlawb sum1 (ash m1 11) (fit (signed-byte 16) pred1))))                    ; Q8
          (setf (aref pcm (+ x2 n 1)) (sat16 (rshift-round sum2 8))))))
    (setf (aref prev 0) (aref pred 0) (aref prev 1) (aref pred 1))
    (dotimes (n frame-length)
      (let ((m (aref pcm (+ x1 n 1))) (sd (aref pcm (+ x2 n 1))))
        (setf (aref pcm (+ x1 n 1)) (sat16 (+ m sd)) (aref pcm (+ x2 n 1)) (sat16 (- m sd)))))))
