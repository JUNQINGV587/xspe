;;;; alu.lisp - PPU fixed-point arithmetic, logical, compare, rotate, shift.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Record (Rc) and overflow-enable (OE) bits are fields of one definsn, not
;;;; separate instructions: (defppu add ...) covers add, add., addo, addo.
;;;; The assembler turns the mnemonic suffixes "o" and "." into oe = 1 and
;;;; rc = 1 (see asm.lisp). An instruction whose Rc bit is fixed to 1 in the
;;;; encoding (andi., stwcx.) has the dot in its own name.
;;;;
;;;; Results Book I leaves undefined are (undefined w), or on the cell model
;;;; what a PS3 gives (cell-choice, util.lisp; [PS3AUTO]
;;;; ppu_integer_arithmetic): divw/divwu/divd/divdu by zero -> 0, divd's
;;;; overflow -> 0, divw/divwu bits 0..31 -> 0, mulhw/mulhwu bits 0..31 ->
;;;; the sign/zero extension of the high word; divw's overflow, not seen,
;;;; is undefined on every model. CR0 of the word forms compares the whole
;;;; 64-bit result, as the Cell does in 64-bit mode.

;; the tail of an XO-form arithmetic instruction: rt <- v, OV, CR0

(in-package :isa.ppc)

(defmacro xo-finish (v ov)
  (let ((r (gensym "R")) (o (gensym "O")))
    `(let ((,r ,v) (,o ,ov))
       (declare (ignorable ,o))
       (set-reg gpr rt ,r)
       (when (= oe 1) (set-xer-ov ,o))
       (rc-cr0 ,r))))

;; the tail of a logical/rotate instruction: ra <- v, CR0
(defmacro ra-finish (v)
  (let ((r (gensym "R")))
    `(let ((,r ,v)) (set-reg gpr ra ,r) (rc-cr0 ,r))))

