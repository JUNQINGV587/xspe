;;;; celtsyn.lisp - the synthesis of a CELT frame: vectors to samples ([RFC6716] 4.3.5 to 4.3.7).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; After the shapes of the bands (celtpvq.lisp), the decoder:
;;;;
;;;; - fills the blocks of a transient frame that got no pulse with noise
;;;;   (anti-collapse, 4.3.5);
;;;; - gives each band its energy (denormalization, 4.3.6): the shape times
;;;;   2^(E/2), with E the band's log energy and its mean (eMeans), the
;;;;   signal in Q12 (SIG_SHIFT);
;;;; - transforms each channel with the inverse MDCT (4.3.7): one of N
;;;;   bins, or 2^LM of 120 bins in a transient frame, each an FFT of N/4
;;;;   points between a rotation before and after, then the window of 120
;;;;   samples and the overlap-add with the frame before;
;;;; - applies the post-filter (4.3.7.1), a comb filter of the pitch period
;;;;   with three taps, cross-faded over the first 120 samples from the
;;;;   filter of the frame before (the square of the window);
;;;; - applies the de-emphasis (4.3.7.2), y(n) = x(n) + alpha_p*y(n-1) with
;;;;   alpha_p = 27853/32768, keeps every Nth sample for an output rate of
;;;;   48 kHz / N, and rounds and saturates each to 16 bits.
;;;;
;;;; The fixed-point forms are those of the reference: each product is a
;;;; primitive of fixq.lisp. The decoder keeps 2048 samples of each channel
;;;; (decode_mem) for the post-filter's history, with the overlap of the
;;;; next frame after them, and the de-emphasis memory.
;;;;
;;;; The reference is anti_collapse and denormalise_bands of celt/bands.c,
;;;; log2Amp of celt/quant_bands.c (with the cap of [RFC8251] 8),
;;;; clt_mdct_backward of celt/mdct.c, opus_ifft and ki_bfly2, ki_bfly3,
;;;; ki_bfly4 and ki_bfly5 of celt/kiss_fft.c, and compute_inv_mdcts,
;;;; comb_filter and deemphasis of celt/celt.c, in Appendix A. The FFT
;;;; factors are those of fft_state48000_960_0 to _3 in
;;;; celt/static_modes_fixed.h.

(in-package :lib.opus)

(defconstant celt-overlap 120)
(defconstant decode-buffer-size 2048)        ; DECODE_BUFFER_SIZE
(defconstant celt-max-period 1024)           ; MAX_PERIOD
(defconstant combfilter-minperiod 15)        ; COMBFILTER_MINPERIOD
(defconstant decode-mem-ch (+ 2048 120))     ; the samples kept for each channel

