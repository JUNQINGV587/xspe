;;;; celtpvq.lisp - the shapes of the bands of a CELT frame ([RFC6716] 4.3.4).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The shape of a band is a unit vector. A band with few bits is one PVQ
;;;; codeword: K pulses over the N bins, an index below V(N,K) (4.3.4.1,
;;;; 4.3.4.2). A band with more bits than one codeword can use splits in two
;;;; halves, and a stereo band splits into mid and side: the angle theta
;;;; between the halves is coded (4.3.4.4), its cosine (bitexact_cos)
;;;; divides the bits between the halves, and each half is a band again.
;;;; TF changes (4.3.4.5) change the time and frequency resolution before
;;;; the split, which changes the blocks B of the band. Stereo is mid and
;;;; side, intensity (above the intensity band, one sign bit at most) or
;;;; dual (two mono bands, below the intensity band).
;;;;
;;;; This step reads the symbols of the shapes, so that the final range is
;;;; exact: the angles, the codewords (decoded to pulses), the sign bits of
;;;; the bands of one bin, and the bits that each part uses. The vectors
;;;; (normalization, spreading, the Haar and Hadamard transforms, folding
;;;; and the stereo merge) come with the synthesis in the next step.
;;;;
;;;; The reference is quant_all_bands, quant_band, compute_qn, bitexact_cos
;;;; and bitexact_log2tan of celt/bands.c, alg_unquant of celt/vq.c, and
;;;; decode_pulses of celt/cwrs.c (the row of U(N,K) by unext and the
;;;; codeword by cwrsi, which give the values of the closed forms of the
;;;; small N), in Appendix A.

(in-package :lib.opus)

;;; ---- PVQ codewords (4.3.4.2, cwrs.c) ------------------------------------------------------

(defun cwrs-unext (u off len ui0)
  "unext: the row of U after the row at OFF of U, LEN values, with the first value UI0"
  (declare (type (simple-array (unsigned-byte 32) (130)) u) (type (unsigned-byte 32) off len ui0))
  (let ((j 1))
    (declare (type (unsigned-byte 32) j))
    (loop
      (let ((ui1 (wrap 32 (+ (aref u (+ off j)) (aref u (+ off j -1)) ui0))))
        (setf (aref u (+ off j -1)) ui0)
        (setq ui0 ui1 j (+ j 1)))
      (unless (< j len) (return)))
    (setf (aref u (+ off j -1)) ui0)))

(defun cwrs-uprev (u n ui0)
  "uprev: the row of U before the row in U, N values, with the first value UI0"
  (declare (type (simple-array (unsigned-byte 32) (130)) u) (type (unsigned-byte 32) n ui0))
  (let ((j 1))
    (declare (type (unsigned-byte 32) j))
    (loop
      (let ((ui1 (wrap 32 (- (aref u j) (aref u (- j 1)) ui0))))
        (setf (aref u (- j 1)) ui0)
        (setq ui0 ui1 j (+ j 1)))
      (unless (< j n) (return)))
    (setf (aref u (- j 1)) ui0)))

(defun cwrs-ncwrs-urow (u n k)
  "ncwrs_urow: U(N,0..K+1) into U -> V(N,K), the number of codewords of K pulses over N bins"
  (declare (type (simple-array (unsigned-byte 32) (130)) u) (type (unsigned-byte 32) n k))
  (setf (aref u 0) 0 (aref u 1) 1)
  (loop for kk from 2 below (+ k 2) do (setf (aref u kk) (- (* 2 kk) 1)))
  (loop for m from 2 below n do (cwrs-unext u 1 (+ k 1) 1))
  (wrap 32 (+ (aref u k) (aref u (+ k 1)))))

(defun cwrs-cwrsi (cl n k i)
  "cwrsi: the pulses of the codeword I of K pulses over N bins into IY, from the row U(N,.) in U"
  (declare (type celt cl) (type (unsigned-byte 32) n k i))
  (let ((u (cl-u cl)) (y (cl-iy cl)))
    (dotimes (j n)
      (let* ((p (aref u (+ k 1))) (neg (>= i p)) (yj k))
        (declare (type (unsigned-byte 32) p) (type (signed-byte 32) yj))
        (when neg (setq i (- i p)))
        (setq p (aref u k))
        (loop while (> p i) do (setq k (- k 1) p (aref u k)))
        (setq i (- i p) yj (- yj k))
        (setf (aref y j) (if neg (- yj) yj))
        (cwrs-uprev u (+ k 2) 0)))))

