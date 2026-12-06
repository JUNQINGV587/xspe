;;;; regs.lisp - the DSP's registers by part and by number, its stacks, flags, conditions and address steps.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A body reads and writes the accumulators as values and parts:
;;;;
;;;;   (acc d)          $acD as a signed 40-bit value; (set-acc d v) its write, V wrapped to 40 bits
;;;;   (acc-h d) (acc-m d) (acc-l d)   its parts: 8, 16, 16 bits; (set-acc-m d v) the middle word alone
;;;;   (axv s)          $axS as a signed 32-bit value; (ax-h s) (ax-l s) its halves
;;;;   (prod)           the product as the manual adds its parts [GCDSPUM] 2.6; (set-prod v) its write
;;;;   (prod-rounded)   the product rounded to its middle word, as MOVPZ takes it
;;;;
;;;; and the 32 registers by number, as MRR, LR, SR and the extended
;;;; opcodes name them (state.lisp's table):
;;;;
;;;;   (rd-reg n)       the value a move reads: a stack's top popped, $acX.m saturated in 40-bit mode
;;;;   (wr-reg n v)     the write a move makes: a stack pushed, $acX.h and config cut to 8 bits
;;;;   (wr-reg-load n v)  a load's write: as wr-reg, and in 40-bit mode a load of $acX.m sets the
;;;;                    whole accumulator (2.2.4)
;;;;
;;;; The facts of Dolphin's interpreter [DOLPHINDSP] that the manual does
;;;; not give are cited by its file: the product's write and rounding, the
;;;; flags of a 40-bit and of a 16-bit result, the wrapping of an address
;;;; register (DSPInterpreter.cpp).

(in-package :isa.gcdsp)

;;; ---- accumulators and the product ---------------------------------------------------

;; the accumulator words a main opcode wrote, for an extended opcode's writes (ext.lisp): bit 3d + 0
;; $acD.h, 3d + 1 $acD.m, 3d + 2 $acD.l
(defmacro mark-acc (d bits) `(set-reg wmask (logior (reg wmask) (ash ,bits (* 3 ,d)))))

(defmacro acc (d) `(sext 40 (reg ac ,d)))
(defmacro set-acc (d v) `(progn (set-reg ac ,d (wrap 40 ,v)) (mark-acc ,d 7)))
(defmacro acc-h (d) `(bit-field (reg ac ,d) 32 8))
(defmacro acc-m (d) `(bit-field (reg ac ,d) 16 16))
(defmacro acc-l (d) `(bit-field (reg ac ,d) 0 16))
(defmacro set-acc-m (d v)
  `(progn (set-reg ac ,d (dpb (wrap 16 ,v) (byte 16 16) (reg ac ,d))) (mark-acc ,d 2)))

(defmacro axv (s) `(sext 32 (reg ax ,s)))
(defmacro ax-h (s) `(bit-field (reg ax ,s) 16 16))
(defmacro ax-l (s) `(bit-field (reg ax ,s) 0 16))

;; [GCDSPUM] 2.6: $prod.h << 32 + ($prod.m1 + $prod.m2) << 16 + $prod.l, prod.h signed
;; ([DOLPHINDSP] DSPInterpreter.cpp, GetLongProduct)
(defmacro prod ()
  `(+ (ash (sext 8 (reg prodh)) 32) (ash (+ (reg prodm1) (reg prodm2)) 16) (reg prodl)))

;; a product's write: its 40 bits into l, m1, h, and m2 cleared ([DOLPHINDSP] SetLongProduct, whose
;; comment says the hardware's parts behave otherwise in ways no ucode needs)
(defmacro set-prod (v)
  (let ((p (gensym "P")))
    `(let ((,p (wrap 40 ,v)))
       (set-reg prodl (bit-field ,p 0 16)) (set-reg prodm1 (bit-field ,p 16 16))
       (set-reg prodh (bit-field ,p 32 8)) (set-reg prodm2 0))))

