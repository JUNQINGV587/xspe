;;;; bcd.lisp - the 680x0 decimal arithmetic: ABCD SBCD NBCD, and the 68020's PACK UNPK.
;;;; SPDX-License-Identifier: GPL-3.0-or-later AND MIT
;;;;
;;;; [M68000PM] "ABCD", "SBCD", "NBCD", "PACK", "UNPK". X and C are the
;;;; decimal carry (borrow); Z is cleared if the result is not zero, else
;;;; unchanged; N and V are undefined (undefined 1).
;;;;
;;;; The manual defines the result for decimal digits only. For other
;;;; digits (A-F) the result is the one of the decimal adjust that Musashi
;;;; describes [MUSASHI] m68k_in.c "abcd", "sbcd", "nbcd": the low digits
;;;; added with X, 6 added when that sum is above 9, the high digits added,
;;;; #x60 more when the sum is above #x99 (the carry) *(unverified against
;;;; hardware for non-decimal digits)*. The arithmetic of that adjust is
;;;; derived from Musashi 3.32:
;;;;
;;;;   Copyright Karl Stenerud.  All rights reserved.
;;;;   (MIT license: Permission is hereby granted, free of charge, to any
;;;;   person obtaining a copy of this software ... The above copyright
;;;;   notice and this permission notice shall be included in all copies
;;;;   or substantial portions of the Software. THE SOFTWARE IS PROVIDED
;;;;   "AS IS", WITHOUT WARRANTY OF ANY KIND.)
;;;;
;;;; PACK and UNPK with -(An): the two bytes form a big-endian word (the
;;;; byte at the lower address is the high one) *(unverified: Musashi 3.32
;;;; reads them the other way round)*.

(in-package :isa.m68k)

;; D + S + X decimal -> the byte, with the carry at bit 8
(defmacro bcd-add (s d xin)
  `(let ((r (+ (logand ,s 15) (logand ,d 15) ,xin)))
     (when (> r 9) (setq r (+ r 6)))
     (setq r (+ r (logand ,s #xF0) (logand ,d #xF0)))
     (if (> r #x99) (logior #x100 (wrap 8 (- r #xA0))) (wrap 8 r))))

;; D - S - X decimal -> the byte, with the borrow at bit 8; the steps
;; modulo 2^32 and the comparisons unsigned, as the adjust is described
(defmacro bcd-sub (s d xin)
  `(let ((r (wrap 32 (- (logand ,d 15) (logand ,s 15) ,xin))))
     (when (> r 9) (setq r (wrap 32 (- r 6))))
     (setq r (wrap 32 (+ r (- (logand ,d #xF0) (logand ,s #xF0)))))
     (if (> r #x99) (logior #x100 (wrap 8 (+ r #xA0))) (wrap 8 r))))

(defmacro bcd-codes (r cy)
  `(set-reg-fields sr x ,cy c ,cy n (undefined 1) v (undefined 1)
                   z (if (= ,r 0) (reg-field sr z) 0)))

(defm68k abcd.d.d (:doc "ABCD Dy,Dx")
  (let* ((rc (bcd-add (wrap 8 (reg d dy)) (wrap 8 (reg d dx)) (reg-field sr x))) (r (wrap 8 rc)) (cy (bit-at rc 8)))
    (set-dn 8 dx r)
    (bcd-codes r cy)))
(defm68k abcd.pd.pd (:doc "ABCD -(Ay),-(Ax)")
  (with-ea (ls (logior #o40 ay) 1)
    (let ((s (loc-read 8 ls)))
      (with-ea (ld (logior #o40 ax) 1)
        (let* ((rc (bcd-add s (loc-read 8 ld) (reg-field sr x))) (r (wrap 8 rc)) (cy (bit-at rc 8)))
          (loc-write 8 ld r)
          (bcd-codes r cy))))))
(defm68k sbcd.d.d (:doc "SBCD Dy,Dx: Dx - Dy - X")
  (let* ((rc (bcd-sub (wrap 8 (reg d dy)) (wrap 8 (reg d dx)) (reg-field sr x))) (r (wrap 8 rc)) (bw (bit-at rc 8)))
    (set-dn 8 dx r)
    (bcd-codes r bw)))
(defm68k sbcd.pd.pd (:doc "SBCD -(Ay),-(Ax)")
  (with-ea (ls (logior #o40 ay) 1)
    (let ((s (loc-read 8 ls)))
      (with-ea (ld (logior #o40 ax) 1)
        (let* ((rc (bcd-sub s (loc-read 8 ld) (reg-field sr x))) (r (wrap 8 rc)) (bw (bit-at rc 8)))
          (loc-write 8 ld r)
          (bcd-codes r bw))))))
(defm68k nbcd.ea (:doc "NBCD <ea>: 0 - <ea> - X")
  ;; [MUSASHI] "nbcd": #x9A - <ea> - X, the low digit #xA carried; a
  ;; result of #x9A (<ea> + X is 0 modulo 256) is no borrow, <ea> unchanged
  (with-ea (loc ea 1)
    (let ((r (wrap 8 (- #x9A (loc-read 8 loc) (reg-field sr x)))))
      (if (= r #x9A)
          (set-reg-fields sr x 0 c 0 n (undefined 1) v (undefined 1))
          (let ((q (wrap 8 (if (= (logand r 15) #xA) (+ (logand r #xF0) #x10) r))))
            (loc-write 8 loc q)
            (bcd-codes q 1))))))

;;; PACK: the low digits of the word's bytes (+ the adjustment) into a byte;
;;; UNPK: a byte's digits into the low digits of a word's bytes (+ the
;;; adjustment). The adjustment word follows the opcode. No codes.

(defm68k pack.d.d.i (:doc "PACK Dy,Dx,#adj")
  (let ((v (wrap 16 (+ (reg d dy) (next-word)))))
    (set-dn 8 dx (logior (logand (ash v -4) #xF0) (logand v 15)))))
(defm68k pack.pd.pd.i (:doc "PACK -(Ay),-(Ax),#adj")
  (with-ea (lo (logior #o40 ay) 1)
    (let ((b1 (loc-read 8 lo)))
      (with-ea (hi (logior #o40 ay) 1)
        (let ((v (wrap 16 (+ (logior (ash (loc-read 8 hi) 8) b1) (next-word)))))
          (with-ea (ld (logior #o40 ax) 1)
            (loc-write 8 ld (logior (logand (ash v -4) #xF0) (logand v 15)))))))))
(defm68k unpk.d.d.i (:doc "UNPK Dy,Dx,#adj")
  (let ((s (reg d dy)))
    (set-dn 16 dx (wrap 16 (+ (logior (logand (ash s 4) #x0F00) (logand s 15)) (next-word))))))
(defm68k unpk.pd.pd.i (:doc "UNPK -(Ay),-(Ax),#adj")
  (with-ea (ls (logior #o40 ay) 1)
    (let* ((s (loc-read 8 ls))
           (v (wrap 16 (+ (logior (logand (ash s 4) #x0F00) (logand s 15)) (next-word)))))
      (with-ea (l1 (logior #o40 ax) 1)
        (loc-write 8 l1 (wrap 8 v))
        (with-ea (l2 (logior #o40 ax) 1)
          (loc-write 8 l2 (bit-field v 8 8)))))))
