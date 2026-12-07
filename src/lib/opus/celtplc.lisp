;;;; celtplc.lisp - the concealment of a CELT frame ([RFC6716] 4.4).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The decoder conceals a CELT frame only for a change between CELT-only
;;;; and SILK or hybrid that has no redundant frame (4.5.2): the frame
;;;; before is extended by 2.5 or 5 ms, and opusdec.lisp fades it into the
;;;; new frame. A lost packet is still refused (README.md).
;;;;
;;;; A CELT-only frame before is extended from its pitch (4.4.2 of the
;;;; reference's celt_decode_lost): the pitch of the last 1024 samples (a
;;;; search at a quarter and at half the rate, on the signal low-passed and
;;;; whitened), an LPC filter of order 24 of each channel, the residual of
;;;; the last period repeated with its decay, the LPC synthesis, and the
;;;; MDCT overlap made again for the next frame with the post-filter. The
;;;; CELT part of a hybrid frame before is extended with noise (the bands
;;;; from 17, at their energies 1.5 dB lower).
;;;;
;;;; The reference is celt_decode_lost (celt/celt.c), pitch_downsample,
;;;; pitch_search and find_best_pitch (pitch.c), and _celt_lpc, celt_fir,
;;;; celt_iir and _celt_autocorr (celt_lpc.c) of Appendix A, in the
;;;; fixed-point build.

(in-package :lib.opus)

(defconstant celt-lpc-order 24)

;;; the work of the pitch search and the LPC in NRM (free while a frame is concealed): the low-passed signal and
;;; then a channel's excitation, the signals at a quarter of the rate, the windowed copy of _celt_autocorr and the
;;; filter memory of celt_fir and celt_iir
(defconstant plc-buf 0)
(defconstant plc-x4 1024)
(defconstant plc-y4 1356)
(defconstant plc-xx 1856)
(defconstant plc-mem 2880)
;;; in IMDCT-X: the correlations of the pitch search, the autocorrelation and the LPC of _celt_lpc (Q24 there)
(defconstant plc-xcorr 0)
(defconstant plc-ac 320)
(defconstant plc-lpc32 352)
;;; in LPC: the LPC filter of each channel (24 each), then the 4 taps of pitch_downsample
(defconstant plc-lpc4 48)

