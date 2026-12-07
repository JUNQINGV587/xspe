;;;; celtalo.lisp - the bit allocation of a CELT frame ([RFC6716] 4.3.3).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The allocation divides the bits of a frame between the bands: the
;;;; shape of each band (PVQ, celtpvq.lisp) and its fine energy. The
;;;; encoder sends only the boosts, the trim and a few flags, and the
;;;; decoder must compute the same division, to the eighth of a bit (4.3.3
;;;; says MUST):
;;;;
;;;; - a binary search finds the two rows of the static allocation (Table
;;;;   57, band_allocation) around the bits of the frame, with the boosts,
;;;;   the trim's tilt and the caps; a second search interpolates between
;;;;   them in 64 steps;
;;;; - from the top band down, the decoder reads if the encoder skipped a
;;;;   band (a band skipped gives its bits back), then the intensity band
;;;;   and the dual stereo flag;
;;;; - the bits left go to the coded bands by their widths, and each band's
;;;;   bits split into fine energy bits and the bits of the shape, with the
;;;;   balance of a band over its cap going to the band above.
;;;;
;;;; Two helpers give the pulses of a band from its bits and back, from the
;;;; pulse cache of the mode (cache_index50, cache_bits50).
;;;;
;;;; The reference is clt_compute_allocation (compute_allocation) and
;;;; interp_bits2pulses of celt/rate.c, with get_pulses, bits2pulses and
;;;; pulses2bits of celt/rate.h, in Appendix A.

(in-package :lib.opus)

(defun celt-get-pulses (i)
  "get_pulses: the pulses of the pseudo-pulse index I"
  (declare (type (integer 0 40) i))
  (if (< i 8) i (ash (+ 8 (logand i 7)) (- (ash i -3) 1))))

(defun celt-cache (band lm)
  "the offset in *CELT-U8* of the pulse cache of BAND at LM (-1 to 3): cache_bits50 + cache_index50[(LM+1)*21+BAND]"
  (declare (type (integer 0 20) band) (type (integer -1 3) lm))
  (+ celt-cache-bits50 (aref *celt-s16* (+ celt-cache-index50 (* (+ lm 1) celt-nb-ebands) band))))

(defun celt-bits2pulses (band lm bits)
  "bits2pulses: the pseudo-pulses of BAND at LM whose cost is nearest to BITS"
  (declare (type (integer 0 20) band) (type (integer -1 3) lm) (type (signed-byte 32) bits))
  (let* ((cache (celt-cache band lm)) (lo 0) (hi (aref *celt-u8* cache)) (b (- bits 1)))
    (declare (type (signed-byte 32) lo hi b))
    (dotimes (i log-max-pseudo)
      (let ((mid (ash (+ lo hi 1) -1)))
        (if (>= (aref *celt-u8* (+ cache mid)) b) (setq hi mid) (setq lo mid))))
    (if (<= (- b (if (= lo 0) -1 (aref *celt-u8* (+ cache lo)))) (- (aref *celt-u8* (+ cache hi)) b)) lo hi)))

(defun celt-pulses2bits (band lm pulses)
  "pulses2bits: the bits, in eighths, of PULSES pseudo-pulses in BAND at LM"
  (declare (type (integer 0 20) band) (type (integer -1 3) lm) (type (signed-byte 32) pulses))
  (if (= pulses 0) 0 (+ (aref *celt-u8* (+ (celt-cache band lm) pulses)) 1)))

