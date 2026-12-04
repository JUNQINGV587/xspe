;;;; bits.lisp - the VAX variable-length bit fields: EXTV EXTZV CMPV CMPZV INSV FFS FFC, and the branches on a bit BBx BBxx BBxxI.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Variable-Length Bit Field Instructions" *(unverified: every
;;;; fact of this file is from memory)*. A field is (pos, size, base): SIZE
;;;; bits (0-32; more is a reserved operand fault) from bit POS (a signed
;;;; longword) of the base, LSB-0 (docs/norm.md, the core's numbering). A
;;;; memory base is an address: the field begins at bit pos mod 8 of the
;;;; byte at base + floor(pos / 8), and only the bytes that hold it are
;;;; read or written. A register base Rn holds the field in Rn and Rn+1
;;;; (bits 32-63); there POS above 31 (with SIZE not 0) is a reserved
;;;; operand fault, and a field that reaches Rn+1 = PC is UNPREDICTABLE. A
;;;; field of size 0 is 0 and touches nothing.
;;;;
;;;; The branches on a bit are a field of size 1: BBS and BBC test it, BBSS
;;;; BBCS BBSC BBCC test it then set or clear it, BBSSI and BBCCI do so
;;;; interlocked (one processor: the same). The condition codes are kept.

(in-package :isa.vax)

;; the field's reserved operand check: -> t when it is a fault
(defmacro field-bad (pos size base)
  `(or (> ,size 32) (and (loc-reg-p ,base) (/= ,size 0) (> ,pos 31))))

;; the SIZE-bit field at (POS, BASE), zero-extended
(defvaxfn field-read ((pos (unsigned-byte 32)) (size (unsigned-byte 8)) (base (unsigned-byte 33)))
  (cond ((= size 0) 0)
        ((loc-reg-p base)
         (let ((n (wrap 4 base)))
           (if (<= (+ pos size) 32)
               (bit-field (reg r n) pos size)
               (if (>= n 14)
                   (progn (unpredictable +unpred-field+) 0)
                   (bit-field (logior (reg r n) (ash (reg r (+ n 1)) 32)) pos size)))))
        (t
         (let* ((p (sext 32 pos)) (a (wrap 32 (+ (loc-val base) (ash p -3)))) (o (wrap 3 p))
                (nb (ash (+ o size 7) -3)) (v 0))
           (dotimes (i nb)
             (setq v (logior v (ash (rd 8 (wrap 32 (+ a i))) (* 8 i)))))
           (bit-field v o size)))))

;; OLD with its SIZE bits at POS replaced by V's low SIZE bits (SIZE and
;; POS variable: dpb takes a constant size)
(defmacro deposit (v size pos old)
  `(let ((o ,old)) (logxor o (logand (logxor o (ash ,v ,pos)) (ones ,size ,pos)))))

;; write the low SIZE bits of V into the field at (POS, BASE)
(defvaxfn field-write ((pos (unsigned-byte 32)) (size (unsigned-byte 8)) (base (unsigned-byte 33))
                       (v (unsigned-byte 32)))
  (cond ((= size 0) 0)
        ((loc-reg-p base)
         (let ((n (wrap 4 base)))
           (if (<= (+ pos size) 32)
               (set-reg r n (deposit v size pos (reg r n)))
               (if (>= n 14)
                   (unpredictable +unpred-field+)
                   (let ((x (deposit v size pos (logior (reg r n) (ash (reg r (+ n 1)) 32)))))
                     (set-reg r n (wrap 32 x))
                     (set-reg r (+ n 1) (bit-field x 32 32)))))
           0))
        (t
         (let* ((p (sext 32 pos)) (a (wrap 32 (+ (loc-val base) (ash p -3)))) (o (wrap 3 p))
                (nb (ash (+ o size 7) -3)) (old 0))
           (dotimes (i nb)
             (setq old (logior old (ash (rd 8 (wrap 32 (+ a i))) (* 8 i)))))
           (let ((x (deposit v size o old)))
             (dotimes (i nb)
               (wr 8 (wrap 32 (+ a i)) (bit-field x (* 8 i) 8))))
           0))))

(defmacro def-ext (name signed)
  `(defvax ,name (pos size base dst)
     (:doc ,(format nil "~A pos.rl, size.rb, base.vb, dst.wl" name))
     (if (field-bad pos size base)
         (raise :reserved-operand)
         (let* ((f (mcall field-read pos size base))
                (r ,(if signed `(if (and (/= size 0) (= (bit-at f (- size 1)) 1)) (wrap 32 (- f (ash 1 size))) f) 'f)))
           (exit-if-raised)
           (put dst r)
           (set-reg-fields psl n (msb 32 r) z (zbit r) v 0 c 0)))))

(def-ext extv t)
(def-ext extzv nil)

(defmacro def-cmpv (name signed)
  `(defvax ,name (pos size base src)
     (:doc ,(format nil "~A pos.rl, size.rb, base.vb, src.rl" name))
     (if (field-bad pos size base)
         (raise :reserved-operand)
         (let* ((f (mcall field-read pos size base))
                (r ,(if signed `(if (and (/= size 0) (= (bit-at f (- size 1)) 1)) (wrap 32 (- f (ash 1 size))) f) 'f)))
           (exit-if-raised)
           (cc-cmp 32 r src)))))

(def-cmpv cmpv t)
(def-cmpv cmpzv nil)

(defvax insv (src pos size base)
  (:doc "INSV src.rl, pos.rl, size.rb, base.vb")
  (if (field-bad pos size base)
      (raise :reserved-operand)
      (progn (mcall field-write pos size base src) (exit-if-raised))))

;; FFS, FFC: the first bit set (clear) of the field from STARTPOS; FINDPOS
;; is its position, or startpos + size with Z set when there is none
(defmacro def-ff (name want)
  `(defvax ,name (startpos size base findpos)
     (:doc ,(format nil "~A startpos.rl, size.rb, base.vb, findpos.wl" name))
     (if (field-bad startpos size base)
         (raise :reserved-operand)
         (let ((f (mcall field-read startpos size base)) (k 0) (found 0))
           (exit-if-raised)
           (loop while (and (< k size) (= found 0))
                 do (if (= (bit-at f k) ,want) (setq found 1) (setq k (+ k 1))))
           (put findpos (wrap 32 (+ startpos k)))
           (set-reg-fields psl n 0 z (- 1 found) v 0 c 0)))))

(def-ff ffs 1)
(def-ff ffc 0)

;; BBx pos.rl, base.vb, displ.bb: the bit at (pos, base); NEW, when given,
;; written after the test
(defmacro def-bb (name want &optional new)
  `(defvax ,name (pos base dst)
     (:doc ,(format nil "~A pos.rl, base.vb, displ.bb" name))
     (if (field-bad pos 1 base)
         (raise :reserved-operand)
         (let ((b (mcall field-read pos 1 base)))
           (exit-if-raised)
           ,@(when new `((mcall field-write pos 1 base ,new) (exit-if-raised)))
           (when (= b ,want) (branch-to dst))))))

(def-bb bbs 1) (def-bb bbc 0)
(def-bb bbss 1 1) (def-bb bbcs 0 1) (def-bb bbsc 1 0) (def-bb bbcc 0 0)
(def-bb bbssi 1 1) (def-bb bbcci 0 0)
