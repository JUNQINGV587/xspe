;;;; silkres.lisp - the resampling of the SILK output to the output rate ([RFC6716] 4.2.9).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SILK decodes at 8, 12 or 16 kHz, and the decoder gives 8, 12, 16, 24
;;;; or 48 kHz. 4.2.9 makes only the delay of the resampler normative
;;;; (Table 54), but a different filter gives different bits, so this is the
;;;; reference's resampler, as the maintainer's choice of exactness asks:
;;;;
;;;; - the same rate: a copy;
;;;; - twice the rate: three all-pass sections for each of the two phases
;;;;   (up2_HQ);
;;;; - another rise: twice the rate, then a 12-phase FIR interpolation
;;;;   (IIR_FIR);
;;;; - a fall (3/4, 2/3 or 1/2 here): a second-order AR filter, then a
;;;;   symmetric FIR interpolation (down_FIR).
;;;;
;;;; Each call first gives the 1 ms of input that the delay buffer holds
;;;; (the delay of Table 54 at its start), then the rest of the frame.
;;;;
;;;; The reference is silk_resampler_init and silk_resampler in
;;;; silk/resampler.c, and resampler_private_up2_HQ.c, _IIR_FIR.c,
;;;; _down_FIR.c and _AR2.c of Appendix A, with RFC 8251 section 5: the
;;;; IIR_FIR state is 8 16-bit samples, and its buffer holds twice a batch.
;;;; The reference keeps that state in the first bytes of the 32-bit FIR
;;;; state of the other forms; here it has a slot of its own. The
;;;; coefficients are in gen/silktab.lisp.
;;;;
;;;; The 16-bit signals of the SILK layer (a frame of each channel, the
;;;; resampled frame, the delay buffer in use and the 2x signal of IIR_FIR)
;;;; are regions of one work array of the decoder (SILK-PCM), so that each
;;;; function that takes a signal has one form.

(in-package :lib.opus)

(defconstant rs-copy 0)
(defconstant rs-up2-hq 1)
(defconstant rs-iir-fir 2)
(defconstant rs-down-fir 3)
(defconstant rs-order-fir-12 8)          ; RESAMPLER_ORDER_FIR_12
(defconstant rs-down-order-fir0 18)      ; RESAMPLER_DOWN_ORDER_FIR0
(defconstant rs-down-order-fir1 24)      ; RESAMPLER_DOWN_ORDER_FIR1

;; the regions of a SILK-PCM work array
(defconstant pcm-out1 0)                 ; samplesOut1_tmp: a frame of each channel, 2 + 320 samples each
(defconstant pcm-out1-len 322)
(defconstant pcm-out2 644)               ; samplesOut2_tmp: a resampled frame, 20 ms at 48 kHz
(defconstant pcm-delay 1604)             ; the delay buffer of the resampler in use (48)
(defconstant pcm-buf 1652)               ; IIR_FIR's 2x signal: 8 + twice a batch (10 ms, 16 kHz at most in)
(defconstant silk-pcm-size 1980)

;;; ---- the state (silk_resampler_state_struct) ----------------------------------------------