(defmacro window (i) `(aref *celt-s16* (+ celt-window120 ,i)))

;;; ---- anti-collapse and denormalization (4.3.5, 4.3.6) -------------------------------------

(defun celt-anti-collapse (cl c lm n start end seed)
  "anti_collapse: noise in each block of the bands START to END that got no pulse in a transient frame (its
   collapse mask), at a level from the energy of the two frames before, then the band renormalized; N the bins
   of a channel, SEED the generator's state"
  (declare (type celt cl) (type (integer 1 2) c) (type (integer 0 3) lm) (type (signed-byte 32) n)
           (type (integer 0 21) start end) (type (unsigned-byte 32) seed))
  (let ((log-e (cl-old-band-e cl)) (prev1 (cl-old-log-e cl)) (prev2 (cl-old-log-e2 cl)))
    (loop for i from start below end do
      (let* ((n0 (- (ebands (+ i 1)) (ebands i)))
             (depth (truncate (+ 1 (aref (cl-pulses cl) i)) (ash n0 lm)))      ; in eighths of a bit
             (thresh (fit s16 (mult16-32-q15 16384 (min 32767 (ash (celt-exp2 (- (shl16 depth (- 10 bitres)))) -1)))))
             (t0 (ash n0 lm)) (shift (ash (celt-ilog2 t0) -1))
             (sqrt-1 (celt-rsqrt-norm (shl32 t0 (* 2 (- 7 shift))))))
        (declare (type (signed-byte 32) n0 depth t0 shift) (type s16 thresh sqrt-1))
        (dotimes (ch c)
          (let* ((p1 (aref prev1 (+ (* ch celt-nb-ebands) i))) (p2 (aref prev2 (+ (* ch celt-nb-ebands) i)))
                 (ediff 0) (r 0) (renormalize 0)
                 (x (+ nrm-x (* ch n) (ash (ebands i) lm))))
            (declare (type s16 p1 p2) (type (signed-byte 32) ediff r x) (type bit renormalize))
            (when (= c 1)
              (setq p1 (max p1 (aref prev1 (+ celt-nb-ebands i))) p2 (max p2 (aref prev2 (+ celt-nb-ebands i)))))
            (setq ediff (max 0 (- (aref log-e (+ (* ch celt-nb-ebands) i)) (min p1 p2))))
            (setq r (if (< ediff 16384) (* 2 (min 16383 (ash (celt-exp2 (- ediff)) -1))) 0))
            (when (= lm 3) (setq r (mult16-16-q14 23170 (min 23169 r))))
            (setq r (ash (min thresh r) -1))
            (setq r (ash (mult16-16-q15 sqrt-1 r) (- shift)))
            (dotimes (k (ash 1 lm))
              (when (= (logand (aref (cl-collapse cl) (+ (* i c) ch)) (ash 1 k)) 0)
                (dotimes (j n0)
                  (setq seed (celt-lcg-rand seed))
                  (setf (nrm cl (+ x (ash j lm) k)) (fit s16 (if (/= (logand seed #x8000) 0) r (- r)))))
                (setq renormalize 1)))
            (when (= renormalize 1) (celt-renormalise cl x (ash n0 lm) 32767))))))))

(defun celt-log2-amp (cl start end c bg)
  "log2Amp: the amplitude of each band (Q14 in a 32-bit word) from its log energy (of the background when BG is 1)
   and its mean, into BAND-E"
  (declare (type celt cl) (type (integer 0 21) start end) (type (integer 1 2) c) (type (unsigned-byte 1) bg))
  (let ((old (if (= bg 1) (cl-background-log-e cl) (cl-old-band-e cl))) (band-e (cl-band-e cl)))
    (dotimes (ch c)
      (dotimes (i celt-nb-ebands)
        (let ((k (+ (* ch celt-nb-ebands) i)))
          (setf (aref band-e k)
                (if (and (>= i start) (< i end))
                    ;; [RFC8251] 8 caps lg at 32 in Q16, above any 16-bit value
                    (let ((lg (add16 (aref old k) (shl16 (aref *celt-s8* (+ celt-emeans i)) 6))))
                      (pshr32 (celt-exp2 lg) 4))
                    0)))))))

(defun celt-denormalise (cl end c m n)
  "denormalise_bands: each bin of the bands below END times the amplitude of its band, into FREQ, Q12; the bins
   above END are 0"
  (declare (type celt cl) (type (integer 0 21) end) (type (integer 1 2) c) (type (signed-byte 32) m n))
  (let ((freq (cl-freq cl)) (band-e (cl-band-e cl)))
    (dotimes (ch c)
      (dotimes (i end)
        (let ((g (ash (aref band-e (+ (* ch celt-nb-ebands) i)) -1)))
          (loop for j from (* m (ebands i)) below (* m (ebands (+ i 1))) do
            (setf (aref freq (+ (* ch n) j)) (shl32 (mult16-32-q15 (nrm cl (+ nrm-x (* ch n) j)) g) 2)))))
      (loop for j from (* m (ebands end)) below n do (setf (aref freq (+ (* ch n) j)) 0)))))

;;; ---- the FFT (4.3.7, kiss_fft.c) ---------------------------------------------------------
;;;
;;; The FFT works in place on FFT-F, a complex value as two words (re, im), from FFT-F2 in the order of
;;; the bit reversal. The twiddles are fft_twiddles48000_960 (re, im in Q15); an FFT of 480 >> SHIFT
;;; points takes every 2^SHIFT-th one.

(declaim (type (simple-array (signed-byte 16) (40)) *celt-fft-factors*))
(defparameter *celt-fft-factors*   ; the radix and the remaining size of each stage, for SHIFT 0 to 3
  (make-array 40 :element-type '(signed-byte 16)
                 :initial-contents '(4 120 4 30 2 15 3 5 5 1
                                     4 60 4 15 3 5 5 1 0 0
                                     4 30 2 15 3 5 5 1 0 0
                                     4 15 3 5 5 1 0 0 0 0)))

(defmacro tw-r (k) `(aref *celt-s16* (+ celt-fft-twiddles48000-960 (* 2 ,k))))
(defmacro tw-i (k) `(aref *celt-s16* (+ celt-fft-twiddles48000-960 (* 2 ,k) 1)))
(defmacro fr (cl k) `(aref (cl-fft-f ,cl) (* 2 ,k)))
(defmacro fi (cl k) `(aref (cl-fft-f ,cl) (+ (* 2 ,k) 1)))

(defun s-mul (a b)
  "S_MUL: a 32-bit value A times a Q15 twiddle B"
  (declare (type s32 a) (type s16 b))
  (mult16-32-q15 b a))

(defun cmulc-r (ar ai br bi)
  "C_MULC, the real part: a times the conjugate of b"
  (declare (type s32 ar ai) (type s16 br bi))
  (add32 (s-mul ar br) (s-mul ai bi)))

(defun cmulc-i (ar ai br bi)
  "C_MULC, the imaginary part"
  (declare (type s32 ar ai) (type s16 br bi))
  (sub32 (s-mul ai br) (s-mul ar bi)))

(defun ki-bfly2 (cl fstride m nn mm)
  "ki_bfly2: the butterflies of radix 2 of a stage, NN groups MM apart, each of 2 x M values"
  (declare (type celt cl) (type (signed-byte 32) fstride m nn mm))
  (dotimes (i nn)
    (dotimes (j m)
      (let* ((a (+ (* i mm) j)) (b (+ a m)) (tw (* j fstride))
             (tr (cmulc-r (fr cl b) (fi cl b) (tw-r tw) (tw-i tw)))
             (ti (cmulc-i (fr cl b) (fi cl b) (tw-r tw) (tw-i tw))))
        (setf (fr cl b) (sub32 (fr cl a) tr) (fi cl b) (sub32 (fi cl a) ti)
              (fr cl a) (add32 (fr cl a) tr) (fi cl a) (add32 (fi cl a) ti))))))

(defun ki-bfly4 (cl fstride m nn mm)
  "ki_bfly4: the butterflies of radix 4 of a stage"
  (declare (type celt cl) (type (signed-byte 32) fstride m nn mm))
  (dotimes (i nn)
    (dotimes (j m)
      (let* ((f0 (+ (* i mm) j)) (f1 (+ f0 m)) (f2 (+ f0 (* 2 m))) (f3 (+ f0 (* 3 m)))
             (t1 (* j fstride)) (t2 (* j fstride 2)) (t3 (* j fstride 3))
             (s0r (cmulc-r (fr cl f1) (fi cl f1) (tw-r t1) (tw-i t1)))
             (s0i (cmulc-i (fr cl f1) (fi cl f1) (tw-r t1) (tw-i t1)))
             (s1r (cmulc-r (fr cl f2) (fi cl f2) (tw-r t2) (tw-i t2)))
             (s1i (cmulc-i (fr cl f2) (fi cl f2) (tw-r t2) (tw-i t2)))
             (s2r (cmulc-r (fr cl f3) (fi cl f3) (tw-r t3) (tw-i t3)))
             (s2i (cmulc-i (fr cl f3) (fi cl f3) (tw-r t3) (tw-i t3)))
             (s5r (sub32 (fr cl f0) s1r)) (s5i (sub32 (fi cl f0) s1i))
             (s3r 0) (s3i 0) (s4r (sub32 s0r s2r)) (s4i (sub32 s0i s2i)))
        (declare (type s32 s0r s0i s1r s1i s2r s2i s5r s5i s3r s3i s4r s4i))
        (setf (fr cl f0) (add32 (fr cl f0) s1r) (fi cl f0) (add32 (fi cl f0) s1i))
        (setq s3r (add32 s0r s2r) s3i (add32 s0i s2i))
        (setf (fr cl f2) (sub32 (fr cl f0) s3r) (fi cl f2) (sub32 (fi cl f0) s3i)
              (fr cl f0) (add32 (fr cl f0) s3r) (fi cl f0) (add32 (fi cl f0) s3i)
              (fr cl f1) (sub32 s5r s4i) (fi cl f1) (add32 s5i s4r)
              (fr cl f3) (add32 s5r s4i) (fi cl f3) (sub32 s5i s4r))))))

(defun ki-bfly3 (cl fstride m nn mm)
  "ki_bfly3: the butterflies of radix 3 of a stage"
  (declare (type celt cl) (type (signed-byte 32) fstride m nn mm))
  (let ((epi3i (- (tw-i (* fstride m)))))
    (declare (type s16 epi3i))
    (dotimes (i nn)
      (dotimes (j m)
        (let* ((f0 (+ (* i mm) j)) (f1 (+ f0 m)) (f2 (+ f0 (* 2 m)))
               (t1 (* j fstride)) (t2 (* j fstride 2))
               (s1r (cmulc-r (fr cl f1) (fi cl f1) (tw-r t1) (tw-i t1)))
               (s1i (cmulc-i (fr cl f1) (fi cl f1) (tw-r t1) (tw-i t1)))
               (s2r (cmulc-r (fr cl f2) (fi cl f2) (tw-r t2) (tw-i t2)))
               (s2i (cmulc-i (fr cl f2) (fi cl f2) (tw-r t2) (tw-i t2)))
               (s3r (add32 s1r s2r)) (s3i (add32 s1i s2i))
               (s0r (s-mul (sub32 s1r s2r) epi3i)) (s0i (s-mul (sub32 s1i s2i) epi3i)))
          (declare (type s32 s1r s1i s2r s2i s3r s3i s0r s0i))
          (setf (fr cl f1) (sub32 (fr cl f0) (ash s3r -1)) (fi cl f1) (sub32 (fi cl f0) (ash s3i -1))
                (fr cl f0) (add32 (fr cl f0) s3r) (fi cl f0) (add32 (fi cl f0) s3i)
                (fr cl f2) (add32 (fr cl f1) s0i) (fi cl f2) (sub32 (fi cl f1) s0r)
                (fr cl f1) (sub32 (fr cl f1) s0i) (fi cl f1) (add32 (fi cl f1) s0r)))))))

(defun ki-bfly5 (cl fstride m nn mm)
  "ki_bfly5: the butterflies of radix 5 of a stage"
  (declare (type celt cl) (type (signed-byte 32) fstride m nn mm))
  (let ((yar (tw-r (* fstride m))) (yai (tw-i (* fstride m)))
        (ybr (tw-r (* fstride 2 m))) (ybi (tw-i (* fstride 2 m))))
    (declare (type s16 yar yai ybr ybi))
    (dotimes (i nn)
      (dotimes (u m)
        (let* ((f0 (+ (* i mm) u)) (f1 (+ f0 m)) (f2 (+ f0 (* 2 m))) (f3 (+ f0 (* 3 m))) (f4 (+ f0 (* 4 m)))
               (t1 (* u fstride)) (t2 (* 2 u fstride)) (t3 (* 3 u fstride)) (t4 (* 4 u fstride))
               (s0r (fr cl f0)) (s0i (fi cl f0))
               (s1r (cmulc-r (fr cl f1) (fi cl f1) (tw-r t1) (tw-i t1)))
               (s1i (cmulc-i (fr cl f1) (fi cl f1) (tw-r t1) (tw-i t1)))
               (s2r (cmulc-r (fr cl f2) (fi cl f2) (tw-r t2) (tw-i t2)))
               (s2i (cmulc-i (fr cl f2) (fi cl f2) (tw-r t2) (tw-i t2)))
               (s3r (cmulc-r (fr cl f3) (fi cl f3) (tw-r t3) (tw-i t3)))
               (s3i (cmulc-i (fr cl f3) (fi cl f3) (tw-r t3) (tw-i t3)))
               (s4r (cmulc-r (fr cl f4) (fi cl f4) (tw-r t4) (tw-i t4)))
               (s4i (cmulc-i (fr cl f4) (fi cl f4) (tw-r t4) (tw-i t4)))
               (s7r (add32 s1r s4r)) (s7i (add32 s1i s4i))
               (s10r (sub32 s1r s4r)) (s10i (sub32 s1i s4i))
               (s8r (add32 s2r s3r)) (s8i (add32 s2i s3i))
               (s9r (sub32 s2r s3r)) (s9i (sub32 s2i s3i))
               (s5r (fit s32 (+ s0r (s-mul s7r yar) (s-mul s8r ybr))))
               (s5i (fit s32 (+ s0i (s-mul s7i yar) (s-mul s8i ybr))))
               (s6r (fit s32 (- (- (s-mul s10i yai)) (s-mul s9i ybi))))
               (s6i (fit s32 (+ (s-mul s10r yai) (s-mul s9r ybi))))
               (s11r (fit s32 (+ s0r (s-mul s7r ybr) (s-mul s8r yar))))
               (s11i (fit s32 (+ s0i (s-mul s7i ybr) (s-mul s8i yar))))
               (s12r (fit s32 (- (s-mul s10i ybi) (s-mul s9i yai))))
               (s12i (fit s32 (+ (- (s-mul s10r ybi)) (s-mul s9r yai)))))
          (declare (type s32 s0r s0i s1r s1i s2r s2i s3r s3i s4r s4i s5r s5i s6r s6i s7r s7i s8r s8i
                         s9r s9i s10r s10i s11r s11i s12r s12i))
          (setf (fr cl f0) (fit s32 (+ s0r s7r s8r)) (fi cl f0) (fit s32 (+ s0i s7i s8i))
                (fr cl f1) (sub32 s5r s6r) (fi cl f1) (sub32 s5i s6i)
                (fr cl f4) (add32 s5r s6r) (fi cl f4) (add32 s5i s6i)
                (fr cl f2) (add32 s11r s12r) (fi cl f2) (add32 s11i s12i)
                (fr cl f3) (sub32 s11r s12r) (fi cl f3) (sub32 s11i s12i)))))))

(defun celt-ifft (cl shift)
  "opus_ifft: the inverse FFT of 480 >> SHIFT points from FFT-F2 into FFT-F, with no scaling"
  (declare (type celt cl) (type (integer 0 3) shift))
  (let* ((nfft (ash 480 (- shift)))
         (rev (case shift (0 celt-fft-bitrev480) (1 celt-fft-bitrev240) (2 celt-fft-bitrev120) (t celt-fft-bitrev60)))
         (fac (* 10 shift)) (f (cl-fft-f cl)) (f2 (cl-fft-f2 cl)) (stages 0))
    (declare (type (signed-byte 32) nfft rev fac stages))
    (dotimes (i nfft)
      (let ((k (aref *celt-s16* (+ rev i))))
        (setf (aref f (* 2 k)) (aref f2 (* 2 i)) (aref f (+ (* 2 k) 1)) (aref f2 (+ (* 2 i) 1)))))
    ;; the stages run from the last factor to the first; stage I has the stride of the radixes before it
    (loop (setq stages (+ stages 1))
          (when (= (aref *celt-fft-factors* (+ fac (* 2 stages) -1)) 1) (return)))
    (loop for i from (- stages 1) downto 0 do
      (let ((m (aref *celt-fft-factors* (+ fac (* 2 i) 1)))
            (m2 (if (/= i 0) (aref *celt-fft-factors* (+ fac (* 2 i) -1)) 1))
            (fstride 1))
        (declare (type (signed-byte 32) m m2 fstride))
        (dotimes (j i) (setq fstride (* fstride (aref *celt-fft-factors* (+ fac (* 2 j))))))
        (case (aref *celt-fft-factors* (+ fac (* 2 i)))
          (2 (ki-bfly2 cl (ash fstride shift) m fstride m2))
          (4 (ki-bfly4 cl (ash fstride shift) m fstride m2))
          (3 (ki-bfly3 cl (ash fstride shift) m fstride m2))
          (t (ki-bfly5 cl (ash fstride shift) m fstride m2)))))))

;;; ---- the inverse MDCT (4.3.7, mdct.c) -----------------------------------------------------

(defmacro trig (k) `(aref *celt-s16* (+ celt-mdct-twiddles960 ,k)))