(defmacro band-width (j)
  `(- (ebands (+ ,j 1)) (ebands ,j)))

(defun celt-alloc-row (row j c lm)
  "the bits of band J in the row ROW of the static allocation: C*N*band_allocation[ROW*21+J] << LM >> 2"
  (declare (type (integer 0 10) row) (type (integer 0 20) j) (type (integer 1 2) c) (type (integer 0 3) lm))
  (ash (ash (* c (band-width j) (aref *celt-u8* (+ celt-band-allocation (* row celt-nb-ebands) j))) lm) -2))

(defun celt-interp-bits2pulses (cl ec start end skip-start total skip-rsv intensity-rsv dual-stereo-rsv c lm)
  "interp_bits2pulses: the bits of each band from BITS1 + a fraction of BITS2, the skips, intensity and dual
   stereo read, and the division into PULSES and FINE-QUANT -> the coded bands"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end skip-start)
           (type (signed-byte 32) total skip-rsv intensity-rsv dual-stereo-rsv) (type (integer 1 2) c)
           (type (integer 0 3) lm))
  (let* ((bits1 (cl-bits1 cl)) (bits2 (cl-bits2 cl)) (thresh (cl-thresh cl)) (cap (cl-cap cl))
         (bits (cl-pulses cl)) (ebits (cl-fine-quant cl)) (prio (cl-fine-priority cl))
         (alloc-floor (ash c bitres)) (stereo (if (> c 1) 1 0)) (log-m (ash lm bitres))
         (lo 0) (hi (ash 1 alloc-steps)) (psum 0) (done 0) (coded end) (intensity 0) (dual 0))
    (declare (type (signed-byte 32) alloc-floor log-m lo hi psum) (type bit stereo done)
             (type (integer 0 21) coded intensity) (type bit dual))
    (dotimes (s alloc-steps)
      (let ((mid (ash (+ lo hi) -1)))
        (setq psum 0 done 0)
        (loop for j from (- end 1) downto start do
          (let ((tmp (+ (aref bits1 j) (ash (* mid (aref bits2 j)) (- alloc-steps)))))
            (cond ((or (>= tmp (aref thresh j)) (= done 1))
                   (setq done 1 psum (+ psum (min tmp (aref cap j)))))
                  ((>= tmp alloc-floor) (setq psum (+ psum alloc-floor))))))
        (if (> psum total) (setq hi mid) (setq lo mid))))
    (setq psum 0 done 0)
    (loop for j from (- end 1) downto start do
      (let ((tmp (+ (aref bits1 j) (ash (* lo (aref bits2 j)) (- alloc-steps)))))
        (if (and (< tmp (aref thresh j)) (= done 0))
            (setq tmp (if (>= tmp alloc-floor) alloc-floor 0))
            (setq done 1))
        (setq tmp (min tmp (aref cap j)))
        (setf (aref bits j) tmp)
        (setq psum (+ psum tmp))))
    ;; the skips, from the top band down
    (loop
      (let ((j (- coded 1)))
        (when (<= j skip-start)
          (setq total (+ total skip-rsv))
          (return))
        (let* ((span (- (ebands coded) (ebands start)))
               (left (- total psum))
               (percoeff (truncate left span))
               (left2 (- left (* span percoeff)))
               (rem (max (- left2 (- (ebands j) (ebands start))) 0))
               (bw (- (ebands coded) (ebands j)))
               (band-bits (+ (aref bits j) (* percoeff bw) rem)))
          (declare (type (signed-byte 32) span left percoeff left2 rem bw band-bits))
          (when (>= band-bits (max (aref thresh j) (+ alloc-floor (ash 1 bitres))))
            (when (= (ec-dec-bit-logp ec 1) 1) (return))
            (setq psum (+ psum (ash 1 bitres)) band-bits (- band-bits (ash 1 bitres))))
          (setq psum (- psum (+ (aref bits j) intensity-rsv)))
          (when (> intensity-rsv 0)
            (setq intensity-rsv (aref *celt-u8* (+ celt-log2-frac-table (- j start)))))
          (setq psum (+ psum intensity-rsv))
          (if (>= band-bits alloc-floor)
              (setf psum (+ psum alloc-floor) (aref bits j) alloc-floor)
              (setf (aref bits j) 0))
          (setq coded (- coded 1)))))
    ;; the intensity band and the dual stereo flag
    (setq intensity (if (> intensity-rsv 0) (+ start (ec-dec-uint ec (- (+ coded 1) start))) 0))
    (when (<= intensity start)
      (setq total (+ total dual-stereo-rsv) dual-stereo-rsv 0))
    (setq dual (if (> dual-stereo-rsv 0) (ec-dec-bit-logp ec 1) 0))
    (setf (cl-intensity cl) intensity (cl-dual-stereo cl) dual)
    ;; the bits left, by the widths of the coded bands
    (let* ((span (- (ebands coded) (ebands start)))
           (left (- total psum))
           (percoeff (truncate left span)))
      (declare (type (signed-byte 32) span left percoeff))
      (setq left (- left (* span percoeff)))
      (loop for j from start below coded do
        (setf (aref bits j) (+ (aref bits j) (* percoeff (band-width j)))))
      (loop for j from start below coded do
        (let ((tmp (min left (band-width j))))
          (setf (aref bits j) (+ (aref bits j) tmp))
          (setq left (- left tmp)))))
    ;; each band's bits into fine energy and shape, the excess over a cap to the band above
    (let ((balance 0))
      (declare (type (signed-byte 32) balance))
      (loop for j from start below coded do
        (let* ((n0 (band-width j)) (n (ash n0 lm)) (excess 0))
          (declare (type (signed-byte 32) n0 n excess))
          (setf (aref bits j) (+ (aref bits j) balance))
          (if (> n 1)
              (let* ((den (+ (* c n) (if (and (= c 2) (> n 2) (= dual 0) (< j intensity)) 1 0)))
                     (nclogn (* den (+ (aref *celt-s16* (+ celt-logn400 j)) log-m)))
                     (offset (- (ash nclogn -1) (* den fine-offset))))
                (declare (type (signed-byte 32) den nclogn offset))
                (setq excess (max (- (aref bits j) (aref cap j)) 0))
                (setf (aref bits j) (- (aref bits j) excess))
                (when (= n 2) (setq offset (+ offset (ash (ash den bitres) -2))))
                (cond ((< (+ (aref bits j) offset) (ash (* den 2) bitres))
                       (setq offset (+ offset (ash nclogn -2))))
                      ((< (+ (aref bits j) offset) (ash (* den 3) bitres))
                       (setq offset (+ offset (ash nclogn -3)))))
                (setf (aref ebits j)
                      (max 0 (truncate (+ (aref bits j) offset (ash den (- bitres 1))) (ash den bitres))))
                (when (> (* c (aref ebits j)) (ash (aref bits j) (- bitres)))
                  (setf (aref ebits j) (ash (aref bits j) (- (+ stereo bitres)))))
                (setf (aref ebits j) (min (aref ebits j) max-fine-bits))
                (setf (aref prio j) (if (>= (* (aref ebits j) (ash den bitres)) (+ (aref bits j) offset)) 1 0))
                (setf (aref bits j) (- (aref bits j) (ash (* c (aref ebits j)) bitres))))
              (progn
                (setq excess (max 0 (- (aref bits j) (ash c bitres))))
                (setf (aref bits j) (- (aref bits j) excess) (aref ebits j) 0 (aref prio j) 1)))
          (when (> excess 0)
            (let* ((extra-fine (min (ash excess (- (+ stereo bitres))) (- max-fine-bits (aref ebits j))))
                   (extra-bits (ash (* extra-fine c) bitres)))
              (declare (type (signed-byte 32) extra-fine extra-bits))
              (setf (aref ebits j) (+ (aref ebits j) extra-fine))
              (setf (aref prio j) (if (>= extra-bits (- excess balance)) 1 0))
              (setq excess (- excess extra-bits))))
          (setq balance excess)))
      (setf (cl-balance cl) balance))
    ;; a skipped band uses its bits for fine energy
    (loop for j from coded below end do
      (setf (aref ebits j) (ash (aref bits j) (- (+ stereo bitres))) (aref bits j) 0
            (aref prio j) (if (< (aref ebits j) 1) 1 0)))
    coded))

(defun celt-compute-allocation (cl ec start end total c lm)
  "4.3.3 compute_allocation: TOTAL eighths of a bit, with the boosts OFFSETS, the caps CAP and the trim, to
   PULSES (the bits of each shape), FINE-QUANT and FINE-PRIORITY, and to BALANCE, INTENSITY and DUAL-STEREO ->
   the coded bands"
  (declare (type celt cl) (type ec ec) (type (integer 0 21) start end) (type (signed-byte 32) total)
           (type (integer 1 2) c) (type (integer 0 3) lm))
  (let* ((offsets (cl-offsets cl)) (cap (cl-cap cl)) (thresh (cl-thresh cl)) (trim (cl-trim-offset cl))
         (bits1 (cl-bits1 cl)) (bits2 (cl-bits2 cl)) (alloc-trim (cl-alloc-trim cl))
         (skip-start start) (skip-rsv 0) (intensity-rsv 0) (dual-stereo-rsv 0)
         (lo 1) (hi (- celt-nb-alloc-vectors 1)))
    (declare (type (integer 0 21) skip-start) (type (signed-byte 32) skip-rsv intensity-rsv dual-stereo-rsv lo hi))
    (setq total (max total 0))
    ;; a bit to end the skips, and the bits of the intensity and dual stereo symbols
    (setq skip-rsv (if (>= total (ash 1 bitres)) (ash 1 bitres) 0) total (- total skip-rsv))
    (when (= c 2)
      (setq intensity-rsv (aref *celt-u8* (+ celt-log2-frac-table (- end start))))
      (if (> intensity-rsv total)
          (setq intensity-rsv 0)
          (setq total (- total intensity-rsv)
                dual-stereo-rsv (if (>= total (ash 1 bitres)) (ash 1 bitres) 0)
                total (- total dual-stereo-rsv))))
    (loop for j from start below end do
      (let ((w (band-width j)))
        ;; below the threshold no PVQ bits; the tilt of the trim
        (setf (aref thresh j) (max (ash c bitres) (ash (ash (ash (* 3 w) lm) bitres) -4)))
        (setf (aref trim j) (ash (* c w (- alloc-trim 5 lm) (- end j 1) (ash 1 (+ lm bitres))) -6))
        (when (= (ash w lm) 1)
          (setf (aref trim j) (- (aref trim j) (ash c bitres))))))
    ;; the two rows around TOTAL
    (loop
      (let ((done 0) (psum 0) (mid (ash (+ lo hi) -1)))
        (declare (type bit done) (type (signed-byte 32) psum))
        (loop for j from (- end 1) downto start do
          (let ((bitsj (celt-alloc-row mid j c lm)))
            (declare (type (signed-byte 32) bitsj))
            (when (> bitsj 0) (setq bitsj (max 0 (+ bitsj (aref trim j)))))
            (setq bitsj (+ bitsj (aref offsets j)))
            (cond ((or (>= bitsj (aref thresh j)) (= done 1))
                   (setq done 1 psum (+ psum (min bitsj (aref cap j)))))
                  ((>= bitsj (ash c bitres)) (setq psum (+ psum (ash c bitres)))))))
        (if (> psum total) (setq hi (- mid 1)) (setq lo (+ mid 1))))
      (unless (<= lo hi) (return)))
    (setq hi lo lo (- lo 1))
    (loop for j from start below end do
      (let ((b1 (celt-alloc-row lo j c lm))
            (b2 (if (>= hi celt-nb-alloc-vectors) (aref cap j) (celt-alloc-row hi j c lm))))
        (declare (type (signed-byte 32) b1 b2))
        (when (> b1 0) (setq b1 (max 0 (+ b1 (aref trim j)))))
        (when (> b2 0) (setq b2 (max 0 (+ b2 (aref trim j)))))
        (when (> lo 0) (setq b1 (+ b1 (aref offsets j))))
        (setq b2 (+ b2 (aref offsets j)))
        (when (> (aref offsets j) 0) (setq skip-start j))
        (setf (aref bits1 j) b1 (aref bits2 j) (max 0 (- b2 b1)))))
    (celt-interp-bits2pulses cl ec start end skip-start total skip-rsv intensity-rsv dual-stereo-rsv c lm)))
