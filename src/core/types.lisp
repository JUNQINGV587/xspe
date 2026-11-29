;;;; types.lisp - the scalar types every machine description uses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ctil lowers (unsigned-byte N) / (signed-byte N) to the narrowest C
;;;; integer that holds them, single-float to float and double-float to double.

(in-package :lps3)

(deftype u1 () '(unsigned-byte 1))
(deftype u2 () '(unsigned-byte 2))
(deftype u3 () '(unsigned-byte 3))
(deftype u4 () '(unsigned-byte 4))
(deftype u5 () '(unsigned-byte 5))
(deftype u6 () '(unsigned-byte 6))
(deftype u7 () '(unsigned-byte 7))
(deftype u8 () '(unsigned-byte 8))
(deftype u16 () '(unsigned-byte 16))
(deftype u24 () '(unsigned-byte 24))
(deftype u32 () '(unsigned-byte 32))
(deftype u64 () '(unsigned-byte 64))
(deftype u128 () '(unsigned-byte 128))
(deftype s8 () '(signed-byte 8))
(deftype s16 () '(signed-byte 16))
(deftype s32 () '(signed-byte 32))
(deftype s64 () '(signed-byte 64))
(deftype f32 () 'single-float)
(deftype f64 () 'double-float)
