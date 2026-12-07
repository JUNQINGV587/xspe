;;;; ecenc.lisp - the range encoder of Opus, for the range decoder's test.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [RFC6716] 5.1 and celt/entenc.c of Appendix A (ec_enc_init, ec_encode,
;;;; ec_encode_bin, ec_enc_bit_logp, ec_enc_icdf, ec_enc_uint, ec_enc_bits,
;;;; ec_enc_done, with the carry propagation of ec_enc_carry_out). The
;;;; decoder's test codes random symbols with it into guest memory and
;;;; decodes them: the same symbols, the same ec_tell at each step, and the
;;;; decoder's final range equal to the encoder's (RFC 6716 section 6).

(in-package :lib.opus)

(defstruct (ece (:conc-name ece-))
  (buf 0 :type (unsigned-byte 64))
  (storage 0 :type (unsigned-byte 32))
  (offs 0 :type (unsigned-byte 32))
  (end-offs 0 :type (unsigned-byte 32))
  (end-window 0 :type (unsigned-byte 32))
  (nend-bits 0 :type (signed-byte 32))
  (nbits-total 0 :type (signed-byte 32))
  (rng 0 :type (unsigned-byte 32))
  (val 0 :type (unsigned-byte 32))
  (ext 0 :type (unsigned-byte 32))
  (rem -1 :type (signed-byte 32))
  (error 0 :type (unsigned-byte 1)))

(defun ece-write-byte (e v)
  (declare (type ece e) (type (unsigned-byte 32) v))
  (if (>= (+ (ece-offs e) (ece-end-offs e)) (ece-storage e))
      (setf (ece-error e) 1)
      (progn (wmem-write 8 (+ (ece-buf e) (ece-offs e)) (wrap 8 v))
             (setf (ece-offs e) (+ (ece-offs e) 1)))))

(defun ece-write-byte-at-end (e v)
  (declare (type ece e) (type (unsigned-byte 32) v))
  (if (>= (+ (ece-offs e) (ece-end-offs e)) (ece-storage e))
      (setf (ece-error e) 1)
      (progn (setf (ece-end-offs e) (+ (ece-end-offs e) 1))
             (wmem-write 8 (+ (ece-buf e) (- (ece-storage e) (ece-end-offs e))) (wrap 8 v)))))

(defun ece-carry-out (e c)
  (declare (type ece e) (type (signed-byte 32) c))
  (if (/= c 255)
      (let ((carry (ash c -8)))
        (when (>= (ece-rem e) 0) (ece-write-byte e (+ (ece-rem e) carry)))
        (loop while (> (ece-ext e) 0) do
          (ece-write-byte e (logand (+ 255 carry) 255))
          (setf (ece-ext e) (- (ece-ext e) 1)))
        (setf (ece-rem e) (logand c 255)))
      (setf (ece-ext e) (+ (ece-ext e) 1))))

(defun ece-normalize (e)
  (declare (type ece e))
  (loop while (<= (ece-rng e) ec-code-bot) do
    (ece-carry-out e (ash (ece-val e) -23))
    (setf (ece-val e) (logand (ash (ece-val e) 8) (- ec-code-top 1))
          (ece-rng e) (wrap 32 (ash (ece-rng e) 8))
          (ece-nbits-total e) (+ (ece-nbits-total e) 8))))

(defun ece-init (e buf size)
  (declare (type ece e) (type (unsigned-byte 64) buf) (type (unsigned-byte 32) size))
  (setf (ece-buf e) buf (ece-end-offs e) 0 (ece-end-window e) 0 (ece-nend-bits e) 0 (ece-nbits-total e) 33
        (ece-offs e) 0 (ece-rng e) ec-code-top (ece-rem e) -1 (ece-val e) 0 (ece-ext e) 0 (ece-storage e) size
        (ece-error e) 0))

(defun ece-encode (e fl fh ft)
  (declare (type ece e) (type (unsigned-byte 32) fl fh ft))
  (let ((r (floor (ece-rng e) ft)))
    (if (> fl 0)
        (setf (ece-val e) (wrap 32 (+ (ece-val e) (- (ece-rng e) (* r (- ft fl)))))
              (ece-rng e) (wrap 32 (* r (- fh fl))))
        (setf (ece-rng e) (wrap 32 (- (ece-rng e) (* r (- ft fh))))))
    (ece-normalize e)))