;; the product rounded to a multiple of #x10000, ties to even ([DOLPHINDSP] GetLongProductRounded);
;; the same rounding of an accumulator is CLRL's
(defmacro round-mid (x)
  (let ((p (gensym "P")))
    `(let ((,p ,x))
       (if (= (bit-at ,p 16) 1)
           (logand (+ ,p #x8000) (lognot #xFFFF))
           (logand (+ ,p #x7FFF) (lognot #xFFFF))))))
(defmacro prod-rounded () `(round-mid (prod)))

;; a 16 x 16 product as the multiplier gives it [GCDSPUM] 2.5 (SU, AM): KIND :signed (both signed),
;; :su-unsigned (both unsigned when SU is set, else signed) or :su-mixed (A unsigned, B signed
;; when SU is set, else signed); times 2 when AM is 0 ([DOLPHINDSP] GetMultiplyProduct)
(defmacro multiply (a b kind)
  (let ((x (gensym "A")) (y (gensym "B")) (p (gensym "P")))
    `(let* ((,x (wrap 16 ,a)) (,y (wrap 16 ,b))
            (,p ,(ecase kind
                   (:signed `(* (sext 16 ,x) (sext 16 ,y)))
                   (:su-unsigned `(if (= (reg-field sr su) 1) (* ,x ,y) (* (sext 16 ,x) (sext 16 ,y))))
                   (:su-mixed `(if (= (reg-field sr su) 1) (* ,x (sext 16 ,y)) (* (sext 16 ,x) (sext 16 ,y)))))))
       (if (= (reg-field sr am) 0) (* ,p 2) ,p))))

;;; ---- flags ---------------------------------------------------------------------------
;;;
;;; [GCDSPUM] 4.6 "Flags": carry as the manual defines it for an addition
;;; and a subtraction, overflow when the result wrapped, OS sticky with O.
;;; Z S AS TB of a 40-bit result: zero, negative, not a signed 32-bit value,
;;; bits 31 and 30 equal; of a 16-bit result (the logic opcodes on $acD.m):
;;; zero, bit 15, AS given (of the whole accumulator), bits 15 and 14
;;; equal ([DOLPHINDSP] UpdateSR64, UpdateSR16).

(defmacro flags40 (v &optional (c 0) (o 0))
  (let ((r (gensym "R")) (ov (gensym "O")))
    `(let ((,r ,v) (,ov ,o))
       (set-reg-fields sr cbit ,c obit ,ov zbit (b2i (= ,r 0)) sbit (b2i (< ,r 0))
                       asbit (b2i (/= ,r (sext 32 (wrap 32 ,r))))
                       tbbit (b2i (= (bit-at ,r 31) (bit-at ,r 30)))
                       osbit (logior (reg-field sr osbit) ,ov)))))

;; the flags of R = A + B (A and B the operands as signed values, R the result as stored, sign-extended
;; from 40 bits): carry when A is above R as 64-bit unsigned values, overflow when A and B have one
;; sign and R the other ([DOLPHINDSP] DSPIntCCUtil.h, isCarryAdd, isOverflow; on in-range operands the
;; 64-bit comparison is the 40-bit one)
(defmacro flags-add (a b r)
  (let ((x (gensym "A")) (y (gensym "B")) (z (gensym "R")))
    `(let ((,x ,a) (,y ,b) (,z ,r))
       (flags40 ,z (b2i (> (wrap 64 ,x) (wrap 64 ,z)))
                (b2i (and (/= (b2i (< ,x 0)) (b2i (< ,z 0))) (/= (b2i (< ,y 0)) (b2i (< ,z 0)))))))))