(defun celt-mdct-backward (cl in out shift stride)
  "clt_mdct_backward: the inverse MDCT of 1920 >> SHIFT points of the bins at IN of FREQ (STRIDE apart), windowed
   and added at OUT of IMDCT-X: N/2 + 120 samples, the first 120 added to what is there"
  (declare (type celt cl) (type (signed-byte 32) in out stride) (type (integer 0 3) shift))
  (let* ((n (ash 1920 (- shift))) (n2 (ash n -1)) (n4 (ash n -2))
         (sine (truncate (+ 25736 n2) n))                ; QCONST16(0.7853981f, 15): sin(x) ~= x
         (freq (cl-freq cl)) (f (cl-fft-f cl)) (f2 (cl-fft-f2 cl)) (x (cl-imdct-x cl)))
    (declare (type (signed-byte 32) n n2 n4) (type s16 sine))
    ;; the rotation before the FFT
    (dotimes (i n4)
      (let* ((x1 (aref freq (+ in (* 2 i stride))))
             (x2 (aref freq (+ in (* stride (- n2 1)) (- (* 2 i stride)))))
             (ta (trig (ash i shift))) (tb (trig (ash (- n4 i) shift)))
             (yr (add32 (- (s-mul x2 ta)) (s-mul x1 tb)))
             (yi (sub32 (- (s-mul x2 tb)) (s-mul x1 ta))))
        (declare (type s32 x1 x2 yr yi))
        (setf (aref f2 (* 2 i)) (sub32 yr (s-mul yi sine))
              (aref f2 (+ (* 2 i) 1)) (add32 yi (s-mul yr sine)))))
    (celt-ifft cl shift)
    ;; the rotation after it
    (dotimes (i n4)
      (let* ((re (aref f (* 2 i))) (im (aref f (+ (* 2 i) 1)))
             (ta (trig (ash i shift))) (tb (trig (ash (- n4 i) shift)))
             (yr (sub32 (s-mul re ta) (s-mul im tb)))
             (yi (add32 (s-mul im ta) (s-mul re tb))))
        (declare (type s32 re im yr yi))
        (setf (aref f (* 2 i)) (sub32 yr (s-mul yi sine))
              (aref f (+ (* 2 i) 1)) (add32 yi (s-mul yr sine)))))
    ;; the middle of the window in order
    (dotimes (i n4)
      (setf (aref f2 (* 2 i)) (fit s32 (- (aref f (* 2 i))))
            (aref f2 (+ (* 2 i) 1)) (aref f (- n2 1 (* 2 i)))))
    ;; mirrored on both sides for the TDAC, windowed over the overlap
    (let ((o (- out (ash (- n2 celt-overlap) -1))) (h (ash celt-overlap -1)))
      (declare (type (signed-byte 32) o h))
      (dotimes (i n4)
        (let ((x1 (aref f2 (- n4 1 i))))
          (if (< i (- n4 h))
              (setf (aref x (+ o n2 -1 (- i))) x1)
              (let ((w (- i (- n4 h))))
                (setf (aref x (+ o (- n4 h) w)) (sub32 (aref x (+ o (- n4 h) w)) (mult16-32-q15 (window w) x1))
                      (aref x (+ o n2 -1 (- i))) (add32 (aref x (+ o n2 -1 (- i)))
                                                        (mult16-32-q15 (window (- celt-overlap 1 w)) x1)))))))
      (dotimes (i n4)
        (let ((x2 (aref f2 (+ n4 i))))
          (if (< i (- n4 h))
              (setf (aref x (+ o n2 i)) x2)
              (let ((w (- i (- n4 h))))
                (setf (aref x (+ o n -1 (- (- n4 h)) (- w))) (mult16-32-q15 (window w) x2)
                      (aref x (+ o n2 i)) (mult16-32-q15 (window (- celt-overlap 1 w)) x2)))))))))

