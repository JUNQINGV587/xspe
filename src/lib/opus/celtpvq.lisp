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
;;;; A codeword becomes a unit vector in Q14 (normalise_residual), turned
;;;; by the spreading rotations (4.3.4.3). A band with no pulse folds the
;;;; bands below it (a copy with a little noise), or gets noise where it has
;;;; nothing to fold from. The decoder keeps the collapse mask of each band
;;;; (the blocks that got a pulse) for anti-collapse (celtsyn.lisp).
;;;;
;;;; The reference is quant_all_bands, quant_band, compute_qn, bitexact_cos,
;;;; bitexact_log2tan, haar1, deinterleave_hadamard, interleave_hadamard and
;;;; stereo_merge of celt/bands.c (with the hybrid folding of [RFC8251] 9),
;;;; alg_unquant, exp_rotation, normalise_residual and renormalise_vector of
;;;; celt/vq.c, and decode_pulses of celt/cwrs.c (the row of U(N,K) by unext
;;;; and the codeword by cwrsi, which give the values of the closed forms of
;;;; the small N), in Appendix A.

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

;;; ---- the vectors (4.3.4.2, 4.3.4.3, vq.c) --------------------------------------------------
;;;
;;; The normalized vectors of a frame are Q14 (celt_norm, 1.0 is 16384), in the work array NRM of
;;; the decoder: X and Y (the second channel at X + N), the folding source of each channel (norm and
;;; norm2 of quant_all_bands), the copy of a folding source (lowband_scratch) and the work of the
;;; Hadamard reorder. A vector is an offset in NRM; -1 is the reference's NULL.

(defconstant nrm-x 0)                    ; X, then Y at X + N: 2 x 960
(defconstant nrm-norm 1920)              ; the folding source of the first channel, M*eBands[21]
(defconstant nrm-norm2 2720)             ; that of the second channel
(defconstant nrm-scratch 3520)           ; lowband_scratch: the widest band, 22 bins << 3
(defconstant nrm-tmp 3696)               ; the work of the Hadamard reorder
(defconstant nrm-size 3872)