(defun celt-decode-pulses (cl ec n k)
  "4.3.4.2 decode_pulses: a codeword of K pulses over N bins, its index of V(N,K) read, into IY"
  (declare (type celt cl) (type ec ec) (type (integer 2 176) n) (type (integer 1 128) k))
  (let ((v (cwrs-ncwrs-urow (cl-u cl) n k)))
    (cwrs-cwrsi cl n k (ec-dec-uint ec v))))

;;; ---- the angle of a split (4.3.4.4) -------------------------------------------------------

(defun bitexact-cos (x)
  "bitexact_cos: cos(pi/2 * X/2^14) in Q15, the same on every machine"
  (declare (type (integer 0 16384) x))
  (let* ((x2 (fit s16 (ash (+ 4096 (* x x)) -13)))
         (r (+ (- 32767 x2)
               (frac-mul16 x2 (sext 16 (+ -7651 (frac-mul16 x2 (sext 16 (+ 8277 (frac-mul16 -626 x2))))))))))
    (+ 1 (fit s16 r))))

(defun bitexact-log2tan (isin icos)
  "bitexact_log2tan: log2(ISIN/ICOS) in Q11, the same on every machine"
  (declare (type (integer 1 32767) isin icos))
  (let* ((lc (ec-ilog icos)) (ls (ec-ilog isin))
         (c (ash icos (- 15 lc))) (s (ash isin (- 15 ls))))
    (+ (* (- ls lc) 2048)
       (frac-mul16 s (sext 16 (+ (frac-mul16 s -2597) 7932)))
       (- (frac-mul16 c (sext 16 (+ (frac-mul16 c -2597) 7932)))))))

(declaim (type (simple-array (signed-byte 32) (8)) *exp2-table8*))
(defparameter *exp2-table8*
  (make-array 8 :element-type '(signed-byte 32) :initial-contents '(16384 17866 19483 21247 23170 25267 27554 30048)))

(defun celt-compute-qn (n b offset pulse-cap stereo)
  "compute_qn: the steps of the angle of a split of N bins with B eighths of a bit"
  (declare (type (signed-byte 32) n b offset pulse-cap) (type bit stereo))
  (let* ((n2 (- (* 2 n) 1 (if (and (= stereo 1) (= n 2)) 1 0)))
         (qb (min (- b pulse-cap (ash 4 bitres)) (truncate (+ b (* n2 offset)) n2))))
    (declare (type (signed-byte 32) n2 qb))
    (setq qb (min (ash 8 bitres) qb))
    (if (< qb (ash (ash 1 bitres) -1))
        1
        (let ((qn (ash (aref *exp2-table8* (logand qb 7)) (- (- 14 (ash qb (- bitres)))))))
          (ash (ash (+ qn 1) -1) 1)))))

(defun celt-decode-theta (ec qn stereo n b0)
  "the angle of a split, of QN+1 steps: a step distribution for stereo of more than 2 bins, a uniform one for a
   split in time or stereo, a triangular one for the rest -> the step"
  (declare (type ec ec) (type (signed-byte 32) qn n b0) (type bit stereo))
  (cond ((and (= stereo 1) (> n 2))
         (let* ((p0 3) (x0 (ash qn -1)) (ft (+ (* p0 (+ x0 1)) x0))
                (fs (ec-decode ec ft))
                (x (if (< fs (* (+ x0 1) p0)) (truncate fs p0) (+ x0 1 (- fs (* (+ x0 1) p0))))))
           (declare (type (signed-byte 32) p0 x0 ft fs x))
           (ec-dec-update ec (if (<= x x0) (* p0 x) (+ (- x 1 x0) (* (+ x0 1) p0)))
                          (if (<= x x0) (* p0 (+ x 1)) (+ (- x x0) (* (+ x0 1) p0))) ft)
           x))
        ((or (> b0 1) (= stereo 1))
         (ec-dec-uint ec (+ qn 1)))
        (t
         (let* ((h (ash qn -1)) (ft (* (+ h 1) (+ h 1))) (fm (ec-decode ec ft)) (itheta 0) (fs 0) (fl 0))
           (declare (type (signed-byte 32) h ft fm itheta fs fl))
           (if (< fm (ash (* h (+ h 1)) -1))
               (setq itheta (ash (- (isqrt32 (+ (* 8 fm) 1)) 1) -1)
                     fs (+ itheta 1)
                     fl (ash (* itheta (+ itheta 1)) -1))
               (setq itheta (ash (- (* 2 (+ qn 1)) (isqrt32 (+ (* 8 (- ft fm 1)) 1))) -1)
                     fs (- (+ qn 1) itheta)
                     fl (- ft (ash (* (- (+ qn 1) itheta) (- (+ qn 2) itheta)) -1))))
           (ec-dec-update ec fl (+ fl fs) ft)
           itheta))))

