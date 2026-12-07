;;;; ecdec.lisp - the range decoder of Opus ([RFC6716] 4.1).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every symbol of SILK and CELT goes through one range decoder over a
;;;; frame's bytes (4.1): VAL is the distance from the top of the current
;;;; range down to the coded value, RNG the size of the range. A symbol
;;;; narrows the range (4.1.2), and the range is kept above 2^23 by reading
;;;; a byte more (4.1.2.1, the normalization). Raw bits come from the other
;;;; end of the frame, LSB first (4.1.4). The decoder's final range (RNG
;;;; after the last symbol) must equal the encoder's (section 6, a MUST),
;;;; which is the exact test of every symbol decoded.
;;;;
;;;; The reference is celt/entdec.c, entcode.h and entcode.c of Appendix A
;;;; (ec_dec_init, ec_decode, ec_decode_bin, ec_dec_update, ec_dec_bit_logp,
;;;; ec_dec_icdf, ec_dec_uint, ec_dec_bits, ec_tell, ec_tell_frac), with its
;;;; constants (celt/mfrngcod.h): 8-bit symbols, a 32-bit code (EC_CODE_TOP
;;;; 2^31, EC_CODE_BOT 2^23, EC_CODE_EXTRA 7), a 32-bit window of raw bits,
;;;; EC_UINT_BITS 8, BITRES 3. Its arithmetic is on unsigned 32-bit values,
;;;; which C reduces modulo 2^32: so does WRAP here, also for a corrupt frame,
;;;; which decodes to something and is never a trap.
;;;;
;;;; The frame is in guest memory (the wide space, 4.1.1 reads past its end
;;;; as zeros).

(in-package :lib.opus)