(defun ece-bit-logp (e v logp)
  (declare (type ece e) (type (unsigned-byte 1) v) (type (integer 0 31) logp))
  (let* ((r (ece-rng e)) (l (ece-val e)) (s (ash r (- logp))) (r (- r s)))
    (when (= v 1) (setf (ece-val e) (wrap 32 (+ l r))))
    (setf (ece-rng e) (if (= v 1) s r))
    (ece-normalize e)))

(defun ece-icdf (e sym tab off ftb)
  (declare (type ece e) (type (unsigned-byte 32) sym off)
           (type (integer 0 16) ftb))
  (let ((r (ash (ece-rng e) (- ftb))))
    (if (> sym 0)
        (setf (ece-val e) (wrap 32 (+ (ece-val e) (- (ece-rng e) (* r (aref tab (+ off sym -1))))))
              (ece-rng e) (wrap 32 (* r (- (aref tab (+ off sym -1)) (aref tab (+ off sym))))))
        (setf (ece-rng e) (wrap 32 (- (ece-rng e) (* r (aref tab (+ off sym)))))))
    (ece-normalize e)))

(defun ece-bits (e fl bits)
  (declare (type ece e) (type (unsigned-byte 32) fl) (type (integer 1 25) bits))
  (let ((window (ece-end-window e)) (used (ece-nend-bits e)))
    (declare (type (unsigned-byte 32) window) (type (signed-byte 32) used))
    (when (> (+ used bits) 32)
      (loop
        (ece-write-byte-at-end e (logand window 255))
        (setq window (ash window -8) used (- used 8))
        (unless (>= used 8) (return))))
    (setf (ece-end-window e) (wrap 32 (logior window (ash fl used)))
          (ece-nend-bits e) (+ used bits)
          (ece-nbits-total e) (+ (ece-nbits-total e) bits))))

(defun ece-uint (e fl ft)
  (declare (type ece e) (type (unsigned-byte 32) fl) (type (integer 2 #xFFFFFFFF) ft))
  (let* ((ft1 (- ft 1)) (ftb (ec-ilog ft1)))
    (if (> ftb 8)
        (let* ((ftb (- ftb 8)) (ft2 (+ (ash ft1 (- ftb)) 1)) (f (ash fl (- ftb))))
          (ece-encode e f (+ f 1) ft2)
          (ece-bits e (logand fl (- (ash 1 ftb) 1)) ftb))
        (ece-encode e fl (+ fl 1) ft))))

(defun ece-tell (e)
  (declare (type ece e))
  (- (ece-nbits-total e) (ec-ilog (ece-rng e))))

(defun ece-done (e)
  (declare (type ece e))
  (let* ((l (- 32 (ec-ilog (ece-rng e))))
         (msk (ash (- ec-code-top 1) (- l)))
         (end (logand (wrap 32 (+ (ece-val e) msk)) (lognot msk))))
    (declare (type (signed-byte 32) l) (type (unsigned-byte 32) msk end))
    (when (>= (logior end msk) (wrap 32 (+ (ece-val e) (ece-rng e))))
      (setq l (+ l 1) msk (ash msk -1) end (logand (wrap 32 (+ (ece-val e) msk)) (lognot msk))))
    (loop while (> l 0) do
      (ece-carry-out e (ash end -23))
      (setq end (logand (ash end 8) (- ec-code-top 1)) l (- l 8)))
    (when (or (>= (ece-rem e) 0) (> (ece-ext e) 0)) (ece-carry-out e 0))
    (let ((window (ece-end-window e)) (used (ece-nend-bits e)))
      (declare (type (unsigned-byte 32) window) (type (signed-byte 32) used))
      (loop while (>= used 8) do
        (ece-write-byte-at-end e (logand window 255))
        (setq window (ash window -8) used (- used 8)))
      (when (= (ece-error e) 0)
        (loop for i from (ece-offs e) below (- (ece-storage e) (ece-end-offs e)) do
          (wmem-write 8 (+ (ece-buf e) i) 0))
        (when (> used 0)
          (if (>= (ece-end-offs e) (ece-storage e))
              (setf (ece-error e) 1)
              (let ((at (+ (ece-buf e) (- (ece-storage e) (ece-end-offs e) 1))))
                (when (and (>= (+ (ece-offs e) (ece-end-offs e)) (ece-storage e)) (< (- l) used))
                  (setq window (logand window (- (ash 1 (- l)) 1)))
                  (setf (ece-error e) 1))
                (wmem-write 8 at (logior (wmem-read 8 at) (wrap 8 window))))))))))
