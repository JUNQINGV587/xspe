;;;; decimal.lisp - the VAX packed decimal instructions: ADDP SUBP MULP DIVP, MOVP CMPP, CVTLP CVTPL, ASHP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Decimal String Instructions" *(unverified: every fact of
;;;; this file is from memory)*. A packed decimal string of LEN digits
;;;; (0-31; more is a reserved operand fault) is LEN/2 + 1 bytes at its
;;;; address: two digits a byte, the most significant first, the last
;;;; byte's low nibble the sign (A C E F plus, B D minus; written C and D),
;;;; and an even LEN's first nibble 0. A digit above 9 or a sign below A is
;;;; an invalid string: UNPREDICTABLE, refused (+unpred-decimal+).
;;;;
;;;; A result is written with its low LEN digits; when it does not fit,
;;;; V is set and, with PSL<DV>, the decimal overflow trap (type 6) is
;;;; taken after it. A zero result is written plus (a minus zero only on
;;;; an overflow). The codes: N the sign, Z a zero, V the overflow, C 0.
;;;; Each instruction leaves R0-R3 (R0-R5) as its page says: 0 for the
;;;; lengths, the operands' addresses for the strings.
;;;;
;;;; Not described yet, refused as opcodes without semantics: CVTPS,
;;;; CVTSP, CVTPT, CVTTP (the numeric strings) and EDITPC (the edit
;;;; pattern operators).

(in-package :isa.vax)

(defconstant +unpred-decimal+ 11)

;; 10^K
(defvaxfn (pow10 (unsigned-byte 128)) ((k (unsigned-byte 6)))
  (let ((p 1))
    (dotimes (i k) (setq p (* p 10)))
    p))

(defmacro pk-bytes (len) `(+ (ash ,len -1) 1))

;; the nibble I of the string (0 the sign, 1 the least significant digit)
(defmacro pk-nibble (len addr i)
  `(let ((b (rd 8 (wrap 32 (+ ,addr (- (pk-bytes ,len) 1 (ash ,i -1)))))))
     (if (= (bit-at ,i 0) 1) (bit-field b 4 4) (bit-field b 0 4))))

;; the magnitude of the string; an invalid digit is refused
(defvaxfn (pk-mag (unsigned-byte 128)) ((len (unsigned-byte 16)) (addr (unsigned-byte 32)))
  (let ((m 0) (i len))
    (loop while (> i 0)
          do (let ((d (pk-nibble len addr i)))
               (when (> d 9) (unpredictable +unpred-decimal+))
               (setq m (+ (* m 10) d) i (- i 1))))
    m))

;; 1 when the string's sign is minus
(defvaxfn (pk-neg (unsigned-byte 1)) ((len (unsigned-byte 16)) (addr (unsigned-byte 32)))
  (let ((s (pk-nibble len addr 0)))
    (if (< s 10)
        (progn (unpredictable +unpred-decimal+) 0)
        (b2i (or (= s 11) (= s 13))))))

;; write NEG and MAG's low LEN digits; -> 1 when MAG did not fit
(defvaxfn (pk-write (unsigned-byte 1)) ((len (unsigned-byte 16)) (addr (unsigned-byte 32))
                                        (neg (unsigned-byte 1)) (mag (unsigned-byte 128)))
  (let* ((lim (mcall pow10 len)) (ovf (b2i (>= mag lim))) (m (mod mag lim))
         (sign (if (and (= neg 1) (or (/= m 0) (= ovf 1))) 13 12))
         (nb (pk-bytes len)))
    (mcall probe-range addr nb 1)
    (exit-if-raised)
    (let ((i 0))
      (loop while (< i nb)
            do (let* ((lo (if (= i 0) sign (let ((d (rem m 10))) (setq m (floor m 10)) d)))
                      (hi (if (< (+ (* 2 i) 1) (+ len 1))
                              (let ((d (rem m 10))) (setq m (floor m 10)) d)
                              0)))
                 (wr 8 (wrap 32 (+ addr (- nb 1 i))) (logior lo (ash hi 4)))
                 (setq i (+ i 1)))))
    ovf))

