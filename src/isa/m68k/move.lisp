;;;; move.lisp - the 680x0 data movement: MOVE MOVEA MOVEQ MOVEM MOVEP LEA PEA EXG LINK UNLK, CCR/SR/USP moves.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] chapter 4 and 6 (the privileged moves). MOVE computes its
;;;; source, then its destination (the destination's extension words follow
;;;; the source's) [M68000PM] "MOVE". MOVEM's register list is the first
;;;; extension word, before the address's. The 68000's own bus artifacts
;;;; (MOVEM's extra read after a memory-to-register transfer, CLR's read)
;;;; are bus cycles, not results, and are not described.

(in-package :isa.m68k)

(defm68k* (moveb.ea.ea movew.ea.ea movel.ea.ea)
  (:doc "MOVE <ea>,<ea>")
  (with-ea (ls ea (ash sz -3))
    (let ((v (loc-read sz ls)))
      (with-ea (ld dest-ea (ash sz -3))
        (loc-write sz ld v)
        (ccr-logic sz v)))))

(defm68k* (moveaw.ea.a moveal.ea.a)
  (:doc "MOVEA <ea>,An: a word sign-extended, no codes")
  (with-ea (ls ea (ash sz -3))
    (set-reg a ax (wrap 32 (sext sz (loc-read sz ls))))))

(defm68k moveq.i.d
  (:doc "MOVEQ #<data>,Dn: the byte sign-extended to 32 bits")
  (let ((v (wrap 32 (sext 8 my))))
    (set-reg d dx v)
    (ccr-logic 32 v)))

(defm68k lea.ea.a
  (:doc "LEA <ea>,An")
  (with-ea (loc ea 4)
    (set-reg a ax (ea-address loc))))

(defm68k pea.ea
  (:doc "PEA <ea>")
  (with-ea (loc ea 4)
    (push32 (ea-address loc))))

(defm68k exg.d.d (:doc "EXG Dx,Dy")
  (let ((x (reg d dx))) (set-reg d dx (reg d dy)) (set-reg d dy x)))
(defm68k exg.a.a (:doc "EXG Ax,Ay")
  (let ((x (reg a ax))) (set-reg a ax (reg a ay)) (set-reg a ay x)))
(defm68k exg.d.a (:doc "EXG Dx,Ay")
  (let ((x (reg d dx))) (set-reg d dx (reg a ay)) (set-reg a ay x)))

(defm68k* (linkw.a.i linkl.a.i)
  (:doc "LINK An,#<displacement>: push An, An <- SP, SP <- SP + displacement")
  (let ((disp (if (= sz 32) (next-long) (wrap 32 (sext 16 (next-word))))))
    (push32 (reg a ay))
    (set-reg a ay (reg a 7))
    (set-reg a 7 (wrap 32 (+ (reg a 7) disp)))))

(defm68k unlk.a
  (:doc "UNLK An: SP <- An, An <- (SP)+")
  (let* ((fp (reg a ay)) (v (rd 32 fp)))
    (set-reg a 7 (wrap 32 (+ fp 4)))
    (set-reg a ay v)))

;;; ---- MOVEM ------------------------------------------------------------------------
;;;
;;; The list: bit i is D0-D7, A0-A7 (i = 0 .. 15), reversed for -(An) (bit
;;; 0 A7). To -(An), the registers go from A7 down to D0 at decreasing
;;; addresses; An itself, when listed, is stored as it was (68000, 68010,
;;; CPU32) or decremented by the operand size (68020 and later)
;;; [M68000PM] "MOVEM" *(unverified for the CPU32 and the 68060)*. From
;;; memory, a word is sign-extended into the whole register; with (An)+ the
;;; final address replaces a value loaded into An.

(defmacro movem-reg (i) `(if (< ,i 8) (reg d ,i) (reg a (- ,i 8))))
(defmacro set-movem-reg (i v) `(if (< ,i 8) (set-reg d ,i ,v) (set-reg a (- ,i 8) ,v)))

(defm68k* (movemw.list.ea moveml.list.ea)
  (:doc "MOVEM <list>,<ea>: a control mode")
  (let ((list (next-word)))
    (with-ea (loc ea 4)
      (let ((at (ea-address loc)))
        (dotimes (i 16)
          (when (= (bit-at list i) 1)
            (wr sz at (wrap sz (movem-reg i)))
            (setq at (wrap 32 (+ at (ash sz -3))))))))))

(defm68k* (movemw.list.pd moveml.list.pd)
  (:doc "MOVEM <list>,-(An)")
  (let* ((list (next-word)) (start (reg a ay)) (at start)
         (self (wrap 32 (model-case ((:m68000 :m68008 :m68010 :cpu32 :scc68070) start)
                                     (t (- start (ash sz -3)))))))
    (dotimes (k 16)
      (when (= (bit-at list k) 1)
        (let ((i (- 15 k)))
          (setq at (wrap 32 (- at (ash sz -3))))
          (wr sz at (wrap sz (if (= i (+ 8 ay)) self (movem-reg i)))))))
    (set-reg a ay at)))

(defm68k* (movemw.ea.list moveml.ea.list)
  (:doc "MOVEM <ea>,<list>: a control mode or (An)+")
  (let ((list (next-word)) (post (= (bit-field ea 3 3) 3)))
    (let ((at (if post
                  (reg a (bit-field ea 0 3))
                  (with-ea (loc ea 4) (ea-address loc)))))
      (dotimes (i 16)
        (when (= (bit-at list i) 1)
          (set-movem-reg i (wrap 32 (sext sz (rd sz at))))
          (setq at (wrap 32 (+ at (ash sz -3))))))
      (when post (set-reg a (bit-field ea 0 3) at)))))

;;; ---- MOVEP: alternate bytes, the high one first [M68000PM] "MOVEP" ----------

(defm68k* (movepw.di.d movepl.di.d)
  (:doc "MOVEP (d16,Ay),Dx")
  (feature-case
    (:unimp-int (raise :unimplemented-int))
    (t (let ((at (wrap 32 (+ (reg a ay) (sext 16 (next-word))))) (v 0))
         (dotimes (k (ash sz -3))
           (setq v (logior (ash v 8) (rd 8 (wrap 32 (+ at (* 2 k)))))))
         (set-dn sz dx v)))))

(defm68k* (movepw.d.di movepl.d.di)
  (:doc "MOVEP Dx,(d16,Ay)")
  (feature-case
    (:unimp-int (raise :unimplemented-int))
    (t (let ((at (wrap 32 (+ (reg a ay) (sext 16 (next-word))))) (v (wrap sz (reg d dx))))
         (dotimes (k (ash sz -3))
           (wr 8 (wrap 32 (+ at (* 2 k))) (bit-field v (- sz 8 (* 8 k)) 8)))))))

;;; ---- CCR, SR, USP ------------------------------------------------------------------

(defm68k movew.ea.ccr
  (:doc "MOVE <ea>,CCR: the word's low byte")
  (with-ea (loc ea 2)
    (set-reg sr (logior (logand (reg sr) #xFF00) (logand (loc-read 16 loc) #x1F)))))

(defm68k movew.ccr.ea
  (:doc "MOVE CCR,<ea> (68010 and later): the CCR zero-extended to a word")
  (with-ea (loc ea 2)
    (loc-write 16 loc (logand (reg sr) #x1F))))

(defm68k movew.ea.sr
  (:doc "MOVE <ea>,SR (privileged)")
  (supervisor-only
    (with-ea (loc ea 2)
      (mcall set-sr (loc-read 16 loc)))))

;; MOVE from SR: any mode on the 68000, the 68008 and the SCC68070,
;; privileged from the 68010 on [M68000PM] "MOVE from SR"
(defm68k movew.sr.ea
  (:doc "MOVE SR,<ea>")
  (if (or (= (model-value :level) 0) (supervisor-p))
      (with-ea (loc ea 2)
        (loc-write 16 loc (reg sr)))
      (raise :privileged)))

(defm68k movel.a.usp
  (:doc "MOVE An,USP (privileged)")
  (supervisor-only (set-reg usp (reg a ay))))

(defm68k movel.usp.a
  (:doc "MOVE USP,An (privileged)")
  (supervisor-only (set-reg a ay (reg usp))))