;;; ---- a band (4.3.4) ---------------------------------------------------------------------

(defun celt-quant-band (cl ec i n b bb stereo intensity tf-change lm level)
  "quant_band: the symbols of the shape of band I, N bins (of each channel when STEREO), B eighths of a bit,
   BB blocks, at LM (-1 after a split of 2.5 ms) and the depth LEVEL of the splits"
  (declare (type celt cl) (type ec ec) (type (integer 0 20) i) (type (signed-byte 32) n b bb)
           (type bit stereo) (type (integer 0 21) intensity) (type (signed-byte 32) tf-change)
           (type (integer -1 3) lm) (type (signed-byte 32) level))
  (let ((n-b (truncate n bb)) (b0 bb) (split stereo))
    (declare (type (signed-byte 32) n-b b0) (type bit split))
    ;; a band of one bin: a sign bit for each channel
    (when (= n 1)
      (dotimes (ch (+ 1 stereo))
        (when (>= (cl-remaining-bits cl) (ash 1 bitres))
          (ec-dec-bits ec 1)
          (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) (ash 1 bitres)))))
      (return-from celt-quant-band nil))
    ;; 4.3.4.5: the TF change of a mono band changes its blocks
    (when (and (= stereo 0) (= level 0))
      (let ((recombine (if (> tf-change 0) tf-change 0)))
        (setq bb (ash bb (- recombine)) n-b (ash n-b recombine))
        (loop while (and (= (logand n-b 1) 0) (< tf-change 0)) do
          (setq bb (ash bb 1) n-b (ash n-b -1) tf-change (+ tf-change 1)))
        (setq b0 bb)))
    ;; a mono band with more bits than one codeword can use splits in two
    (when (and (= stereo 0) (/= lm -1) (> n 2))
      (let ((cache (celt-cache i lm)))
        (when (> b (+ (aref *celt-u8* (+ cache (aref *celt-u8* cache))) 12))
          (setq n (ash n -1) split 1 lm (- lm 1) bb (ash (+ bb 1) -1)))))
    (if (= split 1)
        (let* ((pulse-cap (+ (aref *celt-s16* (+ celt-logn400 i)) (* lm (ash 1 bitres))))
               (offset (- (ash pulse-cap -1) (if (and (= stereo 1) (= n 2)) qtheta-offset-twophase qtheta-offset)))
               (qn (if (and (= stereo 1) (>= i intensity)) 1 (celt-compute-qn n b offset pulse-cap stereo)))
               (tell (ec-tell-frac ec))
               (itheta 0) (delta 0) (mbits 0) (sbits 0) (qalloc 0))
          (declare (type (signed-byte 32) pulse-cap offset qn tell itheta delta mbits sbits qalloc))
          (cond ((/= qn 1)
                 (setq itheta (truncate (* (celt-decode-theta ec qn stereo n b0) 16384) qn)))
                ((= stereo 1)
                 ;; intensity stereo: the sign of the side
                 (when (and (> b (ash 2 bitres)) (> (cl-remaining-bits cl) (ash 2 bitres)))
                   (ec-dec-bit-logp ec 2))))
          (setq qalloc (- (ec-tell-frac ec) tell) b (- b qalloc))
          (setq delta (cond ((= itheta 0) -16384)
                            ((= itheta 16384) 16384)
                            (t (frac-mul16 (ash (- n 1) 7)
                                           (sext 16 (bitexact-log2tan (bitexact-cos (- 16384 itheta))
                                                                      (bitexact-cos itheta)))))))
          (if (and (= n 2) (= stereo 1))
              ;; stereo of 2 bins: the side is the mid turned by 90 degrees, a sign bit
              (progn
                (setq sbits (if (and (/= itheta 0) (/= itheta 16384)) (ash 1 bitres) 0) mbits (- b sbits))
                (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) qalloc sbits))
                (when (> sbits 0) (ec-dec-bits ec 1))
                (celt-quant-band cl ec i n mbits bb 0 intensity tf-change lm level))
              (let ((next-level (if (= stereo 1) 0 (+ level 1))) (rebalance 0))
                (declare (type (signed-byte 32) next-level rebalance))
                (when (and (> b0 1) (= stereo 0) (/= (logand itheta #x3FFF) 0))
                  (if (> itheta 8192)
                      (setq delta (- delta (ash delta (- (- 4 lm)))))
                      (setq delta (min 0 (+ delta (ash (ash n bitres) (- (- 5 lm))))))))
                (setq mbits (max 0 (min b (truncate (- b delta) 2))) sbits (- b mbits))
                (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) qalloc))
                (setq rebalance (cl-remaining-bits cl))
                (if (>= mbits sbits)
                    (progn
                      (celt-quant-band cl ec i n mbits bb 0 intensity tf-change lm next-level)
                      (setq rebalance (- mbits (- rebalance (cl-remaining-bits cl))))
                      (when (and (> rebalance (ash 3 bitres)) (/= itheta 0))
                        (setq sbits (+ sbits (- rebalance (ash 3 bitres)))))
                      (celt-quant-band cl ec i n sbits bb 0 intensity tf-change lm next-level))
                    (progn
                      (celt-quant-band cl ec i n sbits bb 0 intensity tf-change lm next-level)
                      (setq rebalance (- sbits (- rebalance (cl-remaining-bits cl))))
                      (when (and (> rebalance (ash 3 bitres)) (/= itheta 16384))
                        (setq mbits (+ mbits (- rebalance (ash 3 bitres)))))
                      (celt-quant-band cl ec i n mbits bb 0 intensity tf-change lm next-level))))))
        ;; one codeword: the most pulses whose bits are left
        (let* ((q (celt-bits2pulses i lm b)) (curr (celt-pulses2bits i lm q)))
          (declare (type (signed-byte 32) q curr))
          (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) curr))
          (loop while (and (< (cl-remaining-bits cl) 0) (> q 0)) do
            (setf (cl-remaining-bits cl) (+ (cl-remaining-bits cl) curr))
            (setq q (- q 1) curr (celt-pulses2bits i lm q))
            (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) curr)))
          (when (/= q 0)
            (celt-decode-pulses cl ec n (celt-get-pulses q)))))
    nil))