(defstruct (silk-rs (:conc-name rs-))
  (siir (make-array 6 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (6)))
  (sfir (make-array 36 :element-type '(signed-byte 32) :initial-element 0)   ; down_FIR
   :type (simple-array (signed-byte 32) (36)))
  (sfir16 (make-array 8 :element-type '(signed-byte 16) :initial-element 0)  ; IIR_FIR (RFC 8251 section 5)
   :type (simple-array (signed-byte 16) (8)))
  (delay-buf (make-array 48 :element-type '(signed-byte 16) :initial-element 0)
   :type (simple-array (signed-byte 16) (48)))
  (function 0 :type (unsigned-byte 2))
  (batch-size 0 :type (unsigned-byte 16))
  (inv-ratio-q16 0 :type (signed-byte 32))
  (fir-order 0 :type (unsigned-byte 8))
  (fir-fracs 0 :type (unsigned-byte 8))
  (fs-in-khz 0 :type (unsigned-byte 8))
  (fs-out-khz 0 :type (unsigned-byte 8))
  (input-delay 0 :type (unsigned-byte 8))
  (coefs 0 :type (unsigned-byte 16))     ; an offset in *SILK-S16*
  ;; down_FIR's work: the AR2 output of a batch (160 samples at most), after the FIR state
  (buf32 (make-array 196 :element-type '(signed-byte 32) :initial-element 0)
   :type (simple-array (signed-byte 32) (196))))

(defun rs-copy-state (to from)
  "the state of FROM into TO (dec_API.c copies the mid channel's resampler to a side channel that starts)"
  (declare (type silk-rs to from))
  (dotimes (i 6) (setf (aref (rs-siir to) i) (aref (rs-siir from) i)))
  (dotimes (i 36) (setf (aref (rs-sfir to) i) (aref (rs-sfir from) i)))
  (dotimes (i 8) (setf (aref (rs-sfir16 to) i) (aref (rs-sfir16 from) i)))
  (dotimes (i 48) (setf (aref (rs-delay-buf to) i) (aref (rs-delay-buf from) i)))
  (setf (rs-function to) (rs-function from) (rs-batch-size to) (rs-batch-size from)
        (rs-inv-ratio-q16 to) (rs-inv-ratio-q16 from) (rs-fir-order to) (rs-fir-order from)
        (rs-fir-fracs to) (rs-fir-fracs from) (rs-fs-in-khz to) (rs-fs-in-khz from)
        (rs-fs-out-khz to) (rs-fs-out-khz from) (rs-input-delay to) (rs-input-delay from)
        (rs-coefs to) (rs-coefs from)))

;; delay_matrix_dec: the delays of Table 54 in input samples, for 8, 12 and 16 kHz in (rows) and 8, 12, 16,
;; 24 and 48 kHz out
(declaim (type (simple-array (unsigned-byte 8) (15)) *rs-delay*))
(defparameter *rs-delay*
  (make-array 15 :element-type '(unsigned-byte 8) :initial-contents '(4 0 2 0 0  0 9 4 7 4  0 3 12 7 7)))

(defun rs-rate-id (r)
  "rateID: 8, 12, 16, 24 and 48 kHz as 0 to 4"
  (declare (type (unsigned-byte 32) r))
  (case r (8000 0) (12000 1) (16000 2) (24000 3) (t 4)))

(defun silk-resampler-init (s fs-in fs-out)
  "silk_resampler_init for the decoder: the state S cleared, for FS-IN (8, 12 or 16 kHz) to FS-OUT (8 to 48 kHz)"
  (declare (type silk-rs s) (type (unsigned-byte 32) fs-in fs-out))
  (dotimes (i 6) (setf (aref (rs-siir s) i) 0))
  (dotimes (i 36) (setf (aref (rs-sfir s) i) 0))
  (dotimes (i 8) (setf (aref (rs-sfir16 s) i) 0))
  (dotimes (i 48) (setf (aref (rs-delay-buf s) i) 0))
  (setf (rs-fir-order s) 0 (rs-fir-fracs s) 0 (rs-coefs s) 0
        (rs-input-delay s) (aref *rs-delay* (+ (* 5 (rs-rate-id fs-in)) (rs-rate-id fs-out)))
        (rs-fs-in-khz s) (truncate fs-in 1000)
        (rs-fs-out-khz s) (truncate fs-out 1000))
  (setf (rs-batch-size s) (* (rs-fs-in-khz s) 10))
  (let ((up2x 0))
    (declare (type (integer 0 1) up2x))
    (cond ((> fs-out fs-in)
           (if (= fs-out (* 2 fs-in))
               (setf (rs-function s) rs-up2-hq)
               (setf (rs-function s) rs-iir-fir up2x 1)))
          ((< fs-out fs-in)
           (setf (rs-function s) rs-down-fir)
           (cond ((= (* fs-out 4) (* fs-in 3))
                  (setf (rs-fir-fracs s) 3 (rs-fir-order s) rs-down-order-fir0 (rs-coefs s) silk-resampler-3-4-coefs))
                 ((= (* fs-out 3) (* fs-in 2))
                  (setf (rs-fir-fracs s) 2 (rs-fir-order s) rs-down-order-fir0 (rs-coefs s) silk-resampler-2-3-coefs))
                 (t     ; 1/2: the decoder's only other fall (16 to 8 kHz)
                  (setf (rs-fir-fracs s) 1 (rs-fir-order s) rs-down-order-fir1 (rs-coefs s) silk-resampler-1-2-coefs))))
          (t (setf (rs-function s) rs-copy)))
    ;; the ratio of input to output samples, in Q16, rounded up
    (let ((inv (ash (truncate (ash fs-in (+ 14 up2x)) fs-out) 2)))
      (declare (type (signed-byte 32) inv))
      (loop while (< (smulww inv fs-out) (ash fs-in up2x)) do (setq inv (+ inv 1)))
      (setf (rs-inv-ratio-q16 s) inv))))

;;; ---- the filters ------------------------------------------------------------------------

(defun rs-allpass (st i in32 coef third)
  "one all-pass section of up2_HQ on the state ST[I]: Y = in - S, X = SMULWB(Y, coef) (SMLAWB(Y, Y, coef) for
   the THIRD), S = in + X -> S + X"
  (declare (type (simple-array (signed-byte 32) (6)) st) (type (integer 0 5) i) (type (signed-byte 32) in32)
           (type (signed-byte 16) coef) (type (integer 0 1) third))
  (let* ((y (fit (signed-byte 32) (- in32 (aref st i))))
         (x (if (= third 1) (smlawb y y coef) (smulwb y coef)))
         (out (fit (signed-byte 32) (+ (aref st i) x))))
    (setf (aref st i) (fit (signed-byte 32) (+ in32 x)))
    out))

(defun rs-up2-hq (st pcm out in len)
  "silk_resampler_private_up2_HQ: LEN samples at IN to 2*LEN samples at OUT (both in PCM), with the six
   all-pass states ST (Q10): three sections for the even samples, three for the odd"
  (declare (type (simple-array (signed-byte 32) (6)) st) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) out in len))
  (dotimes (k len)
    (let ((in32 (ash (aref pcm (+ in k)) 10)))
      (dotimes (phase 2)
        (let* ((tab (if (= phase 0) silk-resampler-up2-hq-0 silk-resampler-up2-hq-1)) (s0 (* 3 phase))
               (o1 (rs-allpass st s0 in32 (aref *silk-s16* tab) 0))
               (o2 (rs-allpass st (+ s0 1) o1 (aref *silk-s16* (+ tab 1)) 0))
               (o3 (rs-allpass st (+ s0 2) o2 (aref *silk-s16* (+ tab 2)) 1)))
          (setf (aref pcm (+ out (* 2 k) phase)) (sat16 (rshift-round o3 10))))))))

(defun rs-iir-fir (s pcm out in in-len)
  "silk_resampler_private_IIR_FIR: twice the rate, then the 12-phase interpolation -> the output's new end"
  (declare (type silk-rs s) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) out in in-len))
  (let ((n 0) (o out) (at in) (left in-len) (inc (rs-inv-ratio-q16 s)))
    (declare (type (unsigned-byte 16) n o at left))
    (dotimes (i rs-order-fir-12) (setf (aref pcm (+ pcm-buf i)) (aref (rs-sfir16 s) i)))
    (loop
      (setq n (min left (rs-batch-size s)))
      (rs-up2-hq (rs-siir s) pcm (+ pcm-buf rs-order-fir-12) at n)
      ;; the interpolation over the 2x signal (silk_resampler_private_IIR_FIR_INTERPOL)
      (let ((max-index (ash n 17)) (index 0))
        (declare (type (signed-byte 32) max-index index))
        (loop while (< index max-index) do
          (let* ((ti (smulwb (logand index #xFFFF) 12))
                 (b (+ pcm-buf (ash index -16)))
                 (fa (+ silk-resampler-frac-fir-12 (* 4 ti)))
                 (fb (+ silk-resampler-frac-fir-12 (* 4 (- 11 ti))))
                 (res 0))
            (declare (type (signed-byte 32) res))
            (dotimes (j 4)
              (setq res (smlabb res (aref pcm (+ b j)) (aref *silk-s16* (+ fa j)))))
            (dotimes (j 4)
              (setq res (smlabb res (aref pcm (+ b 4 j)) (aref *silk-s16* (+ fb (- 3 j))))))
            (setf (aref pcm o) (sat16 (rshift-round res 15)))
            (setq o (+ o 1) index (+ index inc)))))
      (setq at (+ at n) left (- left n))
      (unless (> left 0) (return))
      (dotimes (i rs-order-fir-12) (setf (aref pcm (+ pcm-buf i)) (aref pcm (+ pcm-buf (* 2 n) i)))))
    (dotimes (i rs-order-fir-12) (setf (aref (rs-sfir16 s) i) (aref pcm (+ pcm-buf (* 2 n) i))))
    o))

(defun rs-down-fir (s pcm out in in-len)
  "silk_resampler_private_down_FIR: the AR2 filter, then the FIR interpolation -> the output's new end"
  (declare (type silk-rs s) (type (simple-array (signed-byte 16) (1980)) pcm)
           (type (unsigned-byte 16) out in in-len))
  (let* ((buf (rs-buf32 s)) (order (rs-fir-order s)) (fracs (rs-fir-fracs s))
         (coefs (rs-coefs s)) (fir (+ coefs 2)) (siir (rs-siir s))
         (n 0) (o out) (at in) (left in-len) (inc (rs-inv-ratio-q16 s)))
    (declare (type (unsigned-byte 16) n o at left))
    (dotimes (i order) (setf (aref buf i) (aref (rs-sfir s) i)))
    (loop
      (setq n (min left (rs-batch-size s)))
      ;; silk_resampler_private_AR2: the output in Q8
      (dotimes (k n)
        (let ((out32 (fit (signed-byte 32) (+ (aref siir 0) (ash (aref pcm (+ at k)) 8)))))
          (setf (aref buf (+ order k)) out32)
          (setq out32 (fit (signed-byte 32) (ash out32 2)))
          (setf (aref siir 0) (smlawb (aref siir 1) out32 (aref *silk-s16* coefs))
                (aref siir 1) (smulwb out32 (aref *silk-s16* (+ coefs 1))))))
      ;; silk_resampler_private_down_FIR_INTERPOL
      (let ((max-index (ash n 16)) (index 0))
        (declare (type (signed-byte 32) max-index index))
        (loop while (< index max-index) do
          (let ((b (ash index -16)) (res 0))
            (declare (type (signed-byte 32) res))
            (if (= order rs-down-order-fir0)
                (let* ((ii (smulwb (logand index #xFFFF) fracs))
                       (pa (+ fir (* 9 ii)))
                       (pb (+ fir (* 9 (- fracs 1 ii)))))
                  (dotimes (j 9)
                    (setq res (smlawb res (aref buf (+ b j)) (aref *silk-s16* (+ pa j)))))
                  (dotimes (j 9)
                    (setq res (smlawb res (aref buf (+ b (- 17 j))) (aref *silk-s16* (+ pb j))))))
                ;; RESAMPLER_DOWN_ORDER_FIR1: symmetric, 12 taps for 24 samples
                (dotimes (j 12)
                  (setq res (smlawb res (fit (signed-byte 32) (+ (aref buf (+ b j)) (aref buf (+ b (- 23 j)))))
                                    (aref *silk-s16* (+ fir j))))))
            (setf (aref pcm o) (sat16 (rshift-round res 6)))
            (setq o (+ o 1) index (+ index inc)))))
      (setq at (+ at n) left (- left n))
      ;; the reference goes on while more than one sample is left
      (unless (> left 1) (return))
      (dotimes (i order) (setf (aref buf i) (aref buf (+ n i)))))
    (dotimes (i order) (setf (aref (rs-sfir s) i) (aref buf (+ n i))))
    o))

(defun rs-run (s pcm out in len)
  "the state's resampler form over LEN samples at IN to OUT (both in PCM)"
  (declare (type silk-rs s) (type (simple-array (signed-byte 16) (1980)) pcm) (type (unsigned-byte 16) out in len))
  (case (rs-function s)
    (1 (rs-up2-hq (rs-siir s) pcm out in len))
    (2 (rs-iir-fir s pcm out in len))
    (3 (rs-down-fir s pcm out in len))
    (t (dotimes (i len) (setf (aref pcm (+ out i)) (aref pcm (+ in i))))))
  nil)

(defun silk-resampler (s pcm out in in-len)
  "silk_resampler: IN-LEN samples at IN (at least 1 ms) to OUT (both in PCM), delayed by the state's delay: first
   the 1 ms of the delay buffer, then the rest"
  (declare (type silk-rs s) (type (simple-array (signed-byte 16) (1980)) pcm) (type (unsigned-byte 16) out in in-len))
  (let* ((fs-in (rs-fs-in-khz s)) (delay (rs-input-delay s)) (n (- fs-in delay)) (db (rs-delay-buf s)))
    (dotimes (i n) (setf (aref db (+ delay i)) (aref pcm (+ in i))))
    (dotimes (i fs-in) (setf (aref pcm (+ pcm-delay i)) (aref db i)))
    (rs-run s pcm out pcm-delay fs-in)
    (rs-run s pcm (+ out (rs-fs-out-khz s)) (+ in n) (- in-len fs-in))
    (dotimes (i delay) (setf (aref db i) (aref pcm (+ in (- in-len delay) i))))))
