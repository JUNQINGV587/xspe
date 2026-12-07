;;;; ecround.lisp - the range decoder of src/lib/opus/ecdec.lisp against the encoder of ecenc.lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Rounds of random symbols of every kind ([RFC6716] 4.1: ec_decode with
;;;; ec_dec_update, ec_decode_bin, ec_dec_bit_logp, ec_dec_icdf with random
;;;; tables, ec_dec_uint and the raw bits of ec_dec_bits), coded into a
;;;; buffer of the wide space of a random size, then decoded. The decoder
;;;; must give each symbol back with the encoder's ec_tell after it, and end
;;;; with the encoder's final range (section 6). A round whose symbols do not
;;;; fit its buffer (the encoder's error) is only counted. Each round's
;;;; ec_tell_frac values and final range go into an FNV-1a hash, which the
;;;; same rounds through entenc.c and entdec.c of Appendix A also give.

(in-package :lib.opus)

(declaim (type u32 *seed* *hash*))
(defparameter *seed* 1)
(defparameter *hash* 0)

(defun rnd ()
  "the next value of the LCG (Numerical Recipes' constants)"
  (setq *seed* (wrap 32 (+ (* *seed* 1664525) 1013904223))))

(defun below (n)
  "a random value below N, from the LCG's high bits"
  (declare (type (integer 1 #xFFFFFFFF) n))
  (floor (* (rnd) n) #x100000000))

(defun fnv (x)
  (declare (type (unsigned-byte 32) x))
  (dotimes (i 4)
    (setq *hash* (wrap 32 (* (logxor *hash* (ldb (byte 8 (* 8 i)) x)) 16777619)))))

(defconstant ec-buf #x10000000)
(defconstant max-ops 64)

;; a round's symbols: the kind, the operands A and B, the symbol V, and the encoder's ec_tell after it
(declaim (type (simple-array (unsigned-byte 32) (64)) *op* *a* *b* *v* *tell*)
         (type (simple-array (unsigned-byte 8) (1024)) *icdf*))
(defparameter *op* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *a* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *b* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *v* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *tell* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
;; the round's ICDF tables, 16 bytes each: symbol I's table at 16*I
(defparameter *icdf* (make-array 1024 :element-type '(unsigned-byte 8) :initial-element 0))

(declaim (type ece *enc*) (type ec *dec*))
(defparameter *enc* (make-ece))
(defparameter *dec* (make-ec))

(defun make-icdf (i ftb)
  "a random table of 2 to 16 symbols at 16*I, of a total 2^FTB, each symbol at least 1 -> its symbols"
  (declare (type (integer 0 63) i) (type (integer 1 8) ftb))
  (let* ((total (ash 1 ftb)) (n (+ 2 (below (min 15 (- total 1))))) (left total))
    (declare (type (unsigned-byte 32) n left))
    ;; each symbol but the last takes a random share of what is left, leaving 1 for each one after it
    (dotimes (k (- n 1))
      (let ((p (+ 1 (below (- left (- n k) -1)))))
        (setq left (- left p))
        (setf (aref *icdf* (+ (* 16 i) k)) left)))
    (setf (aref *icdf* (+ (* 16 i) (- n 1))) 0)
    n))

(defun make-symbol (i)
  "the round's symbol I, random, encoded"
  (declare (type (integer 0 63) i))
  (let ((op (below 6)) (a 0) (b 0) (v 0))
    (declare (type (unsigned-byte 32) a b v))
    (case op
      (0 (setq a (+ 2 (below #xFFFF)))                     ; ec_encode: a total up to 2^16, a span within it
         (setq v (below a) b (+ v 1 (below (- a v))))
         (ece-encode *enc* v b a))
      (1 (setq a (+ 1 (below 15)))                         ; ec_encode_bin
         (setq v (below (ash 1 a)) b (+ v 1 (below (- (ash 1 a) v))))
         (ece-encode *enc* v b (ash 1 a)))
      (2 (setq a (+ 1 (below 15)) v (if (= (below 4) 0) 1 0))  ; ec_enc_bit_logp
         (ece-bit-logp *enc* v a))
      (3 (setq a (+ 1 (below 8)) b (make-icdf i a) v (below b))  ; ec_enc_icdf
         (ece-icdf *enc* v *icdf* (* 16 i) a))
      (4 (setq a (max 2 (ash (rnd) (- (below 31)))) v (below a))  ; ec_enc_uint
         (ece-uint *enc* v a))
      (t (setq a (+ 1 (below 25)) v (logand (rnd) (- (ash 1 a) 1)))  ; ec_enc_bits
         (ece-bits *enc* v a)))
    (setf (aref *op* i) op (aref *a* i) a (aref *b* i) b (aref *v* i) v (aref *tell* i) (ece-tell *enc*))))

(defun decode-symbol (i)
  "the round's symbol I, decoded -> 1 when it is the symbol encoded and ec_tell is the encoder's"
  (declare (type (integer 0 63) i))
  (let ((a (aref *a* i)) (b (aref *b* i)) (v (aref *v* i)) (got 0))
    (declare (type (unsigned-byte 32) got))
    (case (aref *op* i)
      (0 (let ((s (ec-decode *dec* a)))
           ;; the symbol is the span that holds S: the encoder's span, when the decoder is right
           (setq got (if (and (>= s v) (< s b)) v (+ s #x10000)))
           (ec-dec-update *dec* v b a)))
      (1 (let ((s (ec-decode-bin *dec* a)))
           (setq got (if (and (>= s v) (< s b)) v (+ s #x10000)))
           (ec-dec-update *dec* v b (ash 1 a))))
      (2 (setq got (ec-dec-bit-logp *dec* a)))
      (3 (setq got (ec-dec-icdf *dec* *icdf* (* 16 i) a)))
      (4 (setq got (ec-dec-uint *dec* a)))
      (t (setq got (ec-dec-bits *dec* a))))
    (fnv (ec-tell-frac *dec*))
    (if (and (= got v) (= (ec-tell *dec*) (aref *tell* i))) 1 0)))

(defun rounds (n)
  (declare (type u32 n))
  (let ((ok 0) (full 0) (bad 0))
    (declare (type u32 ok full bad))
    (setq *hash* 2166136261)
    (dotimes (r n)
      (let ((size (+ 1 (below 300))) (count (+ 1 (below max-ops))))
        (dotimes (k (+ size 8)) (wmem-write 8 (+ ec-buf k) #x5A))
        (ece-init *enc* ec-buf size)
        (dotimes (i count) (make-symbol i))
        (let ((rng (ece-rng *enc*)))
          (ece-done *enc*)
          (if (= (ece-error *enc*) 1)
              (setq full (+ full 1))
              (let ((good 1))
                (declare (type (unsigned-byte 1) good))
                (ec-init *dec* ec-buf size)
                (dotimes (i count) (when (= (decode-symbol i) 0) (setq good 0)))
                (fnv (ec-rng *dec*))
                (if (and (= good 1) (= (ec-rng *dec*) rng) (= (ec-error *dec*) 0))
                    (setq ok (+ ok 1))
                    (setq bad (+ bad 1))))))))
    (host-write-udec n) (host-write-string " rounds: ") (host-write-udec ok) (host-write-string " decoded as coded, ")
    (host-write-udec full) (host-write-string " too large for their buffer, ") (host-write-udec bad)
    (host-write-string " wrong; hash ") (host-write-hex *hash* 8) (host-newline)))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (rounds 20000))

#-ctil (main)
