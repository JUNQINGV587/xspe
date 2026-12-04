;;;; byte.lisp - the Alpha byte manipulation (EXT INS MSK ZAP), and the BWX, CIX and MVI operate instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [AAH] 4.6, 4.12 and 4.13 *(unverified: from memory)*. The byte
;;;; manipulation instructions take a byte offset from Rbv<2:0> and a size
;;;; of 1, 2, 4 or 8 bytes (B W L Q):
;;;;
;;;;   EXTxL  Rc <- (Ra >> 8 * off) truncated to the size
;;;;   EXTxH  Rc <- (Ra << (64 - 8 * off) mod 64) truncated to the size
;;;;   INSxL  Rc <- (Ra truncated to the size) << 8 * off, the low 64 bits
;;;;   INSxH  Rc <- the bits of the same shift above bit 63, moved down
;;;;          (zero when off = 0)
;;;;   MSKxL  Rc <- Ra with the bytes that INSxL writes cleared
;;;;   MSKxH  Rc <- Ra with the bytes that INSxH writes cleared
;;;;   ZAP    Rc <- Ra with byte i cleared where Rbv<i> = 1
;;;;   ZAPNOT Rc <- Ra with byte i cleared where Rbv<i> = 0
;;;;
;;;; The handbook writes them with BYTE_ZAP and a byte mask of the size
;;;; shifted by off; the forms below are the same values as shifts and
;;;; masks of the core vocabulary.

(in-package :isa.alpha)

;; the 64-bit mask with byte i all ones where bit i of M is 1
(defmacro byte-mask64 (m)
  (let ((g (gensym "M")))
    `(let ((,g ,m))
       (logior ,@(loop for i below 8 collect `(ash (* #xFF (bit-at ,g ,i)) ,(* 8 i)))))))

(defmacro defbyteops (size-letter bits)
  (flet ((n (fmt) (intern (format nil fmt size-letter) :isa.alpha)))
    `(progn
       (defopr ,(n "EXT~AL") (b) (:doc ,(format nil "Extract ~A Low" size-letter))
         (set-reg r rc (wrap ,bits (ash (reg r ra) (- (* 8 (wrap 3 b)))))))
       ,@(unless (= bits 8)
           `((defopr ,(n "EXT~AH") (b) (:doc ,(format nil "Extract ~A High" size-letter))
               (set-reg r rc (wrap ,bits (ash (reg r ra) (wrap 6 (- 64 (* 8 (wrap 3 b))))))))))
       (defopr ,(n "INS~AL") (b) (:doc ,(format nil "Insert ~A Low" size-letter))
         (set-reg r rc (wrap 64 (ash (wrap ,bits (reg r ra)) (* 8 (wrap 3 b))))))
       ,@(unless (= bits 8)
           `((defopr ,(n "INS~AH") (b) (:doc ,(format nil "Insert ~A High" size-letter))
               (set-reg r rc (ash (wrap ,bits (reg r ra)) (- (* 8 (wrap 3 b)) 64))))))
       (defopr ,(n "MSK~AL") (b) (:doc ,(format nil "Mask ~A Low" size-letter))
         (set-reg r rc (logandc2 (reg r ra) (wrap 64 (ash (ones ,bits) (* 8 (wrap 3 b)))))))
       ,@(unless (= bits 8)
           `((defopr ,(n "MSK~AH") (b) (:doc ,(format nil "Mask ~A High" size-letter))
               (set-reg r rc (logandc2 (reg r ra) (ash (ones ,bits) (- (* 8 (wrap 3 b)) 64)))))))
       ',size-letter)))

(defbyteops "B" 8)
(defbyteops "W" 16)
(defbyteops "L" 32)
(defbyteops "Q" 64)

(defopr zap (b) (:doc "Zero Bytes") (set-reg r rc (logandc2 (reg r ra) (byte-mask64 b))))
(defopr zapnot (b) (:doc "Zero Bytes Not Masked") (set-reg r rc (logand (reg r ra) (byte-mask64 b))))

;;; ---- BWX: sign extension ------------------------------------------------------------
;;;
;;; binutils has the register forms only; the handbook gives SEXTB and
;;; SEXTW a literal form too *(unverified)*: a word of it is not in the
;;; table, so an OPCDEC here (a named gap, README.md).

(defopr sextb (b) (:doc "Sign Extend Byte") (set-reg r rc (wrap 64 (sext 8 b))))
(defopr sextw (b) (:doc "Sign Extend Word") (set-reg r rc (wrap 64 (sext 16 b))))

;;; ---- CIX: counts ------------------------------------------------------------------

(defopr ctpop (b) (:doc "Count Population") (set-reg r rc (popcnt 64 b)))
(defopr ctlz (b) (:doc "Count Leading Zero") (set-reg r rc (clz 64 b)))
(defopr cttz (b) (:doc "Count Trailing Zero") (set-reg r rc (ctz 64 b)))

;;; ---- MVI: the multimedia instructions ------------------------------------------------
;;;
;;; [AAH] 4.13 *(unverified)*. Lanes are LSB-0 (core's lane-le): byte i is
;;; bits 8i+7..8i.

;; the sum of FORM for I 0..7
(defmacro sum-bytes (i form)
  `(+ ,@(loop for k below 8 collect `(let ((,i ,k)) ,form))))

;; PERR: the sum of the absolute differences of the eight bytes
(defopr perr (b) (:doc "Pixel Error")
  (let ((a (reg r ra)))
    (set-reg r rc (sum-bytes i (absdiff 8 (lane-le 8 a i) (lane-le 8 b i))))))

(defopr unpkbw (b) (:doc "Unpack Bytes to Words")
  (set-reg r rc (vlanes-le 16 4 (i) (lane-le 8 b i))))
(defopr unpkbl (b) (:doc "Unpack Bytes to Longwords")
  (set-reg r rc (vlanes-le 32 2 (i) (lane-le 8 b i))))
(defopr pkwb (b) (:doc "Pack Words to Bytes")
  (set-reg r rc (vlanes-le 8 4 (i) (lane-le 16 b i))))
(defopr pklb (b) (:doc "Pack Longwords to Bytes")
  (set-reg r rc (vlanes-le 8 2 (i) (lane-le 32 b i))))

;; MINxxx, MAXxxx: lane-wise minimum and maximum, signed (S) or unsigned
;; (U), of the bytes (B8) or words (W4)
(defmacro defminmax (name doc w n signed max)
  `(defopr ,name (b) (:doc ,doc)
     (let ((a (reg r ra)))
       (set-reg r rc
                (vlanes-le ,w ,n (i)
                  (let ((x (lane-le ,w a i)) (y (lane-le ,w b i)))
                    (if (,(if max '> '<) ,@(if signed `((sext ,w x) (sext ,w y)) '(x y))) x y)))))))
(defminmax minub8 "Vector Unsigned Byte Minimum" 8 8 nil nil)
(defminmax minsb8 "Vector Signed Byte Minimum" 8 8 t nil)
(defminmax minuw4 "Vector Unsigned Word Minimum" 16 4 nil nil)
(defminmax minsw4 "Vector Signed Word Minimum" 16 4 t nil)
(defminmax maxub8 "Vector Unsigned Byte Maximum" 8 8 nil t)
(defminmax maxsb8 "Vector Signed Byte Maximum" 8 8 t t)
(defminmax maxuw4 "Vector Unsigned Word Maximum" 16 4 nil t)
(defminmax maxsw4 "Vector Signed Word Maximum" 16 4 t t)
