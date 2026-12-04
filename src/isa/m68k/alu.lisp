;;;; alu.lisp - the 680x0 integer arithmetic and logic: ADD SUB CMP NEG, AND OR EOR NOT, CLR TST EXT SWAP, MUL DIV, CHK.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] chapter 4 (each instruction's page, its "Condition Codes"),
;;;; table 3-17 for the condition codes. A result is written after every
;;;; read of the instruction, so a fault on a read leaves nothing written.
;;;;
;;;; Undefined condition codes ("undefined" in the manual) are (undefined 1)
;;;; (docs/norm.md, topic 6): DIVU/DIVS's N and Z on an overflow, N Z V on
;;;; a division by zero, CHK's Z V C (and N when within bounds), CHK2/CMP2's
;;;; N and V, MULU.L/MULS.L's nothing. Division by zero clears C and
;;;; traps (vector 5) with the codes so set, as the manual's page writes
;;;; them; a post-instruction trap (the PC stacked is the next instruction's).

(in-package :isa.m68k)

;;; ---- condition codes [M68000PM] 3.6.1, table 3-17 -----------------------

(defmacro msb (sz x) `(bit-at ,x ,(1- sz)))

;; N and Z of an SZ-bit result, V and C cleared (MOVE, AND, TST ...)
(defmacro ccr-logic (sz r)
  `(set-reg-fields sr n (msb ,sz ,r) z (b2i (= ,r 0)) v 0 c 0))

;; ADD: D + S = R; X = C the carry
(defmacro ccr-add (sz s d r)
  `(let ((cy (carry-out ,sz ,d ,s)))
     (set-reg-fields sr x cy n (msb ,sz ,r) z (b2i (= ,r 0)) v (add-overflow ,sz ,d ,s) c cy)))

;; SUB: D - S = R; X = C the borrow
(defmacro ccr-sub (sz s d r)
  `(let ((bw (borrow-out ,sz ,d ,s)))
     (set-reg-fields sr x bw n (msb ,sz ,r) z (b2i (= ,r 0)) v (sub-overflow ,sz ,d ,s) c bw)))

;; CMP: D - S, X unchanged
(defmacro ccr-cmp (sz s d)
  `(let ((r (wrap ,sz (- ,d ,s))))
     (set-reg-fields sr n (msb ,sz r) z (b2i (= r 0)) v (sub-overflow ,sz ,d ,s) c (borrow-out ,sz ,d ,s))))

;; ADDX/SUBX/NEGX: Z cleared if the result is not zero, else unchanged
(defmacro ccr-addx (sz s d r)
  `(let ((cy (carry-out ,sz ,d ,s (reg-field sr x))))
     (set-reg-fields sr x cy n (msb ,sz ,r) z (if (= ,r 0) (reg-field sr z) 0)
                     v (add-overflow ,sz ,d ,s (reg-field sr x)) c cy)))
(defmacro ccr-subx (sz s d r)
  `(let ((bw (borrow-out ,sz ,d ,s (reg-field sr x))))
     (set-reg-fields sr x bw n (msb ,sz ,r) z (if (= ,r 0) (reg-field sr z) 0)
                     v (sub-overflow ,sz ,d ,s (reg-field sr x)) c bw)))

;; the condition CC (a constant 0..15) [M68000PM] table 3-19
(defmacro cond-true (cc)
  (ecase cc
    (0 t) (1 nil)
    (2 `(and (= (reg-field sr c) 0) (= (reg-field sr z) 0)))
    (3 `(or (= (reg-field sr c) 1) (= (reg-field sr z) 1)))
    (4 `(= (reg-field sr c) 0)) (5 `(= (reg-field sr c) 1))
    (6 `(= (reg-field sr z) 0)) (7 `(= (reg-field sr z) 1))
    (8 `(= (reg-field sr v) 0)) (9 `(= (reg-field sr v) 1))
    (10 `(= (reg-field sr n) 0)) (11 `(= (reg-field sr n) 1))
    (12 `(= (reg-field sr n) (reg-field sr v)))
    (13 `(/= (reg-field sr n) (reg-field sr v)))
    (14 `(and (= (reg-field sr z) 0) (= (reg-field sr n) (reg-field sr v))))
    (15 `(or (= (reg-field sr z) 1) (/= (reg-field sr n) (reg-field sr v))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *conditions* '("t" "f" "hi" "ls" "cc" "cs" "ne" "eq" "vc" "vs" "pl" "mi" "ge" "lt" "gt" "le")
    "the conditions by number, as the mnemonics spell them [M68000PM] table 3-19")
  (defun m68k-name (fmt &rest args)
    (intern (string-upcase (apply #'format nil fmt args)) :isa.m68k)))

;; data register writes of a size: the other bits kept [M68000PM] 2.1
(defmacro set-dn (sz n v) `(set-reg-ext d ,n ,sz ,v :keep))

;;; ---- ADD SUB ----------------------------------------------------------------

;; <ea>,Dn and Dn,<ea> forms of an operation OP (+ or -) with its codes
(defmacro def-addsub (op ccr names-ea-d names-d-ea)
  `(progn
     (defm68k* ,names-ea-d
       (:doc ,(format nil "~A <ea>,Dn" op))
       (with-ea (loc ea (ash sz -3))
         (let* ((s (loc-read sz loc)) (dv (wrap sz (reg d dx))) (r (wrap sz (,op dv s))))
           (set-dn sz dx r)
           (,ccr sz s dv r))))
     (defm68k* ,names-d-ea
       (:doc ,(format nil "~A Dn,<ea>" op))
       (with-ea (loc ea (ash sz -3))
         (let* ((s (wrap sz (reg d dx))) (dv (loc-read sz loc)) (r (wrap sz (,op dv s))))
           (loc-write sz loc r)
           (,ccr sz s dv r))))))

(def-addsub + ccr-add (addb.ea.d addw.ea.d addl.ea.d) (addb.d.ea addw.d.ea addl.d.ea))
(def-addsub - ccr-sub (subb.ea.d subw.ea.d subl.ea.d) (subb.d.ea subw.d.ea subl.d.ea))

;; ADDA/SUBA: a word source sign-extended, the whole An, no codes
(defm68k* (addaw.ea.a addal.ea.a)
  (:doc "ADDA <ea>,An")
  (with-ea (loc ea (ash sz -3))
    (set-reg a ax (wrap 32 (+ (reg a ax) (sext sz (loc-read sz loc)))))))
(defm68k* (subaw.ea.a subal.ea.a)
  (:doc "SUBA <ea>,An")
  (with-ea (loc ea (ash sz -3))
    (set-reg a ax (wrap 32 (- (reg a ax) (sext sz (loc-read sz loc)))))))

;; ADDI/SUBI #<data>,<ea>: the immediate first, then the operand
(defm68k* (addib.i.ea addiw.i.ea addil.i.ea)
  (:doc "ADDI #<data>,<ea>")
  (let ((s (if (= sz 32) (next-long) (wrap sz (next-word)))))
    (with-ea (loc ea (ash sz -3))
      (let* ((dv (loc-read sz loc)) (r (wrap sz (+ dv s))))
        (loc-write sz loc r)
        (ccr-add sz s dv r)))))
(defm68k* (subib.i.ea subiw.i.ea subil.i.ea)
  (:doc "SUBI #<data>,<ea>")
  (let ((s (if (= sz 32) (next-long) (wrap sz (next-word)))))
    (with-ea (loc ea (ash sz -3))
      (let* ((dv (loc-read sz loc)) (r (wrap sz (- dv s))))
        (loc-write sz loc r)
        (ccr-sub sz s dv r)))))

;; ADDQ/SUBQ #1-8: to An the whole register and no codes [M68000PM] "ADDQ"
(defmacro quick-data () `(if (= q 0) 8 q))
(defm68k* (addqb.i.ea addqw.i.ea addql.i.ea)
  (:doc "ADDQ #<data>,<ea>")
  (with-ea (loc ea (ash sz -3))
    (if (= (loc-kind loc) 1)
        (set-reg a (wrap 3 loc) (wrap 32 (+ (reg a (wrap 3 loc)) (quick-data))))
        (let* ((s (quick-data)) (dv (loc-read sz loc)) (r (wrap sz (+ dv s))))
          (loc-write sz loc r)
          (ccr-add sz s dv r)))))
(defm68k* (subqb.i.ea subqw.i.ea subql.i.ea)
  (:doc "SUBQ #<data>,<ea>")
  (with-ea (loc ea (ash sz -3))
    (if (= (loc-kind loc) 1)
        (set-reg a (wrap 3 loc) (wrap 32 (- (reg a (wrap 3 loc)) (quick-data))))
        (let* ((s (quick-data)) (dv (loc-read sz loc)) (r (wrap sz (- dv s))))
          (loc-write sz loc r)
          (ccr-sub sz s dv r)))))

;; ADDX/SUBX: Dy,Dx and -(Ay),-(Ax) (the source first) [M68000PM] "ADDX"
(defmacro def-x (op ccr names-dd names-pd)
  `(progn
     (defm68k* ,names-dd
       (:doc ,(format nil "~AX Dy,Dx" op))
       (let* ((s (wrap sz (reg d dy))) (dv (wrap sz (reg d dx)))
              (r (wrap sz (,op dv s (reg-field sr x)))))
         (set-dn sz dx r)
         (,ccr sz s dv r)))
     (defm68k* ,names-pd
       (:doc ,(format nil "~AX -(Ay),-(Ax)" op))
       (with-ea (ls (logior #o40 ay) (ash sz -3))
         (let ((s (loc-read sz ls)))
           (with-ea (ld (logior #o40 ax) (ash sz -3))
             (let* ((dv (loc-read sz ld)) (r (wrap sz (,op dv s (reg-field sr x)))))
               (loc-write sz ld r)
               (,ccr sz s dv r))))))))

(def-x + ccr-addx (addxb.d.d addxw.d.d addxl.d.d) (addxb.pd.pd addxw.pd.pd addxl.pd.pd))
(def-x - ccr-subx (subxb.d.d subxw.d.d subxl.d.d) (subxb.pd.pd subxw.pd.pd subxl.pd.pd))

;;; ---- CMP ----------------------------------------------------------------------

(defm68k* (cmpb.ea.d cmpw.ea.d cmpl.ea.d)
  (:doc "CMP <ea>,Dn")
  (with-ea (loc ea (ash sz -3))
    (ccr-cmp sz (loc-read sz loc) (wrap sz (reg d dx)))))
(defm68k* (cmpaw.ea.a cmpal.ea.a)
  (:doc "CMPA <ea>,An: the source sign-extended, a 32-bit compare")
  (with-ea (loc ea (ash sz -3))
    (ccr-cmp 32 (wrap 32 (sext sz (loc-read sz loc))) (reg a ax))))
(defm68k* (cmpib.i.ea cmpiw.i.ea cmpil.i.ea)
  (:doc "CMPI #<data>,<ea>")
  (let ((s (if (= sz 32) (next-long) (wrap sz (next-word)))))
    (with-ea (loc ea (ash sz -3))
      (ccr-cmp sz s (loc-read sz loc)))))
(defm68k* (cmpmb.pi.pi cmpmw.pi.pi cmpml.pi.pi)
  (:doc "CMPM (Ay)+,(Ax)+")
  (with-ea (ls (logior #o30 ay) (ash sz -3))
    (let ((s (loc-read sz ls)))
      (with-ea (ld (logior #o30 ax) (ash sz -3))
        (ccr-cmp sz s (loc-read sz ld))))))

;;; ---- NEG NEGX CLR NOT TST EXT SWAP --------------------------------------------

(defm68k* (negb.ea negw.ea negl.ea)
  (:doc "NEG <ea>: 0 - <ea>")
  (with-ea (loc ea (ash sz -3))
    (let* ((dv (loc-read sz loc)) (r (wrap sz (- dv))))
      (loc-write sz loc r)
      (ccr-sub sz dv 0 r))))
(defm68k* (negxb.ea negxw.ea negxl.ea)
  (:doc "NEGX <ea>: 0 - <ea> - X")
  (with-ea (loc ea (ash sz -3))
    (let* ((dv (loc-read sz loc)) (r (wrap sz (- 0 dv (reg-field sr x)))))
      (loc-write sz loc r)
      (ccr-subx sz dv 0 r))))
(defm68k* (clrb.ea clrw.ea clrl.ea)
  (:doc "CLR <ea>")
  (with-ea (loc ea (ash sz -3))
    (loc-write sz loc 0)
    (set-reg-fields sr n 0 z 1 v 0 c 0)))
(defm68k* (notb.ea notw.ea notl.ea)
  (:doc "NOT <ea>")
  (with-ea (loc ea (ash sz -3))
    (let ((r (wrap sz (lognot (loc-read sz loc)))))
      (loc-write sz loc r)
      (ccr-logic sz r))))
(defm68k* (tstb.ea tstw.ea tstl.ea)
  (:doc "TST <ea>")
  (with-ea (loc ea (ash sz -3))
    (ccr-logic sz (loc-read sz loc))))
(defm68k extw.d
  (:doc "EXT.W Dn: byte to word")
  (let ((r (wrap 16 (sext 8 (reg d dy))))) (set-dn 16 dy r) (ccr-logic 16 r)))
(defm68k extl.d
  (:doc "EXT.L Dn: word to long")
  (let ((r (wrap 32 (sext 16 (reg d dy))))) (set-dn 32 dy r) (ccr-logic 32 r)))
(defm68k extbl.d
  (:doc "EXTB.L Dn: byte to long")
  (let ((r (wrap 32 (sext 8 (reg d dy))))) (set-dn 32 dy r) (ccr-logic 32 r)))
(defm68k swap.d
  (:doc "SWAP Dn: the halves exchanged")
  (let ((r (rotl 32 (reg d dy) 16))) (set-dn 32 dy r) (ccr-logic 32 r)))

;;; ---- AND OR EOR, to CCR and SR ---------------------------------------------------

(defmacro def-logic (op names-ea-d names-d-ea names-imm)
  `(progn
     ,@(when names-ea-d
         `((defm68k* ,names-ea-d
             (:doc ,(format nil "~A <ea>,Dn" op))
             (with-ea (loc ea (ash sz -3))
               (let ((r (wrap sz (,op (reg d dx) (loc-read sz loc)))))
                 (set-dn sz dx r)
                 (ccr-logic sz r))))))
     (defm68k* ,names-d-ea
       (:doc ,(format nil "~A Dn,<ea>" op))
       (with-ea (loc ea (ash sz -3))
         (let ((r (wrap sz (,op (reg d dx) (loc-read sz loc)))))
           (loc-write sz loc r)
           (ccr-logic sz r))))
     (defm68k* ,names-imm
       (:doc ,(format nil "~AI #<data>,<ea>" op))
       (let ((s (if (= sz 32) (next-long) (wrap sz (next-word)))))
         (with-ea (loc ea (ash sz -3))
           (let ((r (wrap sz (,op s (loc-read sz loc)))))
             (loc-write sz loc r)
             (ccr-logic sz r)))))))

(def-logic logand (andb.ea.d andw.ea.d andl.ea.d) (andb.d.ea andw.d.ea andl.d.ea) (andib.i.ea andiw.i.ea andil.i.ea))
(def-logic logior (orb.ea.d orw.ea.d orl.ea.d) (orb.d.ea orw.d.ea orl.d.ea) (orib.i.ea oriw.i.ea oril.i.ea))
(def-logic logxor nil (eorb.d.ea eorw.d.ea eorl.d.ea) (eorib.i.ea eoriw.i.ea eoril.i.ea))

;; to CCR: the immediate's low byte with the CCR's five bits [M68000PM] "ANDI to CCR";
;; to SR: privileged, the whole word (exc.lisp's SET-SR selects the stack)
(defmacro def-logic-sr (op ccr sr)
  `(progn
     (defm68k ,ccr
       (:doc ,(format nil "~AI #<data>,CCR" op))
       (let ((s (wrap 8 (next-word))))
         (set-reg sr (logior (logand (reg sr) #xFF00) (logand (,op (reg sr) s) #x1F)))))
     (defm68k ,sr
       (:doc ,(format nil "~AI #<data>,SR (privileged)" op))
       (supervisor-only
         (let ((s (next-word)))
           (mcall set-sr (wrap 16 (,op (reg sr) s))))))))

(def-logic-sr logand andib.i.ccr andiw.i.sr)
(def-logic-sr logior orib.i.ccr oriw.i.sr)
(def-logic-sr logxor eorib.i.ccr eoriw.i.sr)

;;; ---- MULU MULS DIVU DIVS (word) --------------------------------------------------

(defm68k muluw.ea.d
  (:doc "MULU.W <ea>,Dn: 16 x 16 -> 32 unsigned")
  (with-ea (loc ea 2)
    (let ((r (wrap 32 (* (wrap 16 (reg d dx)) (loc-read 16 loc)))))
      (set-dn 32 dx r)
      (ccr-logic 32 r))))
(defm68k mulsw.ea.d
  (:doc "MULS.W <ea>,Dn: 16 x 16 -> 32 signed")
  (with-ea (loc ea 2)
    (let ((r (wrap 32 (* (sext 16 (reg d dx)) (sext 16 (loc-read 16 loc))))))
      (set-dn 32 dx r)
      (ccr-logic 32 r))))

;; a division by zero: C cleared, N Z V undefined, then the trap
(defmacro zero-divide ()
  `(progn (set-reg-fields sr n (undefined 1) z (undefined 1) v (undefined 1) c 0)
          (raise :divide-error)))

(defm68k divuw.ea.d
  (:doc "DIVU.W <ea>,Dn: 32 / 16 -> remainder:quotient, unsigned")
  (with-ea (loc ea 2)
    (let ((s (loc-read 16 loc)) (dv (reg d dx)))
      (if (= s 0)
          (zero-divide)
          (let ((q (floor dv s)) (r (mod dv s)))
            (if (> q #xFFFF)
                ;; overflow: the operand unchanged, N Z undefined
                (set-reg-fields sr n (undefined 1) z (undefined 1) v 1 c 0)
                (progn (set-dn 32 dx (logior (ash r 16) q))
                       (set-reg-fields sr n (msb 16 q) z (b2i (= q 0)) v 0 c 0))))))))
(defm68k divsw.ea.d
  (:doc "DIVS.W <ea>,Dn: 32 / 16, signed; the remainder has the dividend's sign")
  (with-ea (loc ea 2)
    (let ((s (sext 16 (loc-read 16 loc))) (dv (sext 32 (reg d dx))))
      (if (= s 0)
          (zero-divide)
          (let ((q (truncate dv s)) (r (rem dv s)))
            (if (or (> q 32767) (< q -32768))
                (set-reg-fields sr n (undefined 1) z (undefined 1) v 1 c 0)
                (progn (set-dn 32 dx (logior (ash (wrap 16 r) 16) (wrap 16 q)))
                       (set-reg-fields sr n (b2i (< q 0)) z (b2i (= q 0)) v 0 c 0))))))))

;;; ---- MULU.L MULS.L DIVU.L DIVS.L (68020, CPU32) -----------------------------------
;;;
;;; The second word: 0 Dl s z 0000000 Dh (s signed, z a 64-bit product or
;;; dividend Dh:Dl) [M68000PM] "MULS", "DIVS". binutils' entries fix z, so
;;; each form is its own instruction; the sign is the mnemonic's. The
;;; 68060 traps the 64-bit forms (unimplemented integer, vector 61).

(defmacro def-mull (name signed wide)
  `(defm68k ,name
     (:doc ,(format nil "MUL~A.L <ea>,~A" (if signed "S" "U") (if wide "Dh:Dl" "Dl")))
     (with-ea (loc ea 4)
       ,(if (and wide t)
            `(feature-case
               (:unimp-int (raise :unimplemented-int))
               (t (mull-body ,signed ,wide)))
            `(mull-body ,signed ,wide)))))

(defmacro mull-body (signed wide)
  (let ((x (if signed '(sext 32 (reg d d1)) '(reg d d1)))
        (y (if signed '(sext 32 (loc-read 32 loc)) '(loc-read 32 loc))))
    `(let* ((p (* ,x ,y)) (lo (wrap 32 p)))
       ,(if wide
            `(let ((hi (wrap 32 (ash p -32))))
               (set-dn 32 d3 hi)
               (set-dn 32 d1 lo)
               (set-reg-fields sr n (bit-at hi 31) z (b2i (and (= hi 0) (= lo 0))) v 0 c 0))
            `(progn
               (set-dn 32 d1 lo)
               (set-reg-fields sr n (bit-at lo 31) z (b2i (= lo 0))
                               v (b2i (/= p ,(if signed '(sext 32 lo) 'lo))) c 0))))))

(def-mull mulul.ea.d nil nil)
(def-mull mulul.ea.d.d nil t)
(def-mull mulsl.ea.d t nil)
(def-mull mulsl.ea.d.d t t)

;; DIVU.L/DIVS.L: Dq the quotient, Dr the remainder; the 32-bit dividend
;; form with Dr = Dq gives no remainder (binutils' "DD" entries fix none,
;; the second word's Dr field says it). An overflow sets V and leaves both.
(defmacro divl-body (signed wide)
  `(let ((s ,(if signed '(sext 32 (loc-read 32 loc)) '(loc-read 32 loc)))
         (dv ,(if wide
                  (if signed '(sext 64 (logior (ash (reg d d3) 32) (reg d d1))) '(logior (ash (reg d d3) 32) (reg d d1)))
                  (if signed '(sext 32 (reg d d1)) '(reg d d1)))))
     (if (= s 0)
         (zero-divide)
         (let ((q (truncate dv s)) (r (rem dv s)))
           (if ,(if signed '(or (> q #x7FFFFFFF) (< q (- #x80000000))) '(> q #xFFFFFFFF))
               (set-reg-fields sr n (undefined 1) z (undefined 1) v 1 c 0)
               (progn
                 (set-dn 32 d3 (wrap 32 r))     ; Dr first: Dq wins when they are the same
                 (set-dn 32 d1 (wrap 32 q))
                 (set-reg-fields sr n (bit-at (wrap 32 q) 31) z (b2i (= q 0)) v 0 c 0)))))))

(defmacro def-divl (name signed wide)
  `(defm68k ,name
     (:doc ,(format nil "DIV~A.L <ea>,~A" (if signed "S" "U") (if wide "Dr:Dq (64/32)" "Dr:Dq (32/32)")))
     (with-ea (loc ea 4)
       ,(if wide
            `(feature-case (:unimp-int (raise :unimplemented-int)) (t (divl-body ,signed ,wide)))
            `(divl-body ,signed ,wide)))))

(def-divl divul.ea.d nil nil)
(def-divl divul.ea.d.d nil t)
(def-divl divsl.ea.d t nil)
(def-divl divsl.ea.d.d t t)

;;; ---- CHK CHK2 CMP2 --------------------------------------------------------------

;; CHK <ea>,Dn: Dn < 0 traps with N set, Dn > the bound with N clear
(defm68k* (chkw.ea.d chkl.ea.d)
  (:doc "CHK <ea>,Dn: the bounds 0 .. <ea>, signed")
  (with-ea (loc ea (ash sz -3))
    (let ((b (sext sz (loc-read sz loc))) (x (sext sz (reg d dx))))
      (cond ((< x 0)
             (set-reg-fields sr n 1 z (undefined 1) v (undefined 1) c (undefined 1))
             (raise :bound))
            ((> x b)
             (set-reg-fields sr n 0 z (undefined 1) v (undefined 1) c (undefined 1))
             (raise :bound))
            (t (set-reg-fields sr n (undefined 1) z (undefined 1) v (undefined 1) c (undefined 1)))))))

;; CHK2/CMP2 <ea>,Rn: the bounds pair at <ea> (lower, then upper); a data
;; register compared at the size, an address register as 32 bits with the
;; bounds sign-extended. Z: Rn is a bound; C: out of bounds, the range
;; read as unsigned (lower <= Rn <= upper modulo 2^n: one test for signed
;; and unsigned bounds) [M68000PM] "CHK2". Bit 11 of the second word: CHK2.
(defmacro chk2-body (sz trap)
  `(feature-case
     (:unimp-int (raise :unimplemented-int))
     (t
      (with-ea (loc ea ,(ash sz -3))
        (let* ((lo-b (rd ,sz (loc-val loc))) (hi-b (rd ,sz (wrap 32 (+ (loc-val loc) ,(ash sz -3)))))
               (areg (= (bit-at r1 3) 1))
               (lo (if areg (wrap 32 (sext ,sz lo-b)) lo-b))
               (hi (if areg (wrap 32 (sext ,sz hi-b)) hi-b))
               (x (if areg (reg a (wrap 3 r1)) (wrap ,sz (reg d (wrap 3 r1)))))
               (mask (if areg #xFFFFFFFF ,(1- (ash 1 sz))))
               (out (> (logand (- x lo) mask) (logand (- hi lo) mask))))
          (set-reg-fields sr n (undefined 1) z (b2i (or (= x lo) (= x hi))) v (undefined 1) c (b2i out))
          ,@(when trap `((when out (raise :bound)))))))))

(defm68k* (chk2b.ea.r chk2w.ea.r chk2l.ea.r) (:doc "CHK2 <ea>,Rn") (chk2-body sz t))
(defm68k* (cmp2b.ea.r cmp2w.ea.r cmp2l.ea.r) (:doc "CMP2 <ea>,Rn") (chk2-body sz nil))