(defun celt-inv-mdcts (cl short-blocks cc lm)
  "compute_inv_mdcts: the inverse MDCT of each channel's bins in FREQ, one long or SHORT-BLOCKS short ones, with
   the overlap of the frame before added, into the last N samples of each channel's DECODE-MEM"
  (declare (type celt cl) (type (integer 0 8) short-blocks) (type (integer 1 2) cc) (type (integer 0 3) lm))
  (let* ((n (ash celt-short-mdct-size lm)) (mem (cl-decode-mem cl)) (x (cl-imdct-x cl))
         (n2 (if (> short-blocks 0) celt-short-mdct-size n)) (bb (if (> short-blocks 0) short-blocks 1)))
    (declare (type (signed-byte 32) n n2 bb))
    (dotimes (c cc)
      (let ((out (- (+ (* c decode-mem-ch) decode-buffer-size) n))
            (ovl (+ (* c decode-mem-ch) decode-buffer-size)))
        (declare (type (signed-byte 32) out ovl))
        (dotimes (j celt-overlap) (setf (aref x j) 0))
        (dotimes (b bb)
          (celt-mdct-backward cl (+ b (* c n2 bb)) (* n2 b) (if (> short-blocks 0) celt-max-lm (- celt-max-lm lm)) bb))
        (dotimes (j n)
          (setf (aref mem (+ out j)) (if (< j celt-overlap) (add32 (aref x j) (aref mem (+ ovl j))) (aref x j))))
        (dotimes (j celt-overlap) (setf (aref mem (+ ovl j)) (aref x (+ n j))))))))