(defun celt-quant-all-bands (cl ec start end c lm total-bits)
  "quant_all_bands: the shapes of the bands START to END, of TOTAL-BITS eighths of a bit in all, with the
   allocation's PULSES and BALANCE"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (integer 1 2) c)
           (type (integer 0 3) lm) (type (signed-byte 32) total-bits))
  (let* ((m (ash 1 lm)) (bb (if (= (cl-transient cl) 1) m 1)) (balance (cl-balance cl))
         (coded (cl-coded-bands cl)) (dual (cl-dual-stereo cl)) (intensity (cl-intensity cl)))
    (declare (type (signed-byte 32) m bb balance) (type bit dual))
    (loop for i from start below end do
      (let* ((tell (ec-tell-frac ec))
             (n (* m (- (ebands (+ i 1)) (ebands i))))
             (b 0))
        (declare (type (signed-byte 32) tell n b))
        (when (/= i start) (setq balance (- balance tell)))
        (setf (cl-remaining-bits cl) (- total-bits tell 1))
        (when (<= i (- coded 1))
          (let ((curr-balance (truncate balance (min 3 (- coded i)))))
            (setq b (max 0 (min 16383 (min (+ (cl-remaining-bits cl) 1) (+ (aref (cl-pulses cl) i) curr-balance)))))))
        (when (and (= dual 1) (= i intensity)) (setq dual 0))
        (if (= dual 1)
            (progn
              (celt-quant-band cl ec i n (ash b -1) bb 0 intensity (aref (cl-tf-res cl) i) lm 0)
              (celt-quant-band cl ec i n (ash b -1) bb 0 intensity (aref (cl-tf-res cl) i) lm 0))
            (celt-quant-band cl ec i n b bb (if (= c 2) 1 0) intensity (aref (cl-tf-res cl) i) lm 0))
        (setq balance (+ balance (aref (cl-pulses cl) i) tell))))))
