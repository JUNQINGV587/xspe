;;;; bits.lisp - the 680x0 bit operations: BTST BCHG BCLR BSET, and the 68020's bit fields.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] "BTST" ...: on a data register the bit number is taken modulo
;;;; 32 (a long operation), in memory modulo 8 (a byte); Z is the bit's
;;;; complement before the operation, the other codes kept. The number is
;;;; Dn or an immediate byte (the extension word's low byte).
;;;;
;;;; Bit fields [M68000PM] "BFCHG" ... (68020 and later, not the CPU32):
;;;; the second word holds the offset (Do: Dn, a signed 32-bit offset; else
;;;; 0-31) and the width (Dw: Dn modulo 32; else 1-31; 0 means 32). In a
;;;; data register the field is taken from bit 31 down, the offset modulo
;;;; 32, wrapping round to bit 31; in memory from the byte at the base
;;;; address plus the offset divided by 8 (rounded down: a negative offset
;;;; goes below the base), at most five bytes, bit 7 first. N and Z from
;;;; the field (before a change), V and C cleared, X kept.

(in-package :isa.m68k)

(defmacro def-bitop (name-d name-i op doc)
  `(progn
     ,@(mapcar
        (lambda (name)
          `(defm68k ,name
             (:doc ,doc)
             (let ((num ,(if (eq name name-d) '(reg d dx) '(wrap 8 (next-word)))))
               (with-ea (loc ea 1)
                 (let* ((sz (if (= (loc-kind loc) 0) 32 8))
                        (bit (logand num (- sz 1)))
                        (v (if (= sz 32) (reg d (wrap 3 loc)) (loc-read 8 loc))))
                   (set-reg-field sr z (- 1 (bit-at v bit)))
                   ,@(when op
                       `((let ((r ,(ecase op
                                     (:chg '(logxor v (ash 1 bit)))
                                     (:clr '(logand v (lognot (ash 1 bit))))
                                     (:set '(logior v (ash 1 bit))))))
                           (if (= sz 32) (set-reg d (wrap 3 loc) (wrap 32 r)) (loc-write 8 loc (wrap 8 r)))))))))))
        (list name-d name-i))))

(def-bitop btst.d.ea btst.i.ea nil "BTST: Z <- not the bit")
(def-bitop bchg.d.ea bchg.i.ea :chg "BCHG: test, then invert the bit")
(def-bitop bclr.d.ea bclr.i.ea :clr "BCLR: test, then clear the bit")
(def-bitop bset.d.ea bset.i.ea :set "BSET: test, then set the bit")

;;; ---- bit fields ---------------------------------------------------------------

;; the offset and width of the second word's o2 (Do and 5 bits) and o3 (Dw and 5 bits)
(defmacro bf-offset () `(if (= (bit-at o2 5) 1) (sext 32 (reg d (wrap 3 o2))) (wrap 5 o2)))
(defmacro bf-width () `(let ((w (wrap 5 (if (= (bit-at o3 5) 1) (reg d (wrap 3 o3)) o3)))) (if (= w 0) 32 w)))

;; BODY with OLD the field's value (W bits at offset OFF); NEW-FORM (or
;; nil) the value then written to the field: in a data register or memory
(defmacro with-bitfield ((old off w) new-form &body body)
  (let ((reg-write (when new-form
                     `((let ((nv (logand ,new-form (ones ,w))))
                         (set-reg d rn (rotr 32 (logior (logand rot (lognot (ash (ones ,w) (- 32 ,w))))
                                                        (ash nv (- 32 ,w)))
                                             (wrap 5 ,off)))))))
        (mem-write (when new-form
                     `((let* ((nv (logand ,new-form (ones ,w)))
                              (nbytes (logior (logand bytes (lognot (ash (ones ,w) sh))) (ash nv sh))))
                         (dotimes (k nb)
                           (wr 8 (wrap 32 (+ base k)) (bit-field nbytes (* 8 (- nb 1 k)) 8))))))))
    `(let ((,off (bf-offset)) (,w (bf-width)))
       (feature-case
         (:full-ext
          (if (= (bit-field ea 3 3) 0)
              ;; Dn: the field from bit 31 - offset down, wrapping
              (let* ((rn (bit-field ea 0 3))
                     (rot (rotl 32 (reg d rn) (wrap 5 ,off)))
                     (,old (ash rot (- (- 32 ,w)))))
                ,@body
                ,@reg-write)
              ;; memory: the bytes from base + offset / 8 (rounded down)
              (with-ea (loc ea 1)
                (let* ((base (wrap 32 (+ (ea-address loc) (ash ,off -3))))
                       (bo (logand ,off 7))
                       (nb (ash (+ bo ,w 7) -3))
                       (bytes 0))
                  (dotimes (k nb)
                    (setq bytes (logior (ash bytes 8) (rd 8 (wrap 32 (+ base k))))))
                  (let* ((sh (- (* 8 nb) bo ,w))
                         (,old (logand (ash bytes (- sh)) (ones ,w))))
                    ,@body
                    ,@mem-write)))))
         (t (raise :illegal))))))

(defmacro bf-codes (v w)
  `(set-reg-fields sr n (bit-at ,v (- ,w 1)) z (b2i (= ,v 0)) v 0 c 0))

(defm68k bftst.ea.bf (:doc "BFTST <ea>{offset:width}")
  (with-bitfield (old off w) nil (bf-codes old w)))
(defm68k bfchg.ea.bf (:doc "BFCHG <ea>{offset:width}: the field inverted")
  (with-bitfield (old off w) (lognot old) (bf-codes old w)))
(defm68k bfclr.ea.bf (:doc "BFCLR <ea>{offset:width}: the field cleared")
  (with-bitfield (old off w) 0 (bf-codes old w)))
(defm68k bfset.ea.bf (:doc "BFSET <ea>{offset:width}: the field set")
  (with-bitfield (old off w) (ones w) (bf-codes old w)))
(defm68k bfextu.ea.bf.d (:doc "BFEXTU <ea>{offset:width},Dn: zero-extended")
  (with-bitfield (old off w) nil (bf-codes old w) (set-reg d d1 (wrap 32 old))))
(defm68k bfexts.ea.bf.d (:doc "BFEXTS <ea>{offset:width},Dn: sign-extended")
  (with-bitfield (old off w) nil
    (bf-codes old w)
    (set-reg d d1 (wrap 32 (- old (ash (bit-at old (- w 1)) w))))))
(defm68k bfffo.ea.bf.d (:doc "BFFFO <ea>{offset:width},Dn: the offset of the first set bit, or offset + width")
  (with-bitfield (old off w) nil
    (bf-codes old w)
    (set-reg d d1 (wrap 32 (+ off (- w (integer-length old)))))))
(defm68k bfins.d.ea.bf (:doc "BFINS Dn,<ea>{offset:width}: the codes from the value inserted")
  (with-bitfield (old off w) (reg d d1)
    (let ((nv (wrap w (reg d d1)))) (bf-codes nv w))))