;;; ---- the post-filter and the de-emphasis (4.3.7.1, 4.3.7.2) ---------------------------------

(declaim (type (simple-array (signed-byte 16) (9)) *comb-gains*))
(defparameter *comb-gains*          ; the taps of each tapset, Q15: 0.3066406250, 0.2170410156, 0.1296386719 ...
  (make-array 9 :element-type '(signed-byte 16) :initial-contents '(10048 7112 4248 15200 8784 0 26208 3280 0)))

(defun celt-comb-filter (cl y t0 t1 n g0 g1 tapset0 tapset1)
  "comb_filter: the post-filter in place on the N samples at Y of DECODE-MEM, the filter of the period T1, the gain
   G1 and TAPSET1, cross-faded over the first 120 samples from that of T0, G0 and TAPSET0"
  (declare (type celt cl) (type (signed-byte 32) y t0 t1 n) (type s16 g0 g1) (type (integer 0 2) tapset0 tapset1))
  (let* ((x (cl-decode-mem cl))
         (g00 (fit s16 (mult16-16-q15 g0 (aref *comb-gains* (* 3 tapset0)))))
         (g01 (fit s16 (mult16-16-q15 g0 (aref *comb-gains* (+ (* 3 tapset0) 1)))))
         (g02 (fit s16 (mult16-16-q15 g0 (aref *comb-gains* (+ (* 3 tapset0) 2)))))
         (g10 (fit s16 (mult16-16-q15 g1 (aref *comb-gains* (* 3 tapset1)))))
         (g11 (fit s16 (mult16-16-q15 g1 (aref *comb-gains* (+ (* 3 tapset1) 1)))))
         (g12 (fit s16 (mult16-16-q15 g1 (aref *comb-gains* (+ (* 3 tapset1) 2))))))
    (declare (type s16 g00 g01 g02 g10 g11 g12))
    (dotimes (i (min n celt-overlap))
      (let* ((f (fit s16 (mult16-16-q15 (window i) (window i)))) (nf (- 32767 f)) (k (+ y i)))
        (declare (type s16 f nf) (type (signed-byte 32) k))
        (setf (aref x k)
              (fit s32 (+ (aref x k)
                          (mult16-32-q15 (fit s16 (mult16-16-q15 nf g00)) (aref x (- k t0)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 nf g01)) (aref x (- k t0 1)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 nf g01)) (aref x (+ (- k t0) 1)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 nf g02)) (aref x (- k t0 2)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 nf g02)) (aref x (+ (- k t0) 2)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 f g10)) (aref x (- k t1)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 f g11)) (aref x (- k t1 1)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 f g11)) (aref x (+ (- k t1) 1)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 f g12)) (aref x (- k t1 2)))
                          (mult16-32-q15 (fit s16 (mult16-16-q15 f g12)) (aref x (+ (- k t1) 2))))))))
    (loop for i from celt-overlap below n do
      (let ((k (+ y i)))
        (declare (type (signed-byte 32) k))
        (setf (aref x k)
              (fit s32 (+ (aref x k)
                          (mult16-32-q15 g10 (aref x (- k t1)))
                          (mult16-32-q15 g11 (aref x (- k t1 1)))
                          (mult16-32-q15 g11 (aref x (+ (- k t1) 1)))
                          (mult16-32-q15 g12 (aref x (- k t1 2)))
                          (mult16-32-q15 g12 (aref x (+ (- k t1) 2))))))))))