(defmacro xw (cl k) `(aref (cl-imdct-x ,cl) ,k))

(defun celt-autocorr (cl x n lag overlap)
  "_celt_autocorr: the autocorrelation of lags 0 to LAG of the N values at X of NRM, the first and last OVERLAP
   windowed, scaled to keep in 32 bits, into IMDCT-X from PLC-AC"
  (declare (type celt cl) (type (signed-byte 32) x n lag overlap))
  (dotimes (i n) (setf (nrm cl (+ plc-xx i)) (nrm cl (+ x i))))
  (dotimes (i overlap)
    (setf (nrm cl (+ plc-xx i)) (fit s16 (mult16-16-q15 (nrm cl (+ x i)) (window i)))
          (nrm cl (+ plc-xx (- n i 1))) (fit s16 (mult16-16-q15 (nrm cl (+ x (- n i 1))) (window i)))))
  (let ((ac0 0))
    (declare (type s32 ac0))
    (dotimes (i n) (setq ac0 (fit s32 (+ ac0 (ash (mult16-16 (nrm cl (+ plc-xx i)) (nrm cl (+ plc-xx i))) -9)))))
    (setq ac0 (fit s32 (+ ac0 1 n)))
    (let ((shift (truncate (+ (- (celt-ilog2 ac0) 30 -10) 1) 2)))
      (dotimes (i n) (setf (nrm cl (+ plc-xx i)) (fit s16 (vshr32 (nrm cl (+ plc-xx i)) shift))))))
  (loop for l from lag downto 0 do
    (let ((d 0))
      (declare (type s32 d))
      (loop for i from l below n do
        (setq d (fit s32 (+ d (* (nrm cl (+ plc-xx i)) (nrm cl (+ plc-xx (- i l))))))))
      (setf (xw cl (+ plc-ac l)) d)))
  (setf (xw cl plc-ac) (fit s32 (+ (xw cl plc-ac) 10))))

(defun celt-ac-window (cl p)
  "the noise floor (-40 dB) and the lag window on the autocorrelation of lags 0 to P"
  (declare (type celt cl) (type (integer 1 24) p))
  (setf (xw cl plc-ac) (fit s32 (+ (xw cl plc-ac) (ash (xw cl plc-ac) -13))))
  (loop for i from 1 to p do
    (setf (xw cl (+ plc-ac i)) (fit s32 (- (xw cl (+ plc-ac i)) (mult16-32-q15 (* 2 i i) (xw cl (+ plc-ac i))))))))

(defun celt-lpc (cl out p)
  "_celt_lpc: the P coefficients of the LPC filter (Q12) of the autocorrelation at PLC-AC, by Levinson-Durbin,
   into LPC from OUT"
  (declare (type celt cl) (type (signed-byte 32) out) (type (integer 1 24) p))
  (let ((err (xw cl plc-ac)))
    (declare (type s32 err))
    (dotimes (i p) (setf (xw cl (+ plc-lpc32 i)) 0))
    (when (/= err 0)
      (let ((i 0))
       (declare (type (signed-byte 32) i))
       (loop
        (unless (< i p) (return))
        (let ((rr 0))
          (declare (type s32 rr))
          (dotimes (j i)
            (setq rr (add32 rr (mult32-32-q31 (xw cl (+ plc-lpc32 j)) (xw cl (+ plc-ac (- i j)))))))
          (setq rr (add32 rr (ash (xw cl (+ plc-ac i 1)) -3)))
          (let ((r (fit s32 (- (frac-div32 (shl32 rr 3) err)))))
            (declare (type s32 r))
            (setf (xw cl (+ plc-lpc32 i)) (ash r -3))
            (dotimes (j (ash (+ i 1) -1))
              (let ((tmp1 (xw cl (+ plc-lpc32 j))) (tmp2 (xw cl (+ plc-lpc32 (- i 1 j)))))
                (setf (xw cl (+ plc-lpc32 j)) (add32 tmp1 (mult32-32-q31 r tmp2))
                      (xw cl (+ plc-lpc32 (- i 1 j))) (add32 tmp2 (mult32-32-q31 r tmp1)))))
            (setq err (sub32 err (mult32-32-q31 (mult32-32-q31 r r) err)))))
        ;; 30 dB of gain is enough
        (when (< err (ash (xw cl plc-ac) -10)) (return))
        (setq i (+ i 1))))))
  (dotimes (i p) (setf (aref (cl-lpc cl) (+ out i)) (round16 (xw cl (+ plc-lpc32 i)) 16))))

(defun celt-fir (cl x num n ord)
  "celt_fir in place on the N values at X of NRM: the FIR filter of the ORD taps of LPC at NUM (Q12), its memory
   at PLC-MEM"
  (declare (type celt cl) (type (signed-byte 32) x num n) (type (integer 1 24) ord))
  (dotimes (i n)
    (let* ((xi (nrm cl (+ x i))) (sum (shl32 xi sig-shift)))
      (declare (type s16 xi) (type s32 sum))
      (dotimes (j ord)
        (setq sum (add32 sum (mult16-16 (aref (cl-lpc cl) (+ num j)) (nrm cl (+ plc-mem j))))))
      (loop for j from (- ord 1) downto 1 do (setf (nrm cl (+ plc-mem j)) (nrm cl (+ plc-mem (- j 1)))))
      (setf (nrm cl plc-mem) xi
            (nrm cl (+ x i)) (round16 sum sig-shift)))))

(defun celt-iir (cl num n)
  "celt_iir in place on the first N values of FREQ: the all-pole filter of the 24 taps of LPC at NUM (Q12), its
   memory at PLC-MEM"
  (declare (type celt cl) (type (signed-byte 32) num n))
  (let ((e (cl-freq cl)))
    (dotimes (i n)
      (let ((sum (aref e i)))
        (declare (type s32 sum))
        (dotimes (j celt-lpc-order)
          (setq sum (sub32 sum (mult16-16 (aref (cl-lpc cl) (+ num j)) (nrm cl (+ plc-mem j))))))
        (loop for j from (- celt-lpc-order 1) downto 1 do (setf (nrm cl (+ plc-mem j)) (nrm cl (+ plc-mem (- j 1)))))
        (setf (nrm cl plc-mem) (round16 sum sig-shift)
              (aref e i) sum)))))

;;; ---- the pitch -------------------------------------------------------------------------------

(defun celt-pitch-downsample (cl cc)
  "pitch_downsample: the 2048 samples of DECODE-MEM of each channel, summed, at half the rate and Q15 into NRM
   at PLC-BUF, then whitened by a filter of order 4 and low-passed"
  (declare (type celt cl) (type (integer 1 2) cc))
  (let ((x (cl-decode-mem cl)) (lpc (cl-lpc cl)))
    (dotimes (c cc)
      (let ((b (* c decode-mem-ch)))
        (declare (type (signed-byte 32) b))
        (loop for i from 1 below 1024 do
          (let ((v (ash (ash (+ (ash (+ (aref x (+ b (* 2 i) -1)) (aref x (+ b (* 2 i) 1))) -1) (aref x (+ b (* 2 i))))
                             -1)
                        (- (+ sig-shift 3)))))
            (setf (nrm cl (+ plc-buf i)) (fit s16 (if (= c 0) v (+ (nrm cl (+ plc-buf i)) v))))))
        (let ((v (ash (ash (+ (ash (aref x (+ b 1)) -1) (aref x b)) -1) (- (+ sig-shift 3)))))
          (setf (nrm cl plc-buf) (fit s16 (if (= c 0) v (+ (nrm cl plc-buf) v)))))))
    (celt-autocorr cl plc-buf 1024 4 0)
    (celt-ac-window cl 4)
    (celt-lpc cl plc-lpc4 4)
    (let ((tmp 32767))
      (declare (type s16 tmp))
      (dotimes (i 4)
        (setq tmp (fit s16 (mult16-16-q15 29491 tmp)))       ; QCONST16(.9f, 15)
        (setf (aref lpc (+ plc-lpc4 i)) (fit s16 (mult16-16-q15 (aref lpc (+ plc-lpc4 i)) tmp)))))
    (dotimes (i 4) (setf (nrm cl (+ plc-mem i)) 0))
    (celt-fir cl plc-buf plc-lpc4 1024 4)
    (setf (nrm cl plc-mem) 0 (aref lpc plc-lpc4) 3277)       ; QCONST16(.8f, 12)
    (celt-fir cl plc-buf plc-lpc4 1024 1)))

(defun celt-find-best-pitch (cl y len max-pitch yshift maxcorr)
  "find_best_pitch: the two lags of the highest normalized correlation in IMDCT-X from PLC-XCORR, against the LEN
   values from Y of NRM, into PITCH-BEST"
  (declare (type celt cl) (type (signed-byte 32) y len max-pitch) (type (integer 0 30) yshift)
           (type (integer 1 #x7FFFFFFF) maxcorr))
  (let ((syy 1) (xshift (- (celt-ilog2 maxcorr) 14)) (best (cl-pitch-best cl))
        (num0 -1) (num1 -1) (den0 0) (den1 0))
    (declare (type s32 syy den0 den1) (type s16 num0 num1) (type (signed-byte 32) xshift))
    (setf (aref best 0) 0 (aref best 1) 1)
    (dotimes (j len) (setq syy (mac16-16 syy (nrm cl (+ y j)) (nrm cl (+ y j)))))
    (dotimes (i max-pitch)
      (let ((xc (xw cl (+ plc-xcorr i))))
        (declare (type s32 xc))
        (when (> xc 0)
          (let* ((x16 (extract16 (vshr32 xc xshift))) (num (fit s16 (mult16-16-q15 x16 x16))))
            (declare (type s16 x16 num))
            (when (> (mult16-32-q15 num den1) (mult16-32-q15 num1 syy))
              (if (> (mult16-32-q15 num den0) (mult16-32-q15 num0 syy))
                  (setf num1 num0 den1 den0 (aref best 1) (aref best 0) num0 num den0 syy (aref best 0) i)
                  (setf num1 num den1 syy (aref best 1) i))))))
      (setq syy (fit s32 (+ syy (- (ash (mult16-16 (nrm cl (+ y i len)) (nrm cl (+ y i len))) (- yshift))
                                   (ash (mult16-16 (nrm cl (+ y i)) (nrm cl (+ y i))) (- yshift))))))
      (setq syy (max 1 syy)))))

(defun celt-pitch-search (cl)
  "pitch_search of the low-passed signal at PLC-BUF from 360 (1328 values) in itself, lags 0 to 619 -> the lag"
  (declare (type celt cl))
  (let ((len 1328) (max-pitch 620) (x 360) (shift 0) (maxcorr 1) (best (cl-pitch-best cl)) (maxabs 0))
    (declare (type (signed-byte 32) len max-pitch x shift maxabs) (type s32 maxcorr))
    ;; a quarter of the rate, scaled to 12 bits
    (dotimes (j (ash len -2)) (setf (nrm cl (+ plc-x4 j)) (nrm cl (+ plc-buf x (* 2 j)))))
    (dotimes (j (ash (+ len max-pitch) -2)) (setf (nrm cl (+ plc-y4 j)) (nrm cl (+ plc-buf (* 2 j)))))
    (dotimes (j (ash len -2)) (setq maxabs (max maxabs (abs (nrm cl (+ plc-x4 j))))))
    (dotimes (j (ash (+ len max-pitch) -2)) (setq maxabs (max maxabs (abs (nrm cl (+ plc-y4 j))))))
    (setq shift (- (celt-ilog2 (max 1 (fit s16 maxabs))) 11))
    (if (> shift 0)
        (progn
          (dotimes (j (ash len -2)) (setf (nrm cl (+ plc-x4 j)) (ash (nrm cl (+ plc-x4 j)) (- shift))))
          (dotimes (j (ash (+ len max-pitch) -2)) (setf (nrm cl (+ plc-y4 j)) (ash (nrm cl (+ plc-y4 j)) (- shift))))
          (setq shift (* 2 shift)))
        (setq shift 0))
    ;; the coarse search
    (dotimes (i (ash max-pitch -2))
      (let ((sum 0))
        (declare (type s32 sum))
        (dotimes (j (ash len -2)) (setq sum (mac16-16 sum (nrm cl (+ plc-x4 j)) (nrm cl (+ plc-y4 i j)))))
        (setf (xw cl (+ plc-xcorr i)) (max -1 sum))
        (setq maxcorr (max maxcorr sum))))
    (celt-find-best-pitch cl plc-y4 (ash len -2) (ash max-pitch -2) 0 maxcorr)
    ;; the finer search, near the two best lags only
    (setq maxcorr 1)
    (dotimes (i (ash max-pitch -1))
      (setf (xw cl (+ plc-xcorr i)) 0)
      (unless (and (> (abs (- i (* 2 (aref best 0)))) 2) (> (abs (- i (* 2 (aref best 1)))) 2))
        (let ((sum 0))
          (declare (type s32 sum))
          (dotimes (j (ash len -1))
            (setq sum (add32 sum (ash (mult16-16 (nrm cl (+ plc-buf x j)) (nrm cl (+ plc-buf i j))) (- shift)))))
          (setf (xw cl (+ plc-xcorr i)) (max -1 sum))
          (setq maxcorr (max maxcorr sum)))))
    (celt-find-best-pitch cl plc-buf (ash len -1) (ash max-pitch -1) shift maxcorr)
    ;; the pseudo-interpolation
    (let ((b0 (aref best 0)) (offset 0))
      (declare (type (signed-byte 32) b0 offset))
      (when (and (> b0 0) (< b0 (- (ash max-pitch -1) 1)))
        (let ((a (xw cl (+ plc-xcorr b0 -1))) (b (xw cl (+ plc-xcorr b0))) (c (xw cl (+ plc-xcorr b0 1))))
          (declare (type s32 a b c))
          (cond ((> (- c a) (mult16-32-q15 22938 (fit s32 (- b a)))) (setq offset 1))      ; QCONST16(.7f, 15)
                ((> (- a c) (mult16-32-q15 22938 (fit s32 (- b c)))) (setq offset -1)))))
      (- (* 2 b0) offset))))

;;; ---- the concealed frame ---------------------------------------------------------------------

(defun celt-comb-plain (cl y t0 n g tapset descending)
  "comb_filter with no cross-fade: the filter of the period T0, the gain G and TAPSET in place on the N samples at Y
   of DECODE-MEM, from the first sample, or from the last when DESCENDING is 1 (then each sample is filtered from
   the samples before the filter, as comb_filter into another array)"
  (declare (type celt cl) (type (signed-byte 32) y t0 n) (type s16 g) (type (integer 0 2) tapset)
           (type (unsigned-byte 1) descending))
  ;; a gain of 0 changes nothing (and a period of 0 then reads past the samples)
  (unless (= g 0)
    (let ((x (cl-decode-mem cl))
          (g0 (fit s16 (mult16-16-q15 g (aref *comb-gains* (* 3 tapset)))))
          (g1 (fit s16 (mult16-16-q15 g (aref *comb-gains* (+ (* 3 tapset) 1)))))
          (g2 (fit s16 (mult16-16-q15 g (aref *comb-gains* (+ (* 3 tapset) 2))))))
      (declare (type s16 g0 g1 g2))
      (dotimes (ii n)
        (let ((k (+ y (if (= descending 1) (- n ii 1) ii))))
          (declare (type (signed-byte 32) k))
          (setf (aref x k)
                (fit s32 (+ (aref x k)
                            (mult16-32-q15 g0 (aref x (- k t0)))
                            (mult16-32-q15 g1 (aref x (- k t0 1)))
                            (mult16-32-q15 g1 (aref x (+ (- k t0) 1)))
                            (mult16-32-q15 g2 (aref x (- k t0 2)))
                            (mult16-32-q15 g2 (aref x (+ (- k t0) 2)))))))))))

(defun celt-plc-noise (cl n lm cc)
  "the noise of a concealed frame of a hybrid stream: the bands from START at their energies 1.5 dB (0.5 dB after
   the first loss) lower, or at the background's after 5 losses, through the inverse MDCT into the last N samples
   of each channel of DECODE-MEM"
  (declare (type celt cl) (type (signed-byte 32) n) (type (integer 0 3) lm) (type (integer 1 2) cc))
  (let ((start (cl-start cl)) (end (cl-end cl)) (freq (cl-freq cl)) (seed (cl-rng cl)))
    (declare (type (unsigned-byte 32) seed))
    (if (>= (cl-loss-count cl) 5)
        (celt-log2-amp cl start end cc 1)
        (let ((decay (if (= (cl-loss-count cl) 0) 1536 512)))      ; QCONST16(1.5f or .5f, DB_SHIFT)
          (dotimes (c cc)
            (loop for i from start below end do
              (let ((k (+ (* c celt-nb-ebands) i)))
                (setf (aref (cl-old-band-e cl) k) (fit s16 (- (aref (cl-old-band-e cl) k) decay))))))
          (celt-log2-amp cl start end cc 0)))
    (dotimes (c cc)
      (let ((xc (+ nrm-x (* c n))))
        (declare (type (signed-byte 32) xc))
        (dotimes (i (ash (ebands start) lm)) (setf (nrm cl (+ xc i)) 0))
        (loop for i from start below celt-nb-ebands do
          (let ((boffs (+ xc (ash (ebands i) lm))) (blen (ash (- (ebands (+ i 1)) (ebands i)) lm)))
            (declare (type (signed-byte 32) boffs blen))
            (dotimes (j blen)
              (setq seed (celt-lcg-rand seed))
              (setf (nrm cl (+ boffs j)) (ash (sext 32 seed) -20)))
            (celt-renormalise cl boffs blen 32767)))
        (loop for i from (ash (ebands end) lm) below n do (setf (nrm cl (+ xc i)) 0))))
    (setf (cl-rng cl) seed)
    (celt-denormalise cl celt-nb-ebands cc (ash 1 lm) n)
    (let ((bound (ash (ebands (min end celt-nb-ebands)) lm)))
      (declare (type (signed-byte 32) bound))
      (when (/= (cl-downsample cl) 1) (setq bound (min bound (truncate n (cl-downsample cl)))))
      (dotimes (c cc)
        (dotimes (i (ash (ebands start) lm)) (setf (aref freq (+ (* c n) i)) 0))
        (loop for i from bound below n do (setf (aref freq (+ (* c n) i)) 0))))
    (celt-inv-mdcts cl 0 cc lm)))

(defun celt-plc-pitch (cl n cc)
  "the concealed frame of a CELT-only stream from its pitch: each channel's last period repeated with its decay
   through its LPC filter, into the last N samples of DECODE-MEM, with the MDCT overlap for the next frame"
  (declare (type celt cl) (type (signed-byte 32) n) (type (integer 1 2) cc))
  (let ((mem (cl-decode-mem cl)) (e (cl-freq cl)) (fade 32767) (pitch 0) (len (+ n celt-overlap)))
    (declare (type s16 fade) (type (signed-byte 32) pitch len))
    (if (= (cl-loss-count cl) 0)
        (progn
          (celt-pitch-downsample cl cc)
          ;; a lag from 100 (480 Hz) to 720 samples (67 Hz)
          (setq pitch (- 720 (celt-pitch-search cl)))
          (setf (cl-last-pitch-index cl) pitch))
        (setq pitch (cl-last-pitch-index cl) fade 26214))           ; QCONST16(.8f, 15)
    (dotimes (c cc)
      ;; OUT_MEM: the last 1024 samples of the channel and the overlap after them
      (let ((out (+ (* c decode-mem-ch) (- decode-buffer-size celt-max-period)))
            (lpc-at (* c celt-lpc-order)) (offset (- celt-max-period pitch)) (decay 0) (s1 0))
        (declare (type (signed-byte 32) out lpc-at offset) (type s16 decay) (type s32 s1))
        (dotimes (i celt-max-period) (setf (nrm cl (+ plc-buf i)) (round16 (aref mem (+ out i)) sig-shift)))
        (when (= (cl-loss-count cl) 0)
          (celt-autocorr cl plc-buf celt-max-period celt-lpc-order celt-overlap)
          (celt-ac-window cl celt-lpc-order)
          (celt-lpc cl lpc-at celt-lpc-order))
        ;; the excitation: the samples whitened
        (dotimes (i celt-lpc-order)
          (setf (nrm cl (+ plc-mem i)) (round16 (aref mem (+ out celt-max-period -1 (- i))) sig-shift)))
        (celt-fir cl plc-buf lpc-at celt-max-period celt-lpc-order)
        ;; the decay of the last period against the period before
        (let ((e1 1) (e2 1) (period (min pitch (ash celt-max-period -1))))
          (declare (type s32 e1 e2) (type (signed-byte 32) period))
          (dotimes (i period)
            (let ((a (nrm cl (+ plc-buf (- celt-max-period period) i)))
                  (b (nrm cl (+ plc-buf (- celt-max-period (* 2 period)) i))))
              (setq e1 (add32 e1 (ash (mult16-16 a a) -8)) e2 (add32 e2 (ash (mult16-16 b b) -8)))))
          (setq e1 (min e1 e2))
          (setq decay (fit s16 (celt-sqrt (frac-div32 (ash e1 -1) e2)))))
        ;; the last period repeated, the decay squared at each repeat
        (dotimes (i (+ len celt-overlap))
          (when (>= (+ offset i) celt-max-period)
            (setq offset (- offset pitch) decay (fit s16 (mult16-16-q15 decay decay))))
          (setf (aref e i) (shl32 (mult16-16-q15 decay (nrm cl (+ plc-buf offset i))) sig-shift))
          (let ((tmp (round16 (aref mem (+ out offset i)) sig-shift)))
            (setq s1 (add32 s1 (ash (mult16-16 tmp tmp) -8)))))
        (dotimes (i celt-lpc-order)
          (setf (nrm cl (+ plc-mem i)) (round16 (aref mem (+ out celt-max-period -1 (- i))) sig-shift)))
        (dotimes (i (+ len celt-overlap)) (setf (aref e i) (mult16-32-q15 fade (aref e i))))
        (celt-iir cl lpc-at (+ len celt-overlap))
        ;; no louder than the samples it repeats: an "explosion" gives silence
        (let ((s2 0))
          (declare (type s32 s2))
          (dotimes (i (+ len celt-overlap))
            (let ((tmp (round16 (aref e i) sig-shift))) (setq s2 (add32 s2 (ash (mult16-16 tmp tmp) -8)))))
          (cond ((not (> s1 (ash s2 -2)))
                 (dotimes (i (+ len celt-overlap)) (setf (aref e i) 0)))
                ((< s1 s2)
                 (let ((ratio (fit s16 (celt-sqrt (frac-div32 (+ (ash s1 -1) 1) (+ s2 1))))))
                   (dotimes (i (+ len celt-overlap)) (setf (aref e i) (mult16-32-q15 ratio (aref e i))))))))
        ;; the post-filter on the MDCT overlap of the frame before, then the samples move back by N
        (celt-comb-plain cl (+ out celt-max-period) (cl-pf-period cl) celt-overlap (cl-pf-gain cl) (cl-pf-tapset cl) 0)
        (dotimes (i (- (+ celt-max-period celt-overlap) n)) (setf (aref mem (+ out i)) (aref mem (+ out n i))))
        ;; the TDAC of the concealed samples, so that they blend with the frames before and after
        (dotimes (i (ash celt-overlap -1))
          (let ((tmp (add32 (mult16-32-q15 (window i) (aref e (- (+ n celt-overlap) 1 i)))
                            (mult16-32-q15 (window (- celt-overlap i 1)) (aref e (+ n i))))))
            (setf (aref mem (+ out celt-max-period i)) (mult16-32-q15 (window (- celt-overlap i 1)) tmp)
                  (aref mem (+ out celt-max-period (- celt-overlap i 1))) (mult16-32-q15 (window i) tmp))))
        (dotimes (i n) (setf (aref mem (+ out (- celt-max-period n) i)) (aref e i)))
        ;; the pre-filter on the overlap for the next frame, whose post-filter undoes it
        (celt-comb-plain cl (+ out celt-max-period) (cl-pf-period cl) celt-overlap (fit s16 (- (cl-pf-gain cl)))
                         (cl-pf-tapset cl) 1)))))

(defun celt-decode-lost (cl frame-size pcm at)
  "celt_decode_lost: a concealed frame of FRAME-SIZE samples at the output rate, into PCM from AT, interleaved
   -> FRAME-SIZE, or an error"
  (declare (type celt cl) (type (unsigned-byte 32) frame-size)
           (type (simple-array (signed-byte 16) (2880)) pcm) (type (signed-byte 32) at))
  (let ((n (* frame-size (cl-downsample cl))) (lm -1) (cc (cl-channels cl)))
    (declare (type (signed-byte 32) lm))
    (dotimes (l (+ celt-max-lm 1))
      (when (and (< lm 0) (= (ash celt-short-mdct-size l) n)) (setq lm l)))
    (when (< lm 0) (return-from celt-decode-lost opus-e-bad-arg))
    (if (or (>= (cl-loss-count cl) 5) (/= (cl-start cl) 0))
        (celt-plc-noise cl n lm cc)
        (celt-plc-pitch cl n cc))
    (celt-deemphasis cl n cc pcm at)
    (setf (cl-loss-count cl) (+ (cl-loss-count cl) 1))
    frame-size))