(defmacro nrm (cl k) `(aref (cl-nrm ,cl) ,k))

(defun celt-lcg-rand (seed)
  "celt_lcg_rand: the next value of the decoder's linear congruential generator"
  (declare (type (unsigned-byte 32) seed))
  (wrap 32 (+ (* 1664525 seed) 1013904223)))

(defun celt-renormalise (cl x n gain)
  "renormalise_vector: the vector of N values at X scaled to the norm GAIN (Q15)"
  (declare (type celt cl) (type (signed-byte 32) x n) (type s16 gain))
  (let ((e 1))                                          ; EPSILON
    (declare (type s32 e))
    (dotimes (i n) (setq e (mac16-16 e (nrm cl (+ x i)) (nrm cl (+ x i)))))
    (let* ((k (ash (celt-ilog2 e) -1))
           (g (fit s16 (mult16-16-p15 (celt-rsqrt-norm (vshr32 e (* 2 (- k 7)))) gain))))
      (dotimes (i n)
        (setf (nrm cl (+ x i)) (extract16 (pshr32 (mult16-16 g (nrm cl (+ x i))) (+ k 1))))))))

(defun celt-exp-rotation1 (cl x len stride c s)
  "exp_rotation1: the rotations of the pairs STRIDE apart in the LEN values at X, forward then back"
  (declare (type celt cl) (type (signed-byte 32) x len stride) (type s16 c s))
  (dotimes (i (- len stride))
    (let ((x1 (nrm cl (+ x i))) (x2 (nrm cl (+ x i stride))))
      (setf (nrm cl (+ x i stride)) (extract16 (ash (+ (mult16-16 c x2) (mult16-16 s x1)) -15))
            (nrm cl (+ x i)) (extract16 (ash (- (mult16-16 c x1) (mult16-16 s x2)) -15)))))
  (loop for i from (- len (* 2 stride) 1) downto 0 do
    (let ((x1 (nrm cl (+ x i))) (x2 (nrm cl (+ x i stride))))
      (setf (nrm cl (+ x i stride)) (extract16 (ash (+ (mult16-16 c x2) (mult16-16 s x1)) -15))
            (nrm cl (+ x i)) (extract16 (ash (- (mult16-16 c x1) (mult16-16 s x2)) -15))))))

(defun celt-exp-rotation (cl x len stride k spread)
  "exp_rotation with dir -1 (4.3.4.3): the spreading of the LEN values at X in STRIDE blocks undone, for K pulses"
  (declare (type celt cl) (type (signed-byte 32) x len stride k) (type (integer 0 3) spread))
  (unless (or (>= (* 2 k) len) (= spread spread-none))
    (let* ((factor (case spread (1 15) (2 10) (t 5)))
           (gain (fit s16 (celt-div (mult16-16 32767 len) (+ len (* factor k)))))
           (theta (ash (fit s16 (mult16-16-q15 gain gain)) -1))
           (c (fit s16 (celt-cos-norm theta)))
           (s (fit s16 (celt-cos-norm (- 32767 theta))))
           (stride2 0))
      (declare (type (signed-byte 32) stride2))
      (when (>= len (* 8 stride))
        (setq stride2 1)
        ;; sqrt(len/stride) rounded
        (loop while (< (+ (* (+ (* stride2 stride2) stride2) stride) (ash stride -2)) len) do
          (setq stride2 (+ stride2 1))))
      (let ((l (truncate len stride)))
        (dotimes (i stride)
          (when (/= stride2 0) (celt-exp-rotation1 cl (+ x (* i l)) l stride2 s c))
          (celt-exp-rotation1 cl (+ x (* i l)) l 1 c s))))))

(defun celt-alg-unquant (cl ec x n k spread bb gain)
  "alg_unquant: the codeword of K pulses over the N values at X, normalized to GAIN (Q15) and spread over BB
   blocks -> the collapse mask, a bit for each block that has a pulse"
  (declare (type celt cl) (type ec ec) (type (signed-byte 32) x n k bb) (type (integer 0 3) spread) (type s16 gain))
  (celt-decode-pulses cl ec n k)
  (let ((iy (cl-iy cl)) (ryy 0))
    (declare (type s32 ryy))
    (dotimes (i n) (setq ryy (mac16-16 ryy (aref iy i) (aref iy i))))
    ;; normalise_residual
    (let* ((kk (ash (celt-ilog2 ryy) -1))
           (g (fit s16 (mult16-16-p15 (celt-rsqrt-norm (vshr32 ryy (* 2 (- kk 7)))) gain))))
      (dotimes (i n)
        (setf (nrm cl (+ x i)) (extract16 (pshr32 (mult16-16 g (aref iy i)) (+ kk 1))))))
    (celt-exp-rotation cl x n bb k spread)
    ;; extract_collapse_mask
    (if (<= bb 1)
        1
        (let ((n0 (truncate n bb)) (mask 0))
          (declare (type (unsigned-byte 32) mask))
          (dotimes (i bb)
            (dotimes (j n0)
              (when (/= (aref iy (+ (* i n0) j)) 0) (setq mask (logior mask (ash 1 i))))))
          mask))))

;;; ---- the transforms of a band (4.3.4.4, 4.3.4.5, bands.c) ------------------------------------

(declaim (type (simple-array (signed-byte 8) (30)) *ordery-table*))
(defparameter *ordery-table*
  (make-array 30 :element-type '(signed-byte 8)
                 :initial-contents '(1 0  3 0 2 1  7 0 4 3 6 1 5 2  15 0 8 7 12 3 11 4 14 1 9 6 13 2 10 5)))

(declaim (type (simple-array (unsigned-byte 8) (32)) *bit-interleave*))
(defparameter *bit-interleave*      ; bit_interleave_table, then bit_deinterleave_table
  (make-array 32 :element-type '(unsigned-byte 8)
                 :initial-contents '(0 1 1 1 2 3 3 3 2 3 3 3 2 3 3 3
                                     #x00 #x03 #x0C #x0F #x30 #x33 #x3C #x3F #xC0 #xC3 #xCC #xCF #xF0 #xF3 #xFC #xFF)))

(defun celt-haar1 (cl x n0 stride)
  "haar1: one Haar step (4.3.4.5) on the pairs of the N0 values at X in STRIDE interleaved blocks"
  (declare (type celt cl) (type (signed-byte 32) x n0 stride))
  (dotimes (i stride)
    (dotimes (j (ash n0 -1))
      (let* ((a (+ x (* stride 2 j) i)) (b (+ x (* stride (+ (* 2 j) 1)) i))
             (t1 (mult16-16-q15 23170 (nrm cl a))) (t2 (mult16-16-q15 23170 (nrm cl b))))
        (setf (nrm cl a) (fit s16 (+ t1 t2)) (nrm cl b) (fit s16 (- t1 t2)))))))

(defun celt-hadamard (cl x n0 stride hadamard interleave)
  "deinterleave_hadamard (INTERLEAVE 0) and interleave_hadamard (1): the N0*STRIDE values at X from the order of
   frequency to that of time, or back; with HADAMARD, the blocks in the order of ordery_table"
  (declare (type celt cl) (type (signed-byte 32) x n0 stride) (type bit hadamard interleave))
  (let ((n (* n0 stride)) (ord (- stride 2)))
    (declare (type (signed-byte 32) n ord))
    (dotimes (i stride)
      (let ((blk (if (= hadamard 1) (aref *ordery-table* (+ ord i)) i)))
        (dotimes (j n0)
          (if (= interleave 0)
              (setf (nrm cl (+ nrm-tmp (* blk n0) j)) (nrm cl (+ x (* j stride) i)))
              (setf (nrm cl (+ nrm-tmp (* j stride) i)) (nrm cl (+ x (* blk n0) j)))))))
    (dotimes (j n) (setf (nrm cl (+ x j)) (nrm cl (+ nrm-tmp j))))))

(defun celt-stereo-merge (cl x y mid n)
  "stereo_merge: the mid at X (its gain MID, Q15) and the side at Y of N values to left and right"
  (declare (type celt cl) (type (signed-byte 32) x y n) (type s16 mid))
  (let ((xp 0) (side 0))
    (declare (type s32 xp side))
    (dotimes (j n)
      (setq xp (mac16-16 xp (nrm cl (+ x j)) (nrm cl (+ y j)))
            side (mac16-16 side (nrm cl (+ y j)) (nrm cl (+ y j)))))
    (setq xp (mult16-32-q15 mid xp))
    (let* ((mid2 (ash mid -1))
           (el (fit s32 (- (+ (mult16-16 mid2 mid2) side) (* 2 xp))))
           (er (fit s32 (+ (mult16-16 mid2 mid2) side (* 2 xp)))))
      (declare (type s32 el er))
      (if (or (< er 161061) (< el 161061))         ; QCONST32(6e-4f, 28)
          (dotimes (j n) (setf (nrm cl (+ y j)) (nrm cl (+ x j))))
          (let* ((kl (ash (celt-ilog2 el) -1)) (kr (ash (celt-ilog2 er) -1))
                 (lgain (celt-rsqrt-norm (vshr32 el (* 2 (- kl 7)))))
                 (rgain (celt-rsqrt-norm (vshr32 er (* 2 (- kr 7))))))
            (setq kl (max kl 7) kr (max kr 7))
            (dotimes (j n)
              (let ((l (fit s16 (mult16-16-q15 mid (nrm cl (+ x j))))) (r (nrm cl (+ y j))))
                (setf (nrm cl (+ x j)) (extract16 (pshr32 (mult16-16 lgain (fit s16 (sub16 l r))) (+ kl 1)))
                      (nrm cl (+ y j)) (extract16 (pshr32 (mult16-16 rgain (add16 l r)) (+ kr 1)))))))))))

;;; ---- a band (4.3.4) ---------------------------------------------------------------------

(defun celt-quant-band (cl ec i x y n b spread bb intensity tf-change lowband lm lowband-out level gain scratch fill)
  "quant_band: the shape of band I into the N values at X (and those at Y for a stereo band; Y -1 for mono), B
   eighths of a bit, BB blocks, at LM (-1 after a split of 2.5 ms) and the depth LEVEL of the splits; LOWBAND the
   folding source (-1 for none), LOWBAND-OUT where the band goes as a folding source for the bands above, GAIN
   (Q15) the norm of the result, SCRATCH room for a copy of the source, FILL the blocks to fold -> the collapse mask"
  (declare (type celt cl) (type ec ec) (type (integer 0 20) i) (type (signed-byte 32) x y n b bb lowband lowband-out
                                                                                       scratch fill tf-change level)
           (type (integer 0 3) spread) (type (integer 0 21) intensity) (type (integer -1 3) lm) (type s16 gain))
  (let* ((n0 n) (n-b (truncate n bb)) (n-b0 n-b) (b0 bb) (time-divide 0) (recombine 0) (inv 0)
         (mid 0) (side 0) (long-blocks (if (= bb 1) 1 0)) (cm 0)
         (stereo (if (>= y 0) 1 0)) (split stereo))
    (declare (type (signed-byte 32) n0 n-b n-b0 b0 time-divide recombine mid side cm) (type bit inv long-blocks stereo split))
    ;; a band of one bin: a sign bit for each channel
    (when (= n 1)
      (let ((xx x))
        (declare (type (signed-byte 32) xx))
        (dotimes (ch (+ 1 stereo))
          (let ((sign 0))
            (declare (type bit sign))
            (when (>= (cl-remaining-bits cl) (ash 1 bitres))
              (setq sign (ec-dec-bits ec 1))
              (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) (ash 1 bitres))))
            (setf (nrm cl xx) (if (= sign 1) -16384 16384))    ; NORM_SCALING
            (setq xx y))))
      (when (>= lowband-out 0) (setf (nrm cl lowband-out) (ash (nrm cl x) -4)))
      (return-from celt-quant-band 1))
    ;; 4.3.4.5: the TF change of a mono band changes its blocks, and those of its folding source
    (when (and (= stereo 0) (= level 0))
      (when (> tf-change 0) (setq recombine tf-change))
      (when (and (>= lowband 0) (or (> recombine 0) (and (= (logand n-b 1) 0) (< tf-change 0)) (> b0 1)))
        (dotimes (j n) (setf (nrm cl (+ scratch j)) (nrm cl (+ lowband j))))
        (setq lowband scratch))
      (dotimes (k recombine)
        (when (>= lowband 0) (celt-haar1 cl lowband (ash n (- k)) (ash 1 k)))
        (setq fill (logior (aref *bit-interleave* (logand fill 15)) (ash (aref *bit-interleave* (ash fill -4)) 2))))
      (setq bb (ash bb (- recombine)) n-b (ash n-b recombine))
      (loop while (and (= (logand n-b 1) 0) (< tf-change 0)) do
        (when (>= lowband 0) (celt-haar1 cl lowband n-b bb))
        (setq fill (logior fill (ash fill bb)) bb (ash bb 1) n-b (ash n-b -1)
              time-divide (+ time-divide 1) tf-change (+ tf-change 1)))
      (setq b0 bb n-b0 n-b)
      (when (and (> b0 1) (>= lowband 0))
        (celt-hadamard cl lowband (ash n-b (- recombine)) (ash b0 recombine) long-blocks 0)))
    ;; a mono band with more bits than one codeword can use splits in two
    (when (and (= stereo 0) (/= lm -1) (> n 2))
      (let ((cache (celt-cache i lm)))
        (when (> b (+ (aref *celt-u8* (+ cache (aref *celt-u8* cache))) 12))
          (setq n (ash n -1) y (+ x n) split 1 lm (- lm 1))
          (when (= bb 1) (setq fill (logior (logand fill 1) (ash fill 1))))
          (setq bb (ash (+ bb 1) -1)))))
    (if (= split 1)
        (let* ((pulse-cap (+ (aref *celt-s16* (+ celt-logn400 i)) (* lm (ash 1 bitres))))
               (offset (- (ash pulse-cap -1) (if (and (= stereo 1) (= n 2)) qtheta-offset-twophase qtheta-offset)))
               (qn (if (and (= stereo 1) (>= i intensity)) 1 (celt-compute-qn n b offset pulse-cap stereo)))
               (tell (ec-tell-frac ec))
               (itheta 0) (delta 0) (mbits 0) (sbits 0) (qalloc 0) (orig-fill 0))
          (declare (type (signed-byte 32) pulse-cap offset qn tell itheta delta mbits sbits qalloc orig-fill))
          (cond ((/= qn 1)
                 (setq itheta (truncate (* (celt-decode-theta ec qn stereo n b0) 16384) qn)))
                ((= stereo 1)
                 ;; intensity stereo: the sign of the side
                 (when (and (> b (ash 2 bitres)) (> (cl-remaining-bits cl) (ash 2 bitres)))
                   (setq inv (ec-dec-bit-logp ec 2)))))
          (setq qalloc (- (ec-tell-frac ec) tell) b (- b qalloc) orig-fill fill)
          (cond ((= itheta 0)
                 (setq mid 32767 side 0 fill (logand fill (- (ash 1 bb) 1)) delta -16384))
                ((= itheta 16384)
                 (setq mid 0 side 32767 fill (logand fill (ash (- (ash 1 bb) 1) bb)) delta 16384))
                (t
                 (setq mid (bitexact-cos itheta) side (bitexact-cos (- 16384 itheta))
                       delta (frac-mul16 (ash (- n 1) 7) (sext 16 (bitexact-log2tan side mid))))))
          (if (and (= n 2) (= stereo 1))
              ;; stereo of 2 bins: the side is the mid turned by 90 degrees, a sign bit
              (let* ((c (if (> itheta 8192) 1 0)) (x2 (if (= c 1) y x)) (y2 (if (= c 1) x y)) (sign 0))
                (declare (type (signed-byte 32) x2 y2 sign))
                (setq sbits (if (and (/= itheta 0) (/= itheta 16384)) (ash 1 bitres) 0) mbits (- b sbits))
                (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) qalloc sbits))
                (when (> sbits 0) (setq sign (ec-dec-bits ec 1)))
                (setq sign (- 1 (* 2 sign)))
                (setq cm (celt-quant-band cl ec i x2 -1 n mbits spread bb intensity tf-change lowband lm lowband-out
                                          level gain scratch orig-fill))
                (setf (nrm cl y2) (fit s16 (* (- sign) (nrm cl (+ x2 1))))
                      (nrm cl (+ y2 1)) (fit s16 (* sign (nrm cl x2))))
                (dotimes (k 2)
                  (let ((xm (fit s16 (mult16-16-q15 mid (nrm cl (+ x k)))))
                        (ys (fit s16 (mult16-16-q15 side (nrm cl (+ y k))))))
                    (setf (nrm cl (+ x k)) (fit s16 (sub16 xm ys)) (nrm cl (+ y k)) (add16 xm ys)))))
              (let ((next-lowband2 (if (and (>= lowband 0) (= stereo 0)) (+ lowband n) -1))
                    (next-lowband-out1 (if (= stereo 1) lowband-out -1))
                    (next-level (if (= stereo 1) 0 (+ level 1)))
                    (side-shift (if (= stereo 1) 0 (ash b0 -1)))
                    (mid-gain (if (= stereo 1) 32767 (fit s16 (mult16-16-p15 gain mid))))
                    (side-gain (fit s16 (mult16-16-p15 gain side)))
                    (rebalance 0))
                (declare (type (signed-byte 32) next-lowband2 next-lowband-out1 next-level side-shift rebalance))
                (when (and (> b0 1) (= stereo 0) (/= (logand itheta #x3FFF) 0))
                  (if (> itheta 8192)
                      (setq delta (- delta (ash delta (- (- 4 lm)))))
                      (setq delta (min 0 (+ delta (ash (ash n bitres) (- (- 5 lm))))))))
                (setq mbits (max 0 (min b (truncate (- b delta) 2))) sbits (- b mbits))
                (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) qalloc))
                (setq rebalance (cl-remaining-bits cl))
                (if (>= mbits sbits)
                    (progn
                      (setq cm (celt-quant-band cl ec i x -1 n mbits spread bb intensity tf-change lowband lm
                                                next-lowband-out1 next-level mid-gain scratch fill))
                      (setq rebalance (- mbits (- rebalance (cl-remaining-bits cl))))
                      (when (and (> rebalance (ash 3 bitres)) (/= itheta 0))
                        (setq sbits (+ sbits (- rebalance (ash 3 bitres)))))
                      (setq cm (logior cm (ash (celt-quant-band cl ec i y -1 n sbits spread bb intensity tf-change
                                                                next-lowband2 lm -1 next-level side-gain -1
                                                                (ash fill (- bb)))
                                               side-shift))))
                    (progn
                      (setq cm (ash (celt-quant-band cl ec i y -1 n sbits spread bb intensity tf-change
                                                     next-lowband2 lm -1 next-level side-gain -1 (ash fill (- bb)))
                                    side-shift))
                      (setq rebalance (- sbits (- rebalance (cl-remaining-bits cl))))
                      (when (and (> rebalance (ash 3 bitres)) (/= itheta 16384))
                        (setq mbits (+ mbits (- rebalance (ash 3 bitres)))))
                      (setq cm (logior cm (celt-quant-band cl ec i x -1 n mbits spread bb intensity tf-change
                                                           lowband lm next-lowband-out1 next-level mid-gain
                                                           scratch fill))))))))
        ;; one codeword: the most pulses whose bits are left
        (let* ((q (celt-bits2pulses i lm b)) (curr (celt-pulses2bits i lm q)))
          (declare (type (signed-byte 32) q curr))
          (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) curr))
          (loop while (and (< (cl-remaining-bits cl) 0) (> q 0)) do
            (setf (cl-remaining-bits cl) (+ (cl-remaining-bits cl) curr))
            (setq q (- q 1) curr (celt-pulses2bits i lm q))
            (setf (cl-remaining-bits cl) (- (cl-remaining-bits cl) curr)))
          (if (/= q 0)
              (setq cm (celt-alg-unquant cl ec x n (celt-get-pulses q) spread bb gain))
              ;; no pulse: the folding source with a little noise, or noise, or zeros
              (let ((cm-mask (- (ash 1 bb) 1)))
                (declare (type (signed-byte 32) cm-mask))
                (setq fill (logand fill cm-mask))
                (cond ((= fill 0)
                       (dotimes (j n) (setf (nrm cl (+ x j)) 0)))
                      (t
                       (if (< lowband 0)
                           (progn
                             (dotimes (j n)
                               (setf (cl-rng cl) (celt-lcg-rand (cl-rng cl))
                                     (nrm cl (+ x j)) (ash (sext 32 (cl-rng cl)) -20)))
                             (setq cm cm-mask))
                           (progn
                             (dotimes (j n)
                               (setf (cl-rng cl) (celt-lcg-rand (cl-rng cl)))
                               ;; about 48 dB below the normal folding level: QCONST16(1.0f/256, 10)
                               (setf (nrm cl (+ x j)) (fit s16 (+ (nrm cl (+ lowband j))
                                                                   (if (/= (logand (cl-rng cl) #x8000) 0) 4 -4)))))
                             (setq cm fill)))
                       (celt-renormalise cl x n gain)))))))
    ;; the vectors back: the stereo merge, or the TF changes undone
    (cond ((= stereo 1)
           (when (/= n 2) (celt-stereo-merge cl x y mid n))
           (when (= inv 1) (dotimes (j n) (setf (nrm cl (+ y j)) (- (nrm cl (+ y j)))))))
          ((= level 0)
           (when (> b0 1) (celt-hadamard cl x (ash n-b0 (- recombine)) (ash b0 recombine) long-blocks 1))
           (setq n-b n-b0 bb b0)
           (dotimes (k time-divide)
             (setq bb (ash bb -1) n-b (ash n-b 1) cm (logior cm (ash cm (- bb))))
             (celt-haar1 cl x n-b bb))
           (dotimes (k recombine)
             (setq cm (aref *bit-interleave* (+ 16 cm)))
             (celt-haar1 cl x (ash n0 (- k)) (ash 1 k)))
           (setq bb (ash bb recombine))
           ;; the band scaled as a folding source of the bands above
           (when (>= lowband-out 0)
             (let ((nn (fit s16 (celt-sqrt (ash n0 22)))))
               (dotimes (j n0)
                 (setf (nrm cl (+ lowband-out j)) (fit s16 (mult16-16-q15 nn (nrm cl (+ x j))))))))
           (setq cm (logand cm (- (ash 1 bb) 1)))))
    cm))

(defun celt-quant-all-bands (cl ec start end c lm total-bits)
  "quant_all_bands: the shapes of the bands START to END into X (and Y at X + N), of TOTAL-BITS eighths of a bit
   in all, with the allocation's PULSES and BALANCE, and the collapse mask of each band; the seed of the noise is
   the final range of the frame before (RNG)"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (integer 1 2) c)
           (type (integer 0 3) lm) (type (signed-byte 32) total-bits))
  (let* ((m (ash 1 lm)) (bb (if (= (cl-transient cl) 1) m 1)) (balance (cl-balance cl))
         (coded (cl-coded-bands cl)) (dual (cl-dual-stereo cl)) (intensity (cl-intensity cl))
         (spread (cl-spread cl)) (y0 (if (= c 2) (* m celt-short-mdct-size) -1))
         (lowband-offset 0) (update-lowband 1) (masks (cl-collapse cl)))
    (declare (type (signed-byte 32) m bb balance y0 lowband-offset) (type bit dual update-lowband))
    (loop for i from start below end do
      (let* ((tell (ec-tell-frac ec))
             (x (+ nrm-x (* m (ebands i))))
             (y (if (= c 2) (+ y0 (* m (ebands i))) -1))
             (n (* m (- (ebands (+ i 1)) (ebands i))))
             (b 0) (effective-lowband -1) (tf-change (aref (cl-tf-res cl) i)) (x-cm 0) (y-cm 0))
        (declare (type (signed-byte 32) tell x y n b effective-lowband tf-change x-cm y-cm))
        (when (/= i start) (setq balance (- balance tell)))
        (setf (cl-remaining-bits cl) (- total-bits tell 1))
        (when (<= i (- coded 1))
          (let ((curr-balance (truncate balance (min 3 (- coded i)))))
            (setq b (max 0 (min 16383 (min (+ (cl-remaining-bits cl) 1) (+ (aref (cl-pulses cl) i) curr-balance)))))))
        (when (and (or (>= (- (* m (ebands i)) n) (* m (ebands start))) (= i (+ start 1)))
                   (or (= update-lowband 1) (= lowband-offset 0)))
          (setq lowband-offset i))
        ;; [RFC8251] 9: the second band folds from the first, its missing part copied
        (when (= i (+ start 1))
          (let ((n1 (* m (- (ebands (+ start 1)) (ebands start))))
                (n2 (* m (- (ebands (+ start 2)) (ebands (+ start 1)))))
                (offset (* m (ebands start))))
            (dotimes (j (- n2 n1))
              (setf (nrm cl (+ nrm-norm offset n1 j)) (nrm cl (+ nrm-norm offset (- (* 2 n1) n2) j)))
              (when (= c 2)
                (setf (nrm cl (+ nrm-norm2 offset n1 j)) (nrm cl (+ nrm-norm2 offset (- (* 2 n1) n2) j)))))))
        ;; the collapse masks of the bands that this band folds from
        (if (and (/= lowband-offset 0) (or (/= spread spread-aggressive) (> bb 1) (< tf-change 0)))
            (let* ((fold-start lowband-offset) (fold-end (- lowband-offset 1)))
              (declare (type (signed-byte 32) fold-start fold-end))
              (setq effective-lowband (max (* m (ebands start)) (- (* m (ebands lowband-offset)) n)))
              (loop (setq fold-start (- fold-start 1))
                    (unless (> (* m (ebands fold-start)) effective-lowband) (return)))
              (loop (setq fold-end (+ fold-end 1))
                    (unless (and (< fold-end i) (< (* m (ebands fold-end)) (+ effective-lowband n))) (return)))
              (loop for fold-i from fold-start below (max fold-end (+ fold-start 1)) do
                (setq x-cm (logior x-cm (aref masks (* fold-i c)))
                      y-cm (logior y-cm (aref masks (+ (* fold-i c) c -1))))))
            (setq x-cm (- (ash 1 bb) 1) y-cm x-cm))
        ;; dual stereo stops at the intensity band: the folding source becomes the mean of the two
        (when (and (= dual 1) (= i intensity))
          (setq dual 0)
          (loop for j from (* m (ebands start)) below (* m (ebands i)) do
            (setf (nrm cl (+ nrm-norm j)) (fit s16 (ash (+ (nrm cl (+ nrm-norm j)) (nrm cl (+ nrm-norm2 j))) -1)))))
        (if (= dual 1)
            (progn
              (setq x-cm (celt-quant-band cl ec i x -1 n (ash b -1) spread bb intensity tf-change
                                          (if (/= effective-lowband -1) (+ nrm-norm effective-lowband) -1) lm
                                          (+ nrm-norm (* m (ebands i))) 0 32767 nrm-scratch x-cm))
              (setq y-cm (celt-quant-band cl ec i y -1 n (ash b -1) spread bb intensity tf-change
                                          (if (/= effective-lowband -1) (+ nrm-norm2 effective-lowband) -1) lm
                                          (+ nrm-norm2 (* m (ebands i))) 0 32767 nrm-scratch y-cm)))
            (progn
              (setq x-cm (celt-quant-band cl ec i x y n b spread bb intensity tf-change
                                          (if (/= effective-lowband -1) (+ nrm-norm effective-lowband) -1) lm
                                          (+ nrm-norm (* m (ebands i))) 0 32767 nrm-scratch (logior x-cm y-cm)))
              (setq y-cm x-cm)))
        (setf (aref masks (* i c)) (logand x-cm #xFF) (aref masks (+ (* i c) c -1)) (logand y-cm #xFF))
        (setq balance (+ balance (aref (cl-pulses cl) i) tell)
              update-lowband (if (> b (ash n bitres)) 1 0))))))
