;;;; flags.lisp - spellings the x86 semantics need that core does not have yet.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each is a macro over the core vocabulary, so a body that uses one
;;;; expands to core forms only. They are candidates for src/core (under the
;;;; names without the x86- prefix): a guest's subtract-with-borrow or parity
;;;; would spell the same meaning the same way.

(in-package :lps3.x86)

;; the borrow out of an n-bit subtraction a - b - bin (x86's CF of SUB, SBB,
;; CMP, NEG): the complement of the carry of a + ~b + (1 - bin)
(defmacro x86-borrow-out (n a b &optional (bin 0))
  `(logxor 1 (carry-out ,n ,a (lognot ,b) (- 1 ,bin))))

;; signed overflow of an n-bit subtraction a - b - bin (x86's OF of SUB, SBB)
(defmacro x86-sub-overflow (n a b &optional (bin 0))
  `(add-overflow ,n ,a (lognot ,b) (- 1 ,bin)))

;; 1 when the low n bits of x have an even number of ones (x86's PF, n = 8)
(defmacro x86-even-parity (n x)
  `(logxor 1 (logand 1 (popcnt ,n ,x))))

;; Lanes. x86 numbers lanes little-endian: lane 0 of an xmm is its least
;; significant W bits (DEST[31:0]). Core's LANE numbers them big-endian (lane
;; 0 most significant, as the Cell manuals do). For a 128-bit vector,
;; (x86-lane w v i) = (lane w v (- (/ 128 w) 1 i)).
(defmacro x86-lane (w v i)
  `(bit-field ,v (* ,w ,i) ,w))

;; VMAP over a 256-bit (ymm) vector: core's VMAP on each 128-bit half. A
;; lane-wise map doesn't depend on how lanes are numbered.
(defmacro x86-vmap256 (w fn &rest vectors)
  (let ((vars (loop for v in vectors collect (gensym "Y"))))
    `(let ,(mapcar #'list vars vectors)
       (logior (ash (vmap ,w ,fn ,@(loop for v in vars collect `(bit-field ,v 128 128))) 128)
               (vmap ,w ,fn ,@(loop for v in vars collect `(wrap 128 ,v)))))))