;; the codes of a result, and the overflow trap
(defmacro cc-decimal (neg mag ovf)
  `(progn
     (set-reg-fields psl n (b2i (and (= ,neg 1) (/= ,mag 0))) z (zbit ,mag) v ,ovf c 0)
     (when (and (= ,ovf 1) (= (reg-field psl dv) 1)) (arith-trap +arith-dec-ovf+))))

(defmacro len-check (&rest lens)
  `(or ,@(mapcar (lambda (l) `(> ,l 31)) lens)))

;; the operand (LEN ADDR) read: binds NEG and MAG (header)
(defmacro with-packed (((neg mag) len addr) &body body)
  `(let* ((,mag (mcall pk-mag ,len ,addr)) (,neg (progn (exit-if-raised) (mcall pk-neg ,len ,addr))))
     (exit-if-raised)
     ,@body))

;; write the result (NEG MAG) of LEN digits at ADDR, its codes and trap
;; write a result known by its low digits LOW (below 10^LEN) and whether
;; the whole one overflows OVF
(defmacro pk-result-ovf (len addr neg low ovf)
  `(let ((o (mcall pk-write ,len ,addr ,neg (if (= ,ovf 1) (+ ,low (mcall pow10 ,len)) ,low))))
     (exit-if-raised)
     (cc-decimal ,neg ,low o)))

(defmacro pk-result (len addr neg mag)
  `(let ((ovf (mcall pk-write ,len ,addr ,neg ,mag)))
     (exit-if-raised)
     (let ((m (mod ,mag (mcall pow10 ,len))))
       (cc-decimal ,neg m ovf))))

;; A + B or A - B (SUB 1) of two strings into a third
(defmacro do-addp (sub alen aaddr blen baddr rlen raddr)
  `(with-packed ((na ma) ,alen ,aaddr)
     (with-packed ((nb mb) ,blen ,baddr)
       (let* ((nb2 (logxor nb ,sub))
              (same (= na nb2))
              (neg (if same na (if (>= ma mb) na nb2)))
              (mag (if same (+ ma mb) (if (>= ma mb) (- ma mb) (- mb ma)))))
         (pk-result ,rlen ,raddr neg mag)))))

(defvax addp4 (addlen addaddr sumlen sumaddr)
  (:doc "ADDP4 addlen.rw, addaddr.ab, sumlen.rw, sumaddr.ab")
  (if (len-check addlen sumlen)
      (raise :reserved-operand)
      (progn
        (do-addp 0 sumlen sumaddr addlen addaddr sumlen sumaddr)
        (set-reg r 0 0) (set-reg r 1 addaddr) (set-reg r 2 0) (set-reg r 3 sumaddr))))

(defvax addp6 (add1len add1addr add2len add2addr sumlen sumaddr)
  (:doc "ADDP6 add1len.rw, add1addr.ab, add2len.rw, add2addr.ab, sumlen.rw, sumaddr.ab")
  (if (len-check add1len add2len sumlen)
      (raise :reserved-operand)
      (progn
        (do-addp 0 add2len add2addr add1len add1addr sumlen sumaddr)
        (set-reg r 0 0) (set-reg r 1 add1addr) (set-reg r 2 0) (set-reg r 3 add2addr)
        (set-reg r 4 0) (set-reg r 5 sumaddr))))

(defvax subp4 (sublen subaddr diflen difaddr)
  (:doc "SUBP4 sublen.rw, subaddr.ab, diflen.rw, difaddr.ab: dif - sub")
  (if (len-check sublen diflen)
      (raise :reserved-operand)
      (progn
        (do-addp 1 diflen difaddr sublen subaddr diflen difaddr)
        (set-reg r 0 0) (set-reg r 1 subaddr) (set-reg r 2 0) (set-reg r 3 difaddr))))

(defvax subp6 (sublen subaddr minlen minaddr diflen difaddr)
  (:doc "SUBP6 sublen.rw, subaddr.ab, minlen.rw, minaddr.ab, diflen.rw, difaddr.ab: min - sub")
  (if (len-check sublen minlen diflen)
      (raise :reserved-operand)
      (progn
        (do-addp 1 minlen minaddr sublen subaddr diflen difaddr)
        (set-reg r 0 0) (set-reg r 1 subaddr) (set-reg r 2 0) (set-reg r 3 minaddr)
        (set-reg r 4 0) (set-reg r 5 difaddr))))

;; A * B mod M by doubling (A, B < 2^104, M <= 10^31: no step past 2^106)
(defvaxfn (mulmod (unsigned-byte 128)) ((a (unsigned-byte 128)) (b (unsigned-byte 128)) (m (unsigned-byte 128)))
  (let ((r 0) (i 104))
    (loop while (> i 0)
          do (setq i (- i 1))
             (setq r (mod (+ (* 2 r) (if (= (bit-at b i) 1) a 0)) m)))
    r))

(defvax mulp (mulrlen mulraddr muldlen muldaddr prodlen prodaddr)
  (:doc "MULP mulrlen.rw, mulraddr.ab, muldlen.rw, muldaddr.ab, prodlen.rw, prodaddr.ab")
  (if (len-check mulrlen muldlen prodlen)
      (raise :reserved-operand)
      (with-packed ((na ma) mulrlen mulraddr)
        (with-packed ((nb mb) muldlen muldaddr)
          (let* ((lim (mcall pow10 prodlen))
                 (ovf (b2i (and (/= mb 0) (>= ma (floor (+ lim mb -1) mb)))))
                 (low (mcall mulmod ma mb lim))
                 (neg (logxor na nb)))
            (pk-result-ovf prodlen prodaddr neg low ovf)
            (set-reg r 0 0) (set-reg r 1 mulraddr) (set-reg r 2 0) (set-reg r 3 muldaddr)
            (set-reg r 4 0) (set-reg r 5 prodaddr))))))

(defvax divp (divrlen divraddr divdlen divdaddr quolen quoaddr)
  (:doc "DIVP divrlen.rw, divraddr.ab, divdlen.rw, divdaddr.ab, quolen.rw, quoaddr.ab")
  (if (len-check divrlen divdlen quolen)
      (raise :reserved-operand)
      (with-packed ((na ma) divrlen divraddr)
        (with-packed ((nb mb) divdlen divdaddr)
          (if (= ma 0)
              (arith-trap +arith-div-trap+)
              (let ((q (floor mb ma)) (neg (logxor na nb)))
                (pk-result quolen quoaddr neg q)
                (set-reg r 0 0) (set-reg r 1 divraddr) (set-reg r 2 0) (set-reg r 3 divdaddr)
                (set-reg r 4 0) (set-reg r 5 quoaddr)))))))

(defvax movp (len srcaddr dstaddr)
  (:doc "MOVP len.rw, srcaddr.ab, dstaddr.ab: C kept")
  (if (len-check len)
      (raise :reserved-operand)
      (with-packed ((neg mag) len srcaddr)
        (let ((oc (reg-field psl c)))
          (pk-result len dstaddr neg mag)
          (set-reg-fields psl v 0 c oc))
        (set-reg r 0 0) (set-reg r 1 srcaddr) (set-reg r 2 0) (set-reg r 3 dstaddr))))

;; the codes of a comparison of two signed magnitudes (a minus zero is zero)
(defmacro cc-pcmp (na ma nb mb)
  `(let ((sa (if (= ,ma 0) 0 (if (= ,na 1) -1 1))) (sb (if (= ,mb 0) 0 (if (= ,nb 1) -1 1))))
     (let ((lt (if (/= sa sb) (< sa sb) (if (= sa 1) (< ,ma ,mb) (> ,ma ,mb))))
           (eq (and (= sa sb) (= ,ma ,mb))))
       (set-reg-fields psl n (b2i lt) z (b2i eq) v 0 c 0))))

(defvax cmpp3 (len src1addr src2addr)
  (:doc "CMPP3 len.rw, src1addr.ab, src2addr.ab")
  (if (len-check len)
      (raise :reserved-operand)
      (with-packed ((na ma) len src1addr)
        (with-packed ((nb mb) len src2addr)
          (cc-pcmp na ma nb mb)
          (set-reg r 0 0) (set-reg r 1 src1addr) (set-reg r 2 0) (set-reg r 3 src2addr)))))

(defvax cmpp4 (src1len src1addr src2len src2addr)
  (:doc "CMPP4 src1len.rw, src1addr.ab, src2len.rw, src2addr.ab")
  (if (len-check src1len src2len)
      (raise :reserved-operand)
      (with-packed ((na ma) src1len src1addr)
        (with-packed ((nb mb) src2len src2addr)
          (cc-pcmp na ma nb mb)
          (set-reg r 0 0) (set-reg r 1 src1addr) (set-reg r 2 0) (set-reg r 3 src2addr)))))

(defvax cvtlp (src dstlen dstaddr)
  (:doc "CVTLP src.rl, dstlen.rw, dstaddr.ab")
  (if (len-check dstlen)
      (raise :reserved-operand)
      (let* ((x (sext 32 src)) (neg (b2i (< x 0))) (mag (abs x)))
        (pk-result dstlen dstaddr neg mag)
        (set-reg r 0 0) (set-reg r 1 0) (set-reg r 2 0) (set-reg r 3 dstaddr))))

(defvax cvtpl (srclen srcaddr dst)
  (:doc "CVTPL srclen.rw, srcaddr.ab, dst.wl: V and the integer overflow trap when it does not fit")
  (if (len-check srclen)
      (raise :reserved-operand)
      (with-packed ((neg mag) srclen srcaddr)
        (let* ((x (if (= neg 1) (- mag) mag)) (res (wrap 32 x)))
          (put dst res)
          (set-reg r 0 0) (set-reg r 1 srcaddr) (set-reg r 2 0) (set-reg r 3 0)
          (set-reg-fields psl n (msb 32 res) z (zbit res) v (b2i (/= (sext 32 res) x)) c 0)
          (overflow-trap)))))

;; ASHP: the source times 10^cnt; a right shift (cnt < 0) adds ROUND's low
;; nibble to the most significant digit shifted out
(defvax ashp (cnt srclen srcaddr round dstlen dstaddr)
  (:doc "ASHP cnt.rb, srclen.rw, srcaddr.ab, round.rb, dstlen.rw, dstaddr.ab")
  (if (len-check srclen dstlen)
      (raise :reserved-operand)
      (with-packed ((neg mag) srclen srcaddr)
        (let ((k (sext 8 cnt)))
          (if (>= k 0)
              ;; left: the low digits of mag * 10^k, the overflow from mag
              (if (>= k dstlen)
                  (pk-result-ovf dstlen dstaddr neg 0 (b2i (/= mag 0)))
                  (let ((keep (mcall pow10 (- dstlen k))))
                    (pk-result-ovf dstlen dstaddr neg (* (mod mag keep) (mcall pow10 k)) (b2i (>= mag keep)))))
              (let ((d (- k)))
                (pk-result dstlen dstaddr neg
                           (if (> d 32) 0 (floor (+ (floor mag (mcall pow10 (- d 1))) (wrap 4 round)) 10)))))
          (set-reg r 0 0) (set-reg r 1 srcaddr) (set-reg r 2 0) (set-reg r 3 dstaddr)))))
