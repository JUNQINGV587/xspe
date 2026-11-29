;;;; bits.lisp - the canonical bit vocabulary of every semantics body.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Guest ISAs (PPU, SPU) and host helper ISAs (x86-64, SPIR-V) describe their
;;;; operations with the SAME forms, so ctil can match a guest operation's
;;;; meaning against host operations (instruction selection). Prefer these
;;;; macros over ad-hoc spellings of the same thing: one meaning, one form.
;;;;
;;;; Bit positions here are LSB-0 (bit 0 = least significant). An ISA whose
;;;; manuals number bits MSB-0 (PowerPC) converts in its own helpers.
;;;; Every width argument N must be a constant.

;; x modulo 2^n: the result of an n-bit register operation

(in-package :lps3)

(defmacro wrap (n x) `(ldb (byte ,n 0) ,x))

;; the low n bits of x read as a two's complement signed integer
(defmacro sext (n x)
  (let ((v (gensym "V")))
    `(let ((,v (ldb (byte ,n 0) ,x)))
       (the (signed-byte ,n) (if (logbitp ,(1- n) ,v) (- ,v ,(ash 1 n)) ,v)))))

;; bits [pos, pos+width) of x, LSB-0
(defmacro bit-field (x pos width) `(ldb (byte ,width ,pos) ,x))

;; 1 if bit pos of x is set, else 0
(defmacro bit-at (x pos) `(ldb (byte 1 ,pos) ,x))

;; 1 for true, 0 for false
(defmacro b2i (test) `(if ,test 1 0))

;; n-bit rotates; the count is taken modulo n
(defmacro rotl (n x k)
  (let ((v (gensym "V")) (s (gensym "S")))
    `(let ((,v (ldb (byte ,n 0) ,x)) (,s (mod ,k ,n)))
       (ldb (byte ,n 0) (logior (ash ,v ,s) (ash ,v (- ,s ,n)))))))

(defmacro rotr (n x k) `(rotl ,n ,x (- ,n (mod ,k ,n))))

;; reverse the bytes of an n-bit value (n a multiple of 8)
(defmacro bswap (n x)
  (let ((v (gensym "V")))
    `(let ((,v ,x))
       (logior ,@(loop for i below (floor n 8)
                       collect `(ash (ldb (byte 8 ,(* 8 i)) ,v) ,(* 8 (- (floor n 8) 1 i))))))))

;; count leading zeros of an n-bit value
(defmacro clz (n x) `(- ,n (integer-length (ldb (byte ,n 0) ,x))))

;; count trailing zeros of an n-bit value (n when zero)
(defmacro ctz (n x)
  (let ((v (gensym "V")))
    `(let ((,v (ldb (byte ,n 0) ,x)))
       (if (= ,v 0) ,n (1- (integer-length (logand ,v (- ,v))))))))

;; population count of an n-bit value
(defmacro popcnt (n x) `(logcount (ldb (byte ,n 0) ,x)))

;; a mask of n ones at bit pos
(defmacro ones (n &optional (pos 0)) `(ash (1- (ash 1 ,n)) ,pos))

;; carry out of an n-bit addition a + b + cin
(defmacro carry-out (n a b &optional (cin 0))
  `(ldb (byte 1 ,n) (+ (ldb (byte ,n 0) ,a) (ldb (byte ,n 0) ,b) ,cin)))

;; signed overflow of an n-bit addition a + b + cin
(defmacro add-overflow (n a b &optional (cin 0))
  `(b2i (/= (+ (sext ,n ,a) (sext ,n ,b) ,cin)
            (sext ,n (+ ,a ,b ,cin)))))

;; saturate integer x into [lo, hi]
(defmacro saturate (lo hi x)
  (let ((v (gensym "V")))
    `(let ((,v ,x)) (cond ((< ,v ,lo) ,lo) ((> ,v ,hi) ,hi) (t ,v)))))
