;;;; celtnrg.lisp - the energy envelope of a CELT frame ([RFC6716] 4.3.2).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The energy of each band is a log value in Q10 (DB_SHIFT, 1.0 is a
;;;; factor of 2 in amplitude), relative to the band's mean (eMeans). It
;;;; comes in three parts:
;;;;
;;;; - the coarse energy (4.3.2.1), in steps of 6 dB: a Laplace-coded
;;;;   residual of a prediction in time (from the frame before, by pred_coef
;;;;   of LM, none in an intra frame) and in frequency (from the band below,
;;;;   by beta_coef or beta_intra). With few bits left, the residual has a
;;;;   small table, then one bit, then the value -1. RFC 8251 section 8 keeps
;;;;   the sum of the prediction at -28 dB or more;
;;;; - the fine energy (4.3.2.2), the raw bits that the allocation gives
;;;;   each band;
;;;; - one more raw bit for each band and channel while bits are left after
;;;;   the shapes, the bands of priority 0 first.
;;;;
;;;; The reference is unquant_coarse_energy, unquant_fine_energy and
;;;; unquant_energy_finalise of celt/quant_bands.c, and ec_laplace_decode
;;;; of celt/laplace.c, in Appendix A with RFC 8251 section 8.

(in-package :lib.opus)

(defconstant laplace-minp 1)            ; LAPLACE_MINP, 1 << LAPLACE_LOG_MINP
(defconstant laplace-nmin 16)
(defconstant celt-beta-intra 4915)      ; beta_intra, Q15

(defun ec-laplace-get-freq1 (fs0 decay)
  "ec_laplace_get_freq1: the frequency of the value 1 for the frequency FS0 of 0 and the DECAY (Q14)"
  (declare (type (unsigned-byte 15) fs0 decay))
  (let ((ft (- 32768 (* laplace-minp 2 laplace-nmin) fs0)))
    (ash (* ft (- 16384 decay)) -15)))

(defun ec-laplace-decode (ec fs decay)
  "4.3.2.1 ec_laplace_decode: a value of the Laplace distribution with the frequency FS of 0 and the DECAY"
  (declare (type ec ec) (type (unsigned-byte 32) fs decay))
  (let ((fm (ec-decode-bin ec 15)) (fl 0) (val 0))
    (declare (type (unsigned-byte 32) fm fl) (type (signed-byte 32) val))
    (when (>= fm fs)
      (setq val 1 fl fs fs (+ (ec-laplace-get-freq1 fs decay) laplace-minp))
      ;; the decaying part of the distribution
      (loop while (and (> fs laplace-minp) (>= fm (+ fl (* 2 fs)))) do
        (setq fs (* 2 fs) fl (+ fl fs)
              fs (+ (ash (* (- fs (* 2 laplace-minp)) decay) -15) laplace-minp)
              val (+ val 1)))
      ;; beyond it, each value has the frequency LAPLACE_MINP
      (when (<= fs laplace-minp)
        (let ((di (ash (- fm fl) -1)))
          (setq val (+ val di) fl (+ fl (* 2 di laplace-minp)))))
      (if (< fm (+ fl fs))
          (setq val (- val))
          (setq fl (+ fl fs))))
    (ec-dec-update ec fl (min (+ fl fs) 32768) 32768)
    val))

(defun celt-unquant-coarse-energy (cl ec start end c lm)
  "4.3.2.1 unquant_coarse_energy: the coarse energy of the bands START to END of C channels, into OLD-BAND-E"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (integer 1 2) c)
           (type (integer 0 3) lm))
  (let* ((old (cl-old-band-e cl)) (intra (cl-intra cl))
         (model (+ celt-e-prob-model (* 84 lm) (* 42 intra)))
         (coef (if (= intra 1) 0 (aref *celt-s16* (+ celt-pred-coef lm))))
         (beta (if (= intra 1) celt-beta-intra (aref *celt-s16* (+ celt-beta-coef lm))))
         (budget (* 8 (ec-storage ec)))
         (prev0 0) (prev1 0))
    (declare (type (signed-byte 32) budget prev0 prev1) (type (signed-byte 16) coef beta))
    (loop for i from start below end do
      (dotimes (ch c)
        (let* ((tell (ec-tell ec))
               (qi (cond ((>= (- budget tell) 15)
                          (let ((pi2 (* 2 (min i 20))))
                            (ec-laplace-decode ec (ash (aref *celt-u8* (+ model pi2)) 7)
                                               (ash (aref *celt-u8* (+ model pi2 1)) 6))))
                         ((>= (- budget tell) 2)
                          (let ((s (celt-icdf ec celt-small-energy-icdf 2)))
                            (logxor (ash s -1) (- (logand s 1)))))
                         ((>= (- budget tell) 1) (- (ec-dec-bit-logp ec 1)))
                         (t -1)))
               (q (ash qi db-shift))
               (k (+ i (* ch celt-nb-ebands)))
               (prev (if (= ch 0) prev0 prev1))
               (o (max (* -9 1024) (aref old k)))
               (tmp (max (* -28 (ash 1 (+ db-shift 7)))
                         (+ (pshr32 (mult16-16 coef o) 8) prev (ash q 7)))))
          (declare (type (signed-byte 32) tell qi q prev tmp))
          (setf (aref old k) (fit s16 (pshr32 tmp 7)))
          (let ((np (- (+ prev (ash q 7)) (mult16-16 beta (fit s16 (pshr32 q 8))))))
            (if (= ch 0) (setq prev0 np) (setq prev1 np))))))))

(defun celt-unquant-fine-energy (cl ec start end c)
  "4.3.2.2 unquant_fine_energy: FINE-QUANT raw bits more for each band and channel"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (integer 1 2) c))
  (let ((old (cl-old-band-e cl)) (fq (cl-fine-quant cl)))
    (loop for i from start below end do
      (when (> (aref fq i) 0)
        (dotimes (ch c)
          (let* ((q2 (ec-dec-bits ec (aref fq i)))
                 (offset (- (ash (+ (ash q2 db-shift) 512) (- (aref fq i))) 512))
                 (k (+ i (* ch celt-nb-ebands))))
            (setf (aref old k) (fit s16 (+ (aref old k) offset)))))))))

(defun celt-unquant-energy-finalise (cl ec start end bits-left c)
  "4.3.2.2 unquant_energy_finalise: one raw bit more for a band and channel while BITS-LEFT allows,
   priority 0 first"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (signed-byte 32) bits-left)
           (type (integer 1 2) c))
  (let ((old (cl-old-band-e cl)) (fq (cl-fine-quant cl)) (fp (cl-fine-priority cl)))
    (dotimes (prio 2)
      (loop for i from start below end while (>= bits-left c) do
        (when (and (< (aref fq i) max-fine-bits) (= (aref fp i) prio))
          (dotimes (ch c)
            (let* ((q2 (ec-dec-bits ec 1))
                   (offset (ash (- (ash q2 db-shift) 512) (- (+ (aref fq i) 1))))
                   (k (+ i (* ch celt-nb-ebands))))
              (setf (aref old k) (fit s16 (+ (aref old k) offset)))
              (setq bits-left (- bits-left 1)))))))))