;; the flags of R = A - B: carry (not borrow) when A is at least R, overflow as A + (-B)
;; (isCarrySubtract; isOverflow(A, -B, R))
(defmacro flags-sub (a b r)
  (let ((x (gensym "A")) (y (gensym "B")) (z (gensym "R")))
    `(let ((,x ,a) (,y ,b) (,z ,r))
       (flags40 ,z (b2i (>= (wrap 64 ,x) (wrap 64 ,z)))
                (b2i (and (/= (b2i (< ,x 0)) (b2i (< ,z 0))) (/= (b2i (< (- ,y) 0)) (b2i (< ,z 0)))))))))

(defmacro flags16 (v as)
  (let ((r (gensym "R")))
    `(let ((,r (wrap 16 ,v)))
       (set-reg-fields sr cbit 0 obit 0 zbit (b2i (= ,r 0)) sbit (bit-at ,r 15) asbit ,as
                       tbbit (b2i (= (bit-at ,r 15) (bit-at ,r 14)))))))

;; AS of accumulator D: not a signed 32-bit value
(defmacro acc-over-s32 (d)
  (let ((a (gensym "A"))) `(let ((,a (acc ,d))) (b2i (/= ,a (sext 32 (wrap 32 ,a)))))))

;;; ---- conditions [GCDSPUM] 4.5 --------------------------------------------------------

(defmacro condition (cc)
  (let ((k (gensym "CC")) (o (gensym "O")) (sg (gensym "S")) (z (gensym "Z")) (c (gensym "C"))
        (as (gensym "AS")) (tb (gensym "TB")) (lz (gensym "LZ")))
    `(let ((,k ,cc) (,o (reg-field sr obit)) (,sg (reg-field sr sbit)) (,z (reg-field sr zbit))
           (,c (reg-field sr cbit)) (,as (reg-field sr asbit)) (,tb (reg-field sr tbbit)) (,lz (reg-field sr lzbit)))
       (case ,k
         (0 (= ,o ,sg))                                   ; GE
         (1 (/= ,o ,sg))                                  ; L
         (2 (and (= ,o ,sg) (= ,z 0)))                    ; G
         (3 (or (/= ,o ,sg) (/= ,z 0)))                   ; LE
         (4 (= ,z 0))                                     ; NZ
         (5 (/= ,z 0))                                    ; Z
         (6 (= ,c 0))                                     ; NC
         (7 (/= ,c 0))                                    ; C
         (8 (= ,as 0))                                    ; below s32
         (9 (/= ,as 0))                                   ; above s32
         (10 (and (or (/= ,as 0) (/= ,tb 0)) (= ,z 0)))
         (11 (or (and (= ,as 0) (= ,tb 0)) (/= ,z 0)))
         (12 (= ,lz 0))                                   ; LNZ
         (13 (/= ,lz 0))                                  ; LZ
         (14 (/= ,o 0))                                   ; O
         (t t)))))

;;; ---- address registers ---------------------------------------------------------------
;;;
;;; $arR steps within a circular buffer of $wrR + 1 words ([GCDSPUM] gives
;;; only "$arR++"; the wrapping is [DOLPHINDSP] DSPInterpreter.cpp,
;;; IncrementAddressRegister and the three after it, on 32-bit unsigned
;;; arithmetic, which the WRAP 32 below keep). With $wrR = #xFFFF they are
;;; plain 16-bit steps.

(defun ar-inc (cpu r)
  "$arR + 1, wrapped by $wrR"
  (declare (type gcdsp cpu) (type (unsigned-byte 2) r))
  (with-isa (gcdsp)
    (let* ((ar (reg ar r)) (wr (reg wr r)) (nar (+ ar 1)))
      (if (> (logxor nar ar) (ash (logior wr 1) 1)) (wrap 16 (- nar (+ wr 1))) (wrap 16 nar)))))

(defun ar-dec (cpu r)
  "$arR - 1, wrapped by $wrR"
  (declare (type gcdsp cpu) (type (unsigned-byte 2) r))
  (with-isa (gcdsp)
    (let* ((ar (reg ar r)) (wr (reg wr r)) (nar (+ ar wr)))
      (if (> (logand (logxor nar ar) (ash (logior wr 1) 1)) wr) (wrap 16 (- nar (+ wr 1))) (wrap 16 nar)))))

