;;;; shift.lisp - the 680x0 shifts and rotates: ASL ASR LSL LSR ROL ROR ROXL ROXR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] "ASL, ASR" ... "ROXL, ROXR". A data register shifts by an
;;;; immediate 1-8 (0 means 8) or by Dy modulo 64; memory shifts a word by
;;;; one. The condition codes, for a count of 0: C cleared (ROXL, ROXR: C =
;;;; X), X unchanged, V cleared, N Z from the operand. Otherwise X = C =
;;;; the last bit shifted out (ROL, ROR: C only, X unchanged); ASL's V is
;;;; set when the most significant bit changed at any time during the shift,
;;;; the other's V cleared. A count beyond the size shifts everything out.

(in-package :isa.m68k)

;; KIND's result and codes for an SZ-bit X shifted by N (0..63): sets the
;; codes, -> the result. The integers are exact, so (ash x n) keeps every
;; bit shifted out.
(defmacro shift-op (kind sz x n)
  (ecase kind
    (:asl `(let* ((r (wrap ,sz (ash ,x ,n)))
                  (cy (if (= ,n 0) 0 (bit-at (ash ,x ,n) ,sz)))
                  ;; the top n+1 bits of x (all of them when n >= sz) agree
                  (v (if (>= ,n ,sz)
                         (b2i (/= ,x 0))
                         (let ((top (ash (sext ,sz ,x) (- (- ,sz 1) ,n))))
                           (b2i (not (or (= top 0) (= top -1))))))))
             (if (= ,n 0)
                 (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v 0 c 0)
                 (set-reg-fields sr x cy n (msb ,sz r) z (b2i (= r 0)) v v c cy))
             r))
    (:asr `(let* ((sx (sext ,sz ,x))
                  (r (wrap ,sz (ash sx (- (min ,n ,sz)))))
                  (cy (if (= ,n 0) 0 (bit-at (wrap ,(+ sz 1) (ash sx (- 1 (min ,n (+ ,sz 1))))) 0))))
             (if (= ,n 0)
                 (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v 0 c 0)
                 (set-reg-fields sr x cy n (msb ,sz r) z (b2i (= r 0)) v 0 c cy))
             r))
    (:lsl `(let* ((r (wrap ,sz (ash ,x ,n)))
                  (cy (if (= ,n 0) 0 (bit-at (ash ,x ,n) ,sz))))
             (if (= ,n 0)
                 (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v 0 c 0)
                 (set-reg-fields sr x cy n (msb ,sz r) z (b2i (= r 0)) v 0 c cy))
             r))
    (:lsr `(let* ((r (wrap ,sz (ash ,x (- ,n))))
                  (cy (if (= ,n 0) 0 (bit-at (ash ,x (- 1 ,n)) 0))))
             (if (= ,n 0)
                 (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v 0 c 0)
                 (set-reg-fields sr x cy n (msb ,sz r) z (b2i (= r 0)) v 0 c cy))
             r))
    (:rol `(let* ((r (rotl ,sz ,x (mod ,n ,sz))))
             (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v 0 c (if (= ,n 0) 0 (bit-at r 0)))
             r))
    (:ror `(let* ((r (rotr ,sz ,x (mod ,n ,sz))))
             (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v 0 c (if (= ,n 0) 0 (msb ,sz r)))
             r))
    ;; through X: the SZ+1-bit X:x rotated by n mod (sz + 1)
    (:roxl `(let* ((k (mod ,n ,(+ sz 1)))
                   (wide (logior (ash (reg-field sr x) ,sz) ,x))
                   (rw (rotl ,(+ sz 1) wide k))
                   (r (wrap ,sz rw)) (xo (bit-at rw ,sz)))
              (set-reg-fields sr x xo n (msb ,sz r) z (b2i (= r 0)) v 0 c xo)
              r))
    (:roxr `(let* ((k (mod ,n ,(+ sz 1)))
                   (wide (logior (ash (reg-field sr x) ,sz) ,x))
                   (rw (rotr ,(+ sz 1) wide k))
                   (r (wrap ,sz rw)) (xo (bit-at rw ,sz)))
              (set-reg-fields sr x xo n (msb ,sz r) z (b2i (= r 0)) v 0 c xo)
              r))))

(defmacro def-shift (kind mn)
  (let ((names-i (mapcar (lambda (s) (m68k-name "~A~A.i.d" mn s)) '("b" "w" "l")))
        (names-d (mapcar (lambda (s) (m68k-name "~A~A.d.d" mn s)) '("b" "w" "l")))
        (name-m (m68k-name "~Aw.ea" mn)))
    `(progn
       (defm68k* ,names-i
         (:doc ,(format nil "~:@(~A~) #<count>,Dy" mn))
         (let ((r (shift-op ,kind sz (wrap sz (reg d dy)) (if (= q 0) 8 q))))
           (set-dn sz dy r)))
       (defm68k* ,names-d
         (:doc ,(format nil "~:@(~A~) Dx,Dy: the count Dx modulo 64" mn))
         (let ((r (shift-op ,kind sz (wrap sz (reg d dy)) (wrap 6 (reg d dx)))))
           (set-dn sz dy r)))
       (defm68k ,name-m
         (:doc ,(format nil "~:@(~A~) <ea>: a word by one" mn))
         (with-ea (loc ea 2)
           (let ((r (shift-op ,kind 16 (loc-read 16 loc) 1)))
             (loc-write 16 loc r)))))))

(def-shift :asl "asl")
(def-shift :asr "asr")
(def-shift :lsl "lsl")
(def-shift :lsr "lsr")
(def-shift :rol "rol")
(def-shift :ror "ror")
(def-shift :roxl "roxl")
(def-shift :roxr "roxr")