(defun celt-deemphasis (cl n cc pcm at)
  "deemphasis: the N samples of each channel at the end of DECODE-MEM through 1/(1 - alpha_p z^-1) (preemph
   {27853, 0, 4096, 8192}), every DOWNSAMPLE-th one rounded and saturated to 16 bits into PCM from AT, interleaved"
  (declare (type celt cl) (type (signed-byte 32) n at) (type (integer 1 2) cc)
           (type (simple-array (signed-byte 16) (2880)) pcm))
  (let ((x (cl-decode-mem cl)) (ds (cl-downsample cl)) (count 0))
    (declare (type (signed-byte 32) count))
    (dotimes (c cc)
      (let ((m (aref (cl-preemph-mem cl) c)) (src (- (+ (* c decode-mem-ch) decode-buffer-size) n)) (k 0))
        (declare (type s32 m) (type (signed-byte 32) src k))
        (dotimes (j n)
          (let* ((tmp (add32 (aref x (+ src j)) m)))
            (declare (type s32 tmp))
            (setq m (mult16-32-q15 27853 tmp))           ; coef[1] is 0
            (setq tmp (shl32 (mult16-32-q15 8192 tmp) 2))
            (when (= count 0)
              (setf (aref pcm (+ at (* k cc) c)) (max -32768 (min 32767 (pshr32 tmp sig-shift)))))   ; SIG2WORD16
            (setq count (+ count 1))
            (when (= count ds) (setq k (+ k 1) count 0))))
        (setf (aref (cl-preemph-mem cl) c) m)))))