;; the bits of the integer x below bit n (0 <= n): what a right shift by n
;; drops. Nonzero iff any 1 bit is shifted out.
(defmacro shifted-out (x n)
  (let ((v (gensym "X")) (k (gensym "N")))
    `(let ((,v ,x) (,k ,n)) (if (>= ,k 64) ,v (logand ,v (1- (ash 1 ,k)))))))

;; the 6-bit MD-form mb/me field: encoded mb5 || mb0:4, value mb0:5
(defmacro md6 (f) `(logior (ash (bit-at ,f 0) 5) (ash ,f -1)))

;;; add and subtract

(defppu addi ((14 6) "rt:5 ra:5 si:16") (:asm "addi" rt ra si) (:doc "Add Immediate")
  (set-reg gpr rt (xwrap (+ (reg0 gpr ra) (sext 16 si)))))

(defppu addis ((15 6) "rt:5 ra:5 si:16") (:asm "addis" rt ra si) (:doc "Add Immediate Shifted")
  (set-reg gpr rt (xwrap (+ (reg0 gpr ra) (ash (sext 16 si) 16)))))

(defppu addic ((12 6) "rt:5 ra:5 si:16") (:asm "addic" rt ra si) (:doc "Add Immediate Carrying")
  (let ((a (reg gpr ra)) (b (xwrap (sext 16 si))))
    (set-xer-ca (xcarry a b))
    (set-reg gpr rt (xwrap (+ a b)))))

(defppu addic. ((13 6) "rt:5 ra:5 si:16") (:asm "addic." rt ra si)
  (:doc "Add Immediate Carrying and Record")
  (let* ((a (reg gpr ra)) (b (xwrap (sext 16 si))) (r (xwrap (+ a b))))
    (set-xer-ca (xcarry a b))
    (set-reg gpr rt r)
    (update-cr0 r)))

(defppu subfic ((8 6) "rt:5 ra:5 si:16") (:asm "subfic" rt ra si)
  (:doc "Subtract From Immediate Carrying")
  (let ((a (xwrap (lognot (reg gpr ra)))) (b (xwrap (sext 16 si))))
    (set-xer-ca (xcarry a b 1))
    (set-reg gpr rt (xwrap (+ a b 1)))))

(defppu add ((31 6) "rt:5 ra:5 rb:5 oe:1" (266 9) "rc:1") (:asm "add" rt ra rb) (:doc "Add")
  (let ((a (reg gpr ra)) (b (reg gpr rb)))
    (xo-finish (xwrap (+ a b)) (xoverflow a b))))

(defppu addc ((31 6) "rt:5 ra:5 rb:5 oe:1" (10 9) "rc:1") (:asm "addc" rt ra rb) (:doc "Add Carrying")
  (let ((a (reg gpr ra)) (b (reg gpr rb)))
    (set-xer-ca (xcarry a b))
    (xo-finish (xwrap (+ a b)) (xoverflow a b))))

(defppu adde ((31 6) "rt:5 ra:5 rb:5 oe:1" (138 9) "rc:1") (:asm "adde" rt ra rb) (:doc "Add Extended")
  (let ((a (reg gpr ra)) (b (reg gpr rb)) (c (xer-ca)))
    (set-xer-ca (xcarry a b c))
    (xo-finish (xwrap (+ a b c)) (xoverflow a b c))))

(defppu addme ((31 6) "rt:5 ra:5 00000 oe:1" (234 9) "rc:1") (:asm "addme" rt ra)
  (:doc "Add to Minus One Extended")
  (let ((a (reg gpr ra)) (b (xones)) (c (xer-ca)))
    (set-xer-ca (xcarry a b c))
    (xo-finish (xwrap (+ a b c)) (xoverflow a b c))))

(defppu addze ((31 6) "rt:5 ra:5 00000 oe:1" (202 9) "rc:1") (:asm "addze" rt ra)
  (:doc "Add to Zero Extended")
  (let ((a (reg gpr ra)) (c (xer-ca)))
    (set-xer-ca (xcarry a 0 c))
    (xo-finish (xwrap (+ a c)) (xoverflow a 0 c))))

(defppu subf ((31 6) "rt:5 ra:5 rb:5 oe:1" (40 9) "rc:1") (:asm "subf" rt ra rb) (:doc "Subtract From")
  (let ((a (xwrap (lognot (reg gpr ra)))) (b (reg gpr rb)))
    (xo-finish (xwrap (+ a b 1)) (xoverflow a b 1))))

(defppu subfc ((31 6) "rt:5 ra:5 rb:5 oe:1" (8 9) "rc:1") (:asm "subfc" rt ra rb)
  (:doc "Subtract From Carrying")
  (let ((a (xwrap (lognot (reg gpr ra)))) (b (reg gpr rb)))
    (set-xer-ca (xcarry a b 1))
    (xo-finish (xwrap (+ a b 1)) (xoverflow a b 1))))

(defppu subfe ((31 6) "rt:5 ra:5 rb:5 oe:1" (136 9) "rc:1") (:asm "subfe" rt ra rb)
  (:doc "Subtract From Extended")
  (let ((a (xwrap (lognot (reg gpr ra)))) (b (reg gpr rb)) (c (xer-ca)))
    (set-xer-ca (xcarry a b c))
    (xo-finish (xwrap (+ a b c)) (xoverflow a b c))))

(defppu subfme ((31 6) "rt:5 ra:5 00000 oe:1" (232 9) "rc:1") (:asm "subfme" rt ra)
  (:doc "Subtract From Minus One Extended")
  (let ((a (xwrap (lognot (reg gpr ra)))) (b (xones)) (c (xer-ca)))
    (set-xer-ca (xcarry a b c))
    (xo-finish (xwrap (+ a b c)) (xoverflow a b c))))

(defppu subfze ((31 6) "rt:5 ra:5 00000 oe:1" (200 9) "rc:1") (:asm "subfze" rt ra)
  (:doc "Subtract From Zero Extended")
  (let ((a (xwrap (lognot (reg gpr ra)))) (c (xer-ca)))
    (set-xer-ca (xcarry a 0 c))
    (xo-finish (xwrap (+ a c)) (xoverflow a 0 c))))

(defppu neg ((31 6) "rt:5 ra:5 00000 oe:1" (104 9) "rc:1") (:asm "neg" rt ra) (:doc "Negate")
  (let ((a (xwrap (lognot (reg gpr ra)))))
    (xo-finish (xwrap (+ a 1)) (xoverflow a 0 1))))

;;; multiply and divide

(defppu mulli ((7 6) "rt:5 ra:5 si:16") (:asm "mulli" rt ra si) (:doc "Multiply Low Immediate")
  (set-reg gpr rt (xwrap (* (xsext (reg gpr ra)) (sext 16 si)))))

(defppu mullw ((31 6) "rt:5 ra:5 rb:5 oe:1" (235 9) "rc:1") (:asm "mullw" rt ra rb)
  (:doc "Multiply Low Word")
  (let ((p (* (sext 32 (reg gpr ra)) (sext 32 (reg gpr rb)))))
    (xo-finish (xwrap p) (b2i (/= p (sext 32 p))))))

(defppu mulld ((31 6) "rt:5 ra:5 rb:5 oe:1" (233 9) "rc:1") (:asm "mulld" rt ra rb)
  (:feature :ppc64) (:doc "Multiply Low Doubleword")
  (let ((p (* (sext 64 (reg gpr ra)) (sext 64 (reg gpr rb)))))
    (xo-finish (wrap 64 p) (b2i (/= p (sext 64 p))))))

(defppu mulhw ((31 6) "rt:5 ra:5 rb:5 ." (75 9) "rc:1") (:asm "mulhw" rt ra rb)
  (:doc "Multiply High Word")
  (let* ((h (mulh 32 (reg gpr ra) (reg gpr rb) :signed))
         (r (cell-choice (wrap 64 (sext 32 h)) "[PS3AUTO] ppu_integer_arithmetic" (word-result h))))
    (set-reg gpr rt r) (rc-cr0 r)))

(defppu mulhwu ((31 6) "rt:5 ra:5 rb:5 ." (11 9) "rc:1") (:asm "mulhwu" rt ra rb)
  (:doc "Multiply High Word Unsigned")
  (let* ((h (mulh 32 (reg gpr ra) (reg gpr rb)))
         (r (cell-choice h "[PS3AUTO] ppu_integer_arithmetic" (word-result h))))
    (set-reg gpr rt r) (rc-cr0 r)))

(defppu mulhd ((31 6) "rt:5 ra:5 rb:5 ." (73 9) "rc:1") (:asm "mulhd" rt ra rb)
  (:feature :ppc64) (:doc "Multiply High Doubleword")
  (let ((r (mulh 64 (reg gpr ra) (reg gpr rb) :signed)))
    (set-reg gpr rt r) (rc-cr0 r)))

(defppu mulhdu ((31 6) "rt:5 ra:5 rb:5 ." (9 9) "rc:1") (:asm "mulhdu" rt ra rb)
  (:feature :ppc64) (:doc "Multiply High Doubleword Unsigned")
  (let ((r (mulh 64 (reg gpr ra) (reg gpr rb))))
    (set-reg gpr rt r) (rc-cr0 r)))

(defppu divw ((31 6) "rt:5 ra:5 rb:5 oe:1" (491 9) "rc:1") (:asm "divw" rt ra rb) (:doc "Divide Word")
  (let* ((a (sext 32 (reg gpr ra))) (b (sext 32 (reg gpr rb)))
         (o (or (= b 0) (and (= a #x-80000000) (= b -1)))))
    (xo-finish (cond ((= b 0) (cell-choice 0 "[PS3AUTO] ppu_integer_arithmetic"
                                           (g750-choice (if (< a 0) #xFFFFFFFF 0) "[DOLPHIN] divwx" (xundefined))))
                     (o (g750-choice #xFFFFFFFF "[DOLPHIN] divwx" (xundefined)))
                     (t (let ((q (wrap 32 (truncate a b))))
                          (cell-choice q "[PS3AUTO] ppu_integer_arithmetic" (word-result q)))))
               (b2i o))))

(defppu divwu ((31 6) "rt:5 ra:5 rb:5 oe:1" (459 9) "rc:1") (:asm "divwu" rt ra rb)
  (:doc "Divide Word Unsigned")
  (let ((a (wrap 32 (reg gpr ra))) (b (wrap 32 (reg gpr rb))))
    (xo-finish (if (= b 0)
                   (cell-choice 0 "[PS3AUTO] ppu_integer_arithmetic" (g750-choice 0 "[DOLPHIN] divwux" (xundefined)))
                   (let ((q (truncate a b)))
                     (cell-choice q "[PS3AUTO] ppu_integer_arithmetic" (word-result q))))
               (b2i (= b 0)))))

(defppu divd ((31 6) "rt:5 ra:5 rb:5 oe:1" (489 9) "rc:1") (:asm "divd" rt ra rb)
  (:feature :ppc64) (:doc "Divide Doubleword")
  (let* ((a (sext 64 (reg gpr ra))) (b (sext 64 (reg gpr rb)))
         (o (or (= b 0) (and (= a #x-8000000000000000) (= b -1)))))
    (xo-finish (if o (cell-choice 0 "[PS3AUTO] ppu_integer_arithmetic" (undefined 64)) (wrap 64 (truncate a b)))
               (b2i o))))

(defppu divdu ((31 6) "rt:5 ra:5 rb:5 oe:1" (457 9) "rc:1") (:asm "divdu" rt ra rb)
  (:feature :ppc64) (:doc "Divide Doubleword Unsigned")
  (let ((a (reg gpr ra)) (b (reg gpr rb)))
    (xo-finish (if (= b 0) (cell-choice 0 "[PS3AUTO] ppu_integer_arithmetic" (undefined 64)) (truncate a b))
               (b2i (= b 0)))))

;;; compare and trap

(defppu cmpi ((11 6) "bf:3 . l:1 ra:5 si:16") (:asm "cmpi" bf l ra si) (:doc "Compare Immediate")
  (set-cr-cmps bf (cmp-width l (sext 64 (reg gpr ra)) (sext 32 (reg gpr ra))) (sext 16 si)))

(defppu cmp ((31 6) "bf:3 . l:1 ra:5 rb:5" (0 10) ".") (:asm "cmp" bf l ra rb) (:doc "Compare")
  (cmp-width l
      (set-cr-cmps bf (sext 64 (reg gpr ra)) (sext 64 (reg gpr rb)))
      (set-cr-cmps bf (sext 32 (reg gpr ra)) (sext 32 (reg gpr rb)))))

(defppu cmpli ((10 6) "bf:3 . l:1 ra:5 ui:16") (:asm "cmpli" bf l ra ui)
  (:doc "Compare Logical Immediate")
  (set-cr-cmps bf (cmp-width l (reg gpr ra) (wrap 32 (reg gpr ra))) ui))

(defppu cmpl ((31 6) "bf:3 . l:1 ra:5 rb:5" (32 10) ".") (:asm "cmpl" bf l ra rb) (:doc "Compare Logical")
  (cmp-width l
      (set-cr-cmps bf (reg gpr ra) (reg gpr rb))
      (set-cr-cmps bf (wrap 32 (reg gpr ra)) (wrap 32 (reg gpr rb)))))

;; TO bits, MSB first: signed <, signed >, =, unsigned <, unsigned >
(defmacro trap-when (to a b ua ub)
  `(when (or (and (= (msb-bit 5 ,to 0) 1) (< ,a ,b))
             (and (= (msb-bit 5 ,to 1) 1) (> ,a ,b))
             (and (= (msb-bit 5 ,to 2) 1) (= ,a ,b))
             (and (= (msb-bit 5 ,to 3) 1) (< ,ua ,ub))
             (and (= (msb-bit 5 ,to 4) 1) (> ,ua ,ub)))
     (raise :trap)))

(defppu twi ((3 6) "to:5 ra:5 si:16") (:asm "twi" to ra si) (:doc "Trap Word Immediate")
  (trap-when to (sext 32 (reg gpr ra)) (sext 16 si) (wrap 32 (reg gpr ra)) (wrap 32 (sext 16 si))))

(defppu tw ((31 6) "to:5 ra:5 rb:5" (4 10) ".") (:asm "tw" to ra rb) (:doc "Trap Word")
  (trap-when to (sext 32 (reg gpr ra)) (sext 32 (reg gpr rb)) (wrap 32 (reg gpr ra)) (wrap 32 (reg gpr rb))))

(defppu tdi ((2 6) "to:5 ra:5 si:16") (:asm "tdi" to ra si) (:feature :ppc64) (:doc "Trap Doubleword Immediate")
  (trap-when to (sext 64 (reg gpr ra)) (sext 16 si) (reg gpr ra) (wrap 64 (sext 16 si))))

(defppu td ((31 6) "to:5 ra:5 rb:5" (68 10) ".") (:asm "td" to ra rb) (:feature :ppc64) (:doc "Trap Doubleword")
  (trap-when to (sext 64 (reg gpr ra)) (sext 64 (reg gpr rb)) (reg gpr ra) (reg gpr rb)))

;;; logical

(defppu andi. ((28 6) "rs:5 ra:5 ui:16") (:asm "andi." ra rs ui) (:doc "AND Immediate")
  (let ((r (logand (reg gpr rs) ui))) (set-reg gpr ra r) (update-cr0 r)))
(defppu andis. ((29 6) "rs:5 ra:5 ui:16") (:asm "andis." ra rs ui) (:doc "AND Immediate Shifted")
  (let ((r (logand (reg gpr rs) (ash ui 16)))) (set-reg gpr ra r) (update-cr0 r)))
(defppu ori ((24 6) "rs:5 ra:5 ui:16") (:asm "ori" ra rs ui) (:doc "OR Immediate")
  (set-reg gpr ra (logior (reg gpr rs) ui)))
(defppu oris ((25 6) "rs:5 ra:5 ui:16") (:asm "oris" ra rs ui) (:doc "OR Immediate Shifted")
  (set-reg gpr ra (logior (reg gpr rs) (ash ui 16))))
(defppu xori ((26 6) "rs:5 ra:5 ui:16") (:asm "xori" ra rs ui) (:doc "XOR Immediate")
  (set-reg gpr ra (logxor (reg gpr rs) ui)))
(defppu xoris ((27 6) "rs:5 ra:5 ui:16") (:asm "xoris" ra rs ui) (:doc "XOR Immediate Shifted")
  (set-reg gpr ra (logxor (reg gpr rs) (ash ui 16))))

(defppu and ((31 6) "rs:5 ra:5 rb:5" (28 10) "rc:1") (:asm "and" ra rs rb) (:doc "AND")
  (ra-finish (logand (reg gpr rs) (reg gpr rb))))
(defppu or ((31 6) "rs:5 ra:5 rb:5" (444 10) "rc:1") (:asm "or" ra rs rb) (:doc "OR")
  (ra-finish (logior (reg gpr rs) (reg gpr rb))))
(defppu xor ((31 6) "rs:5 ra:5 rb:5" (316 10) "rc:1") (:asm "xor" ra rs rb) (:doc "XOR")
  (ra-finish (logxor (reg gpr rs) (reg gpr rb))))
(defppu nand ((31 6) "rs:5 ra:5 rb:5" (476 10) "rc:1") (:asm "nand" ra rs rb) (:doc "NAND")
  (ra-finish (xwrap (lognot (logand (reg gpr rs) (reg gpr rb))))))
(defppu nor ((31 6) "rs:5 ra:5 rb:5" (124 10) "rc:1") (:asm "nor" ra rs rb) (:doc "NOR")
  (ra-finish (xwrap (lognot (logior (reg gpr rs) (reg gpr rb))))))
(defppu eqv ((31 6) "rs:5 ra:5 rb:5" (284 10) "rc:1") (:asm "eqv" ra rs rb) (:doc "Equivalent")
  (ra-finish (xwrap (lognot (logxor (reg gpr rs) (reg gpr rb))))))
(defppu andc ((31 6) "rs:5 ra:5 rb:5" (60 10) "rc:1") (:asm "andc" ra rs rb) (:doc "AND with Complement")
  (ra-finish (logand (reg gpr rs) (xwrap (lognot (reg gpr rb))))))
(defppu orc ((31 6) "rs:5 ra:5 rb:5" (412 10) "rc:1") (:asm "orc" ra rs rb) (:doc "OR with Complement")
  (ra-finish (logior (reg gpr rs) (xwrap (lognot (reg gpr rb))))))

(defppu extsb ((31 6) "rs:5 ra:5 00000" (954 10) "rc:1") (:asm "extsb" ra rs) (:doc "Extend Sign Byte")
  (ra-finish (xwrap (sext 8 (reg gpr rs)))))
(defppu extsh ((31 6) "rs:5 ra:5 00000" (922 10) "rc:1") (:asm "extsh" ra rs) (:doc "Extend Sign Halfword")
  (ra-finish (xwrap (sext 16 (reg gpr rs)))))
(defppu extsw ((31 6) "rs:5 ra:5 00000" (986 10) "rc:1") (:asm "extsw" ra rs) (:feature :ppc64) (:doc "Extend Sign Word")
  (ra-finish (wrap 64 (sext 32 (reg gpr rs)))))
(defppu cntlzw ((31 6) "rs:5 ra:5 00000" (26 10) "rc:1") (:asm "cntlzw" ra rs)
  (:doc "Count Leading Zeros Word")
  (ra-finish (clz 32 (reg gpr rs))))
(defppu cntlzd ((31 6) "rs:5 ra:5 00000" (58 10) "rc:1") (:asm "cntlzd" ra rs)
  (:feature :ppc64) (:doc "Count Leading Zeros Doubleword")
  (ra-finish (clz 64 (reg gpr rs))))

;;; rotate

(defppu rlwinm ((21 6) "rs:5 ra:5 sh:5 mb:5 me:5 rc:1") (:asm "rlwinm" ra rs sh mb me)
  (:doc "Rotate Left Word Immediate then AND with Mask")
  (ra-finish (gpr-value (logand (rotl32x (reg gpr rs) sh) (ppc-mask (+ mb 32) (+ me 32))))))

(defppu rlwnm ((23 6) "rs:5 ra:5 rb:5 mb:5 me:5 rc:1") (:asm "rlwnm" ra rs rb mb me)
  (:doc "Rotate Left Word then AND with Mask")
  (ra-finish (gpr-value (logand (rotl32x (reg gpr rs) (bit-field (reg gpr rb) 0 5))
                                (ppc-mask (+ mb 32) (+ me 32))))))

(defppu rlwimi ((20 6) "rs:5 ra:5 sh:5 mb:5 me:5 rc:1") (:asm "rlwimi" ra rs sh mb me)
  (:doc "Rotate Left Word Immediate then Mask Insert")
  (let ((m (ppc-mask (+ mb 32) (+ me 32))))
    (ra-finish (gpr-value (logior (logand (rotl32x (reg gpr rs) sh) m)
                                  (logand (reg gpr ra) (wrap 64 (lognot m))))))))

(defppu rldicl ((30 6) "rs:5 ra:5 sh:5 mb:6" (0 3) "sh5:1 rc:1") (:asm "rldicl" ra rs (sh6 sh sh5) (md6 mb))
  (:feature :ppc64) (:doc "Rotate Left Doubleword Immediate then Clear Left")
  (ra-finish (logand (rotl 64 (reg gpr rs) (logior (ash sh5 5) sh)) (ppc-mask (md6 mb) 63))))

(defppu rldicr ((30 6) "rs:5 ra:5 sh:5 me:6" (1 3) "sh5:1 rc:1") (:asm "rldicr" ra rs (sh6 sh sh5) (md6 me))
  (:feature :ppc64) (:doc "Rotate Left Doubleword Immediate then Clear Right")
  (ra-finish (logand (rotl 64 (reg gpr rs) (logior (ash sh5 5) sh)) (ppc-mask 0 (md6 me)))))

(defppu rldic ((30 6) "rs:5 ra:5 sh:5 mb:6" (2 3) "sh5:1 rc:1") (:asm "rldic" ra rs (sh6 sh sh5) (md6 mb))
  (:feature :ppc64) (:doc "Rotate Left Doubleword Immediate then Clear")
  (let ((n (logior (ash sh5 5) sh)))
    (ra-finish (logand (rotl 64 (reg gpr rs) n) (ppc-mask (md6 mb) (- 63 n))))))

(defppu rldimi ((30 6) "rs:5 ra:5 sh:5 mb:6" (3 3) "sh5:1 rc:1") (:asm "rldimi" ra rs (sh6 sh sh5) (md6 mb))
  (:feature :ppc64) (:doc "Rotate Left Doubleword Immediate then Mask Insert")
  (let* ((n (logior (ash sh5 5) sh)) (m (ppc-mask (md6 mb) (- 63 n))))
    (ra-finish (logior (logand (rotl 64 (reg gpr rs) n) m)
                       (logand (reg gpr ra) (wrap 64 (lognot m)))))))

(defppu rldcl ((30 6) "rs:5 ra:5 rb:5 mb:6" (8 4) "rc:1") (:asm "rldcl" ra rs rb (md6 mb))
  (:feature :ppc64) (:doc "Rotate Left Doubleword then Clear Left")
  (ra-finish (logand (rotl 64 (reg gpr rs) (bit-field (reg gpr rb) 0 6)) (ppc-mask (md6 mb) 63))))

(defppu rldcr ((30 6) "rs:5 ra:5 rb:5 me:6" (9 4) "rc:1") (:asm "rldcr" ra rs rb (md6 me))
  (:feature :ppc64) (:doc "Rotate Left Doubleword then Clear Right")
  (ra-finish (logand (rotl 64 (reg gpr rs) (bit-field (reg gpr rb) 0 6)) (ppc-mask 0 (md6 me)))))

;;; shift
;;; The count of the word shifts is 6 bits and of the doubleword shifts 7
;;; bits, so a count of 32..63 (64..127) shifts everything out.

(defppu slw ((31 6) "rs:5 ra:5 rb:5" (24 10) "rc:1") (:asm "slw" ra rs rb) (:doc "Shift Left Word")
  (ra-finish (wrap 32 (ash (wrap 32 (reg gpr rs)) (bit-field (reg gpr rb) 0 6)))))

(defppu srw ((31 6) "rs:5 ra:5 rb:5" (536 10) "rc:1") (:asm "srw" ra rs rb) (:doc "Shift Right Word")
  (ra-finish (ash (wrap 32 (reg gpr rs)) (- (bit-field (reg gpr rb) 0 6)))))

(defppu sld ((31 6) "rs:5 ra:5 rb:5" (27 10) "rc:1") (:asm "sld" ra rs rb) (:feature :ppc64) (:doc "Shift Left Doubleword")
  (ra-finish (wrap 64 (ash (reg gpr rs) (bit-field (reg gpr rb) 0 7)))))

(defppu srd ((31 6) "rs:5 ra:5 rb:5" (539 10) "rc:1") (:asm "srd" ra rs rb) (:feature :ppc64) (:doc "Shift Right Doubleword")
  (ra-finish (ash (reg gpr rs) (- (bit-field (reg gpr rb) 0 7)))))

;; algebraic right shift of the signed value s by n; CA <- s < 0 and a 1 bit
;; was shifted out
(defmacro sra-finish (s n)
  (let ((v (gensym "S")) (k (gensym "N")))
    `(let ((,v ,s) (,k ,n))
       (set-xer-ca (b2i (and (< ,v 0) (/= (shifted-out ,v ,k) 0))))
       (ra-finish (xwrap (ash ,v (- ,k)))))))

(defppu sraw ((31 6) "rs:5 ra:5 rb:5" (792 10) "rc:1") (:asm "sraw" ra rs rb)
  (:doc "Shift Right Algebraic Word")
  (sra-finish (sext 32 (reg gpr rs)) (bit-field (reg gpr rb) 0 6)))

(defppu srawi ((31 6) "rs:5 ra:5 sh:5" (824 10) "rc:1") (:asm "srawi" ra rs sh)
  (:doc "Shift Right Algebraic Word Immediate")
  (sra-finish (sext 32 (reg gpr rs)) sh))

(defppu srad ((31 6) "rs:5 ra:5 rb:5" (794 10) "rc:1") (:asm "srad" ra rs rb)
  (:feature :ppc64) (:doc "Shift Right Algebraic Doubleword")
  (sra-finish (sext 64 (reg gpr rs)) (bit-field (reg gpr rb) 0 7)))

(defppu sradi ((31 6) "rs:5 ra:5 sh:5" (413 9) "sh5:1 rc:1") (:asm "sradi" ra rs (sh6 sh sh5))
  (:feature :ppc64) (:doc "Shift Right Algebraic Doubleword Immediate")
  (sra-finish (sext 64 (reg gpr rs)) (logior (ash sh5 5) sh)))