(defconstant ec-code-top #x80000000)
(defconstant ec-code-bot #x800000)
(defconstant ec-code-extra 7)
(defconstant ec-uint-bits 8)
(defconstant bitres 3)                  ; ec_tell_frac counts eighths of a bit

(defstruct (ec (:conc-name ec-))
  (buf 0 :type (unsigned-byte 64))      ; the frame's first byte
  (storage 0 :type (unsigned-byte 32))  ; its bytes
  (offs 0 :type (unsigned-byte 32))     ; the bytes read from the front
  (end-offs 0 :type (unsigned-byte 32)) ; the bytes read from the end
  (end-window 0 :type (unsigned-byte 32))
  (nend-bits 0 :type (signed-byte 32))
  (nbits-total 0 :type (signed-byte 32))
  (rng 0 :type (unsigned-byte 32))
  (val 0 :type (unsigned-byte 32))
  (ext 0 :type (unsigned-byte 32))
  (rem 0 :type (unsigned-byte 8))
  (error 0 :type (unsigned-byte 1))
  (fill 0 :type (unsigned-byte 1)))     ; 1: each byte is #xFF, not read (the silence frame of opusdec.lisp)

(defun ec-read-byte (ec)
  (declare (type ec ec))
  (if (< (ec-offs ec) (ec-storage ec))
      (let ((b (if (= (ec-fill ec) 1) #xFF (wmem-read 8 (+ (ec-buf ec) (ec-offs ec))))))
        (setf (ec-offs ec) (+ (ec-offs ec) 1))
        b)
      0))

(defun ec-read-byte-from-end (ec)
  (declare (type ec ec))
  (if (< (ec-end-offs ec) (ec-storage ec))
      (progn (setf (ec-end-offs ec) (+ (ec-end-offs ec) 1))
             (if (= (ec-fill ec) 1) #xFF (wmem-read 8 (+ (ec-buf ec) (- (ec-storage ec) (ec-end-offs ec))))))
      0))

(defun ec-normalize (ec)
  "4.1.2.1: while the range is 2^23 or less, read a byte"
  (declare (type ec ec))
  (loop while (<= (ec-rng ec) ec-code-bot) do
    (setf (ec-nbits-total ec) (+ (ec-nbits-total ec) 8)
          (ec-rng ec) (wrap 32 (ash (ec-rng ec) 8)))
    (let ((sym (ec-rem ec)))
      (setf (ec-rem ec) (ec-read-byte ec))
      (let ((sym (ash (logior (ash sym 8) (ec-rem ec)) (- ec-code-extra 8))))
        (setf (ec-val ec) (logand (+ (ash (ec-val ec) 8) (logand #xFF (lognot sym))) (- ec-code-top 1)))))))

(defun ec-init (ec buf storage)
  "4.1.1: start decoding the STORAGE bytes at BUF (the wide space)"
  (declare (type ec ec) (type (unsigned-byte 64) buf) (type (unsigned-byte 32) storage))
  (ec-init-fill ec buf storage 0))

(defun ec-init-fill (ec buf storage fill)
  "ec-init, with each byte #xFF and none read when FILL is 1"
  (declare (type ec ec) (type (unsigned-byte 64) buf) (type (unsigned-byte 32) storage) (type bit fill))
  (setf (ec-buf ec) buf (ec-storage ec) storage (ec-fill ec) fill
        (ec-end-offs ec) 0 (ec-end-window ec) 0 (ec-nend-bits ec) 0
        (ec-nbits-total ec) (- (+ 32 1) (* (floor (- 32 ec-code-extra) 8) 8))
        (ec-offs ec) 0 (ec-rng ec) (ash 1 ec-code-extra) (ec-ext ec) 0 (ec-error ec) 0)
  (setf (ec-rem ec) (ec-read-byte ec))
  (setf (ec-val ec) (- (ec-rng ec) 1 (ash (ec-rem ec) (- ec-code-extra 8))))
  (ec-normalize ec))

(defun ec-decode (ec ft)
  "4.1.2 ec_decode: the cumulative frequency of the next symbol of a total FT"
  (declare (type ec ec) (type (integer 1 #xFFFFFFFF) ft))
  (setf (ec-ext ec) (floor (ec-rng ec) ft))
  (let ((s (floor (ec-val ec) (ec-ext ec))))
    (- ft (min (+ s 1) ft))))

(defun ec-decode-bin (ec bits)
  "ec_decode_bin: ec_decode of a total 2^BITS"
  (declare (type ec ec) (type (integer 0 16) bits))
  (setf (ec-ext ec) (ash (ec-rng ec) (- bits)))
  (let ((s (floor (ec-val ec) (ec-ext ec))))
    (- (ash 1 bits) (min (+ s 1) (ash 1 bits)))))

(defun ec-dec-update (ec fl fh ft)
  "4.1.2 ec_dec_update: the symbol of frequencies FL to FH of FT is decoded"
  (declare (type ec ec) (type (unsigned-byte 32) fl fh ft))
  (let ((s (wrap 32 (* (ec-ext ec) (- ft fh)))))
    (setf (ec-val ec) (wrap 32 (- (ec-val ec) s)))
    (setf (ec-rng ec) (if (> fl 0) (wrap 32 (* (ec-ext ec) (- fh fl))) (wrap 32 (- (ec-rng ec) s))))
    (ec-normalize ec)))

(defun ec-dec-bit-logp (ec logp)
  "4.1.3.1 ec_dec_bit_logp: a bit that is 1 with the probability 2^-LOGP"
  (declare (type ec ec) (type (integer 0 31) logp))
  (let* ((r (ec-rng ec)) (d (ec-val ec)) (s (ash r (- logp))) (ret (if (< d s) 1 0)))
    (when (= ret 0) (setf (ec-val ec) (- d s)))
    (setf (ec-rng ec) (if (= ret 1) s (- r s)))
    (ec-normalize ec)
    ret))

(defun ec-dec-icdf (ec tab off ftb)
  "4.1.3.3 ec_dec_icdf: a symbol by the inverse cumulative table at OFF of TAB, of a total 2^FTB"
  (declare (type ec ec) (type (unsigned-byte 32) off)
           (type (integer 0 16) ftb))
  (let* ((s (ec-rng ec)) (d (ec-val ec)) (r (ash s (- ftb))) (ret -1) (tt s))
    (declare (type (unsigned-byte 32) s tt) (type (signed-byte 32) ret))
    (loop
      (setq tt s ret (+ ret 1) s (wrap 32 (* r (aref tab (+ off ret)))))
      (unless (< d s) (return)))
    (setf (ec-val ec) (wrap 32 (- d s)) (ec-rng ec) (wrap 32 (- tt s)))
    (ec-normalize ec)
    ret))

(defun ec-dec-bits (ec bits)
  "4.1.4 ec_dec_bits: BITS raw bits from the end of the frame (BITS <= 25)"
  (declare (type ec ec) (type (integer 0 25) bits))
  (let ((window (ec-end-window ec)) (available (ec-nend-bits ec)))
    (declare (type (unsigned-byte 32) window) (type (signed-byte 32) available))
    (when (< available bits)
      (loop
        (setq window (wrap 32 (logior window (ash (ec-read-byte-from-end ec) available)))
              available (+ available 8))
        (unless (<= available 24) (return))))
    (let ((ret (logand window (- (ash 1 bits) 1))))
      (setf (ec-end-window ec) (ash window (- bits))
            (ec-nend-bits ec) (- available bits)
            (ec-nbits-total ec) (+ (ec-nbits-total ec) bits))
      ret)))

(defun ec-dec-uint (ec ft)
  "4.1.5 ec_dec_uint: a value below FT (FT > 1): its top 8 bits range-coded, the rest raw"
  (declare (type ec ec) (type (integer 2 #xFFFFFFFF) ft))
  (let* ((ft1 (- ft 1)) (ftb (ec-ilog ft1)))
    (if (> ftb ec-uint-bits)
        (let* ((ftb (- ftb ec-uint-bits))
               (ft2 (+ (ash ft1 (- ftb)) 1))
               (s (ec-decode ec ft2)))
          (ec-dec-update ec s (+ s 1) ft2)
          (let ((tt (logior (ash s ftb) (ec-dec-bits ec ftb))))
            (if (<= tt ft1)
                tt
                (progn (setf (ec-error ec) 1) ft1))))
        (let ((s (ec-decode ec ft)))
          (ec-dec-update ec s (+ s 1) ft)
          s))))

(defun ec-tell (ec)
  "4.1.6 ec_tell: the whole bits used so far"
  (declare (type ec ec))
  (- (ec-nbits-total ec) (ec-ilog (ec-rng ec))))

(defun ec-tell-frac (ec)
  "4.1.6.1 ec_tell_frac: the bits used so far, in eighths of a bit"
  (declare (type ec ec))
  (let* ((nbits (ash (ec-nbits-total ec) bitres))
         (l (ec-ilog (ec-rng ec)))
         (r (ash (ec-rng ec) (- 16 l))))
    (declare (type (unsigned-byte 32) r) (type (signed-byte 32) l))
    (dotimes (i bitres)
      (setq r (ash (* r r) -15))
      (let ((b (ash r -16)))
        (setq l (logior (ash l 1) b) r (ash r (- b)))))
    (- nbits l)))