;;; ---- a frame's synthesis (celt_decode_with_ec) ----------------------------------------------

(defun celt-clear-x (cl c n start end m)
  "the bins of X (and Y) below band START and above band END are 0"
  (declare (type celt cl) (type (integer 1 2) c) (type (signed-byte 32) n m) (type (integer 0 21) start end))
  (dotimes (ch c)
    (dotimes (i (* m (ebands start))) (setf (nrm cl (+ nrm-x (* ch n) i)) 0))
    (loop for i from (* m (ebands end)) below n do (setf (nrm cl (+ nrm-x (* ch n) i)) 0))))

(defun celt-synthesis (cl c lm n)
  "from the vectors of the frame to the samples of each channel at the end of DECODE-MEM, the post-filter of the
   frame before and of this frame applied: anti-collapse, the amplitudes (0 in a silent frame), the bins, the
   inverse MDCT and the post-filter"
  (declare (type celt cl) (type (integer 1 2) c) (type (integer 0 3) lm) (type (signed-byte 32) n))
  (let* ((cc (cl-channels cl)) (start (cl-start cl)) (end (cl-end cl)) (m (ash 1 lm))
         (freq (cl-freq cl)) (mem (cl-decode-mem cl)))
    (declare (type (signed-byte 32) m))
    (when (= (cl-anti-collapse-on cl) 1) (celt-anti-collapse cl c lm n start end (cl-rng cl)))
    (celt-log2-amp cl start end c 0)
    (when (= (cl-silence cl) 1)
      (dotimes (i (* c celt-nb-ebands))
        (setf (aref (cl-band-e cl) i) 0 (aref (cl-old-band-e cl) i) (* -28 1024))))
    (celt-denormalise cl end c m n)
    ;; the samples of the frame before move back by N
    (dotimes (ch cc)
      (let ((base (* ch decode-mem-ch)))
        (dotimes (i (- decode-buffer-size n)) (setf (aref mem (+ base i)) (aref mem (+ base n i))))))
    ;; no bins below START, nor above END or the output's Nyquist rate
    (let ((bound (* m (ebands end))))
      (declare (type (signed-byte 32) bound))
      (when (/= (cl-downsample cl) 1) (setq bound (min bound (truncate n (cl-downsample cl)))))
      (dotimes (ch c)
        (dotimes (i (* m (ebands start))) (setf (aref freq (+ (* ch n) i)) 0))
        (loop for i from bound below n do (setf (aref freq (+ (* ch n) i)) 0))))
    ;; a mono frame to a stereo output, or a stereo frame to a mono output
    (cond ((and (= cc 2) (= c 1))
           (dotimes (i n) (setf (aref freq (+ n i)) (aref freq i))))
          ((and (= cc 1) (= c 2))
           (dotimes (i n) (setf (aref freq i) (ash (add32 (aref freq i) (aref freq (+ n i))) -1)))))
    (celt-inv-mdcts cl (if (= (cl-transient cl) 1) m 0) cc lm)
    ;; 4.3.7.1: the post-filter of the frame before over the first 120 samples, cross-faded from that of the
    ;; frame before it, then that of this frame from sample 120, cross-faded from that of the frame before
    (setf (cl-pf-period cl) (max (cl-pf-period cl) combfilter-minperiod)
          (cl-pf-period-old cl) (max (cl-pf-period-old cl) combfilter-minperiod))
    (dotimes (ch cc)
      (let ((y (- (+ (* ch decode-mem-ch) decode-buffer-size) n)))
        (celt-comb-filter cl y (cl-pf-period-old cl) (cl-pf-period cl) celt-short-mdct-size
                          (cl-pf-gain-old cl) (cl-pf-gain cl) (cl-pf-tapset-old cl) (cl-pf-tapset cl))
        (when (/= lm 0)
          (celt-comb-filter cl (+ y celt-short-mdct-size) (cl-pf-period cl) (cl-pf-pitch cl)
                            (- n celt-short-mdct-size) (cl-pf-gain cl) (cl-pf-gain-new cl)
                            (cl-pf-tapset cl) (cl-pf-tapset-new cl)))))))