(defun ar-add (cpu r ix)
  "$arR + IX (a 16-bit pattern read signed), wrapped by $wrR"
  (declare (type gcdsp cpu) (type (unsigned-byte 2) r) (type (unsigned-byte 16) ix))
  (with-isa (gcdsp)
    (let* ((ar (reg ar r)) (wr (reg wr r)) (i (sext 16 ix)) (iu (wrap 32 i))
           (mx (ash (logior wr 1) 1)) (nar (wrap 32 (+ ar i))) (dar (logand (logxor nar ar iu) mx)))
      (if (>= i 0)
          (if (> dar wr) (wrap 16 (- nar (+ wr 1))) (wrap 16 nar))
          (if (<= (logand (logxor (wrap 32 (+ nar wr 1)) nar) dar) wr) (wrap 16 (+ nar wr 1)) (wrap 16 nar))))))

(defun ar-sub (cpu r ix)
  "$arR - IX (a 16-bit pattern read signed), wrapped by $wrR"
  (declare (type gcdsp cpu) (type (unsigned-byte 2) r) (type (unsigned-byte 16) ix))
  (with-isa (gcdsp)
    (let* ((ar (reg ar r)) (wr (reg wr r)) (i (sext 16 ix)) (iu (wrap 32 i))
           (mx (ash (logior wr 1) 1)) (nar (wrap 32 (- ar i)))
           (dar (logand (logxor nar ar (wrap 32 (lognot i))) mx)))
      ;; IX negative and not -#x8000: as an addition that grows
      (if (> iu #xFFFF8000)
          (if (> dar wr) (wrap 16 (- nar (+ wr 1))) (wrap 16 nar))
          (if (<= (logand (logxor (wrap 32 (+ nar wr 1)) nar) dar) wr) (wrap 16 (+ nar wr 1)) (wrap 16 nar))))))

;;; ---- stacks [GCDSPUM] 2.3 ------------------------------------------------------------

(defmacro stack-depth (k) `(case ,k (0 +depth-call+) (1 +depth-data+) (t +depth-loop+)))

(defun stack-push (cpu k v)
  "push V on stack K (0 call, 1 data, 2 loop address, 3 loop counter); past its depth refused"
  (declare (type gcdsp cpu) (type (unsigned-byte 2) k) (type (unsigned-byte 16) v))
  (let ((n (aref (gcdsp-sn cpu) k)))
    (if (>= n (stack-depth k))
        (setf (gcdsp-refused cpu) +refused-stack+ (gcdsp-faddr cpu) (+ 12 k) (gcdsp-exc cpu) +exc-refused+)
        (progn
          (when (> n 0) (setf (aref (gcdsp-stk cpu) (+ (* 8 k) (- n 1))) (aref (gcdsp-st cpu) k)))
          (setf (aref (gcdsp-st cpu) k) v (aref (gcdsp-sn cpu) k) (+ n 1))))
    nil))

(defun stack-pop (cpu k)
  "pop stack K: its top; an empty stack refused"
  (declare (type gcdsp cpu) (type (unsigned-byte 2) k))
  (let ((n (aref (gcdsp-sn cpu) k)) (v (aref (gcdsp-st cpu) k)))
    (if (= n 0)
        (progn (setf (gcdsp-refused cpu) +refused-stack+ (gcdsp-faddr cpu) (+ 12 k) (gcdsp-exc cpu) +exc-refused+)
               0)
        (progn
          (setf (aref (gcdsp-st cpu) k) (if (> n 1) (aref (gcdsp-stk cpu) (+ (* 8 k) (- n 2))) 0)
                (aref (gcdsp-sn cpu) k) (- n 1))
          v))))

(defmacro push-stack (k v) `(progn (stack-push cpu ,k (wrap 16 ,v)) (exit-if-refused)))
(defmacro pop-stack (k) (let ((v (gensym "V"))) `(let ((,v (stack-pop cpu ,k))) (exit-if-refused) ,v)))

;;; ---- registers by number -------------------------------------------------------------

(defun gcdsp-rd-reg (cpu n)
  "the value register N gives a move (header)"
  (declare (type gcdsp cpu) (type (unsigned-byte 5) n))
  (with-isa (gcdsp)
    (case n
      ((0 1 2 3) (reg ar n))
      ((4 5 6 7) (reg ix (- n 4)))
      ((8 9 10 11) (reg wr (- n 8)))
      ((12 13 14 15) (stack-pop cpu (- n 12)))
      ((16 17) (wrap 16 (sext 8 (acc-h (- n 16)))))
      (18 (reg cr))
      (19 (reg sr))
      (20 (reg prodl))
      (21 (reg prodm1))
      (22 (reg prodh))
      (23 (reg prodm2))
      ((24 25) (ax-l (- n 24)))
      ((26 27) (ax-h (- n 26)))
      ((28 29) (acc-l (- n 28)))
      (t (let* ((d (- n 30)) (a (acc d)))
           ;; [GCDSPUM] 2.2.4: in 40-bit mode a read of $acX.m saturates when $acX is not a signed
           ;; 32-bit value
           (if (and (= (reg-field sr sxm) 1) (/= a (sext 32 (wrap 32 a))))
               (if (> a 0) #x7FFF #x8000)
               (acc-m d)))))))

(defun gcdsp-wr-reg (cpu n v)
  "register N's write by a move (header)"
  (declare (type gcdsp cpu) (type (unsigned-byte 5) n) (type (unsigned-byte 16) v))
  (with-isa (gcdsp)
    (case n
      ((0 1 2 3) (set-reg ar n v))
      ((4 5 6 7) (set-reg ix (- n 4) v))
      ((8 9 10 11) (set-reg wr (- n 8) v))
      ((12 13 14 15) (stack-push cpu (- n 12) v))
      ((16 17) (let ((d (- n 16))) (set-reg ac d (dpb (wrap 8 v) (byte 8 32) (reg ac d))) (mark-acc d 1)))
      (18 (set-reg cr (wrap 8 v)))                       ; 8 bits [GCDSPUM] 2.4
      (19 (set-reg sr (logand v (lognot #x100))))       ; bit 8 reads 0 [GCDSPUM] 2.5
      (20 (set-reg prodl v))
      (21 (set-reg prodm1 v))
      (22 (set-reg prodh (wrap 8 v)))                    ; 8 bits [GCDSPUM] 2.6
      (23 (set-reg prodm2 v))
      ((24 25) (let ((s (- n 24))) (set-reg ax s (dpb v (byte 16 0) (reg ax s)))))
      ((26 27) (let ((s (- n 26))) (set-reg ax s (dpb v (byte 16 16) (reg ax s)))))
      ((28 29) (let ((d (- n 28))) (set-reg ac d (dpb v (byte 16 0) (reg ac d))) (mark-acc d 4)))
      (t (set-acc-m (- n 30) v)))
    nil))

(defun gcdsp-load-reg (cpu n v)
  "a load's write of register N: in 40-bit mode $acX.m sign-extends into $acX.h and clears $acX.l"
  (declare (type gcdsp cpu) (type (unsigned-byte 5) n) (type (unsigned-byte 16) v))
  (with-isa (gcdsp)
    (if (and (>= n 30) (= (reg-field sr sxm) 1))
        (set-acc (- n 30) (ash (sext 16 v) 16))
        (gcdsp-wr-reg cpu n v))
    nil))

(defmacro rd-reg (n) (let ((v (gensym "V"))) `(let ((,v (gcdsp-rd-reg cpu ,n))) (exit-if-refused) ,v)))
(defmacro wr-reg (n v) `(progn (gcdsp-wr-reg cpu ,n (wrap 16 ,v)) (exit-if-refused)))
(defmacro wr-reg-load (n v) `(progn (gcdsp-load-reg cpu ,n (wrap 16 ,v)) (exit-if-refused)))
