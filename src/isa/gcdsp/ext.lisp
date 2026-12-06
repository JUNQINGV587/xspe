;;;; ext.lisp - the DSP's extended opcodes: loads, stores and address steps beside an arithmetic opcode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GCDSPUM] 4.9: an opcode whose first nybble is 3 or more carries an
;;;; extended opcode in its low 8 bits (7 for the first nybble 3, read with
;;;; a 0 above them). The two run in parallel and see the same registers:
;;;; here the extended opcode runs first and leaves its register writes
;;;; pending (XSET, at most four), the main opcode runs, then the pending
;;;; writes are made (GCDSP-EXT-APPLY). A store of the extended opcode is
;;;; made when it runs: no opcode that takes one reads memory. Where both
;;;; write one register the manual gives the two values or'd: the main
;;;; opcode can only share an accumulator word with 'L and 'LN, and the
;;;; words it wrote are marked in wmask (regs.lisp, MARK-ACC).
;;;;
;;;; The steps of the address registers are regs.lisp's. The two loads of
;;;; 'LD, 'LDN, 'LDM, 'LDNM and the 'LDAX ones read $arS's word twice when
;;;; $arS and $ar3 are in the same 1024-word area ([DOLPHINDSP]
;;;; DSPIntExtOps.cpp, IsSameMemArea, "tested on Wii").

(in-package :isa.gcdsp)

;; run the extended opcode EXT (the field of the main opcode's low bits), its writes pending
(defmacro ext-begin (ext)
  `(progn (setf (gcdsp-xn cpu) 0) (set-reg wmask 0) (gcdspx-execute cpu ,ext) (exit-if-refused)))

;; a pending write of register N
(defmacro xset (n v)
  (let ((k (gensym "K")))
    `(let ((,k (gcdsp-xn cpu)))
       (setf (aref (gcdsp-xr cpu) ,k) ,n (aref (gcdsp-xv cpu) ,k) (wrap 16 ,v) (gcdsp-xn cpu) (+ ,k 1)))))

(defun gcdsp-ext-apply (cpu)
  "make an extended opcode's pending writes, or'd with what the main opcode wrote to the same word"
  (declare (type gcdsp cpu))
  (with-isa (gcdsp)
    (dotimes (k (gcdsp-xn cpu))
      (let* ((n (aref (gcdsp-xr cpu) k)) (v (aref (gcdsp-xv cpu) k))
             ;; the wmask bit of an accumulator word: 16 17 (h), 30 31 (m), 28 29 (l)
             (bit (case n (16 1) (17 8) (30 2) (31 16) (28 4) (29 32) (t 0))))
        (gcdsp-wr-reg cpu n (if (/= (logand (reg wmask) bit) 0)
                            (logior v (case n
                                        ((16 17) (wrap 16 (sext 8 (acc-h (- n 16)))))
                                        ((30 31) (acc-m (- n 30)))
                                        (t (acc-l (- n 28)))))
                            v))))
    (setf (gcdsp-xn cpu) 0)
    nil))

;; a load into register N of an extended opcode: in 40-bit mode a load of $acX.m sets $acX.h to
;; its sign and clears $acX.l ([GCDSPUM] 2.2.4; [DOLPHINDSP] l, ln)
(defmacro xload (n v)
  (let ((r (gensym "N")) (w (gensym "V")))
    `(let ((,r ,n) (,w (wrap 16 ,v)))
       (if (and (>= ,r 30) (= (reg-field sr sxm) 1))
           (progn (xset (- ,r 14) (if (= (bit-at ,w 15) 1) #xFFFF 0)) (xset ,r ,w) (xset (- ,r 2) 0))
           (xset ,r ,w)))))

;;; ---- address steps -------------------------------------------------------------------

(defgcdspx nop nil)
(defgcdspx dr (xset r (ar-dec cpu r)))
(defgcdspx ir (xset r (ar-inc cpu r)))
(defgcdspx nr (xset r (ar-add cpu r (reg ix r))))

;;; ---- moves and stores ----------------------------------------------------------------

;; 'MV $(0x18+D), $(0x1c+S)
(defgcdspx mv (xset (+ #x18 d) (rd-reg (+ #x1C s))))

;; 'S and 'SN: MEM[$arD] <- $(0x1c+S), $arD stepped
(defgcdspx s (set-dmem (reg ar d) (rd-reg (+ #x1C s))) (xset d (ar-inc cpu d)))
(defgcdspx sn (set-dmem (reg ar d) (rd-reg (+ #x1C s))) (xset d (ar-add cpu d (reg ix d))))

;;; ---- loads ---------------------------------------------------------------------------

;; 'L and 'LN: $(0x18+D) <- MEM[$arS], $arS stepped
(defgcdspx l (xload (+ #x18 d) (dmem (reg ar s))) (xset s (ar-inc cpu s)))
(defgcdspx ln (xload (+ #x18 d) (dmem (reg ar s))) (xset s (ar-add cpu s (reg ix s))))

;; 'LS (and N, M, NM): MEM[$ar3] <- $acS.m, $(0x18+D) <- MEM[$ar0]; 'SL (and N, M, NM): MEM[$ar0] <-
;; $acS.m, $(0x18+D) <- MEM[$ar3]. N steps $ar0 by $ix0, M $ar3 by $ix3, else by 1.
(defmacro ls-op (store load n m)
  `(progn (set-dmem (reg ar ,store) (rd-reg (+ 30 s)))
          (xset (+ #x18 d) (dmem (reg ar ,load)))
          (xset 3 ,(if m `(ar-add cpu 3 (reg ix 3)) `(ar-inc cpu 3)))
          (xset 0 ,(if n `(ar-add cpu 0 (reg ix 0)) `(ar-inc cpu 0)))))
(defgcdspx ls (ls-op 3 0 nil nil))
(defgcdspx lsn (ls-op 3 0 t nil))
(defgcdspx lsm (ls-op 3 0 nil t))
(defgcdspx lsnm (ls-op 3 0 t t))
(defgcdspx sl (ls-op 0 3 nil nil))
(defgcdspx sln (ls-op 0 3 t nil))
(defgcdspx slm (ls-op 0 3 nil t))
(defgcdspx slnm (ls-op 0 3 t t))

;; the second load's address: $ar3, or $arS when both are in one 1024-word area (header)
(defmacro ld-second (s) `(if (= (ash (reg ar ,s) -10) (ash (reg ar 3) -10)) (reg ar ,s) (reg ar 3)))

;; 'LD (and N, M, NM): $ax0.D <- MEM[$arS], $ax1.R <- MEM[$ar3]; N steps $arS by $ixS, M $ar3 by $ix3
(defmacro ld-op (n m)
  `(progn (xset (+ #x18 (* 2 d)) (dmem (reg ar s)))
          (xset (+ #x19 (* 2 r)) (dmem (ld-second s)))
          (xset s ,(if n `(ar-add cpu s (reg ix s)) `(ar-inc cpu s)))
          (xset 3 ,(if m `(ar-add cpu 3 (reg ix 3)) `(ar-inc cpu 3)))))
(defgcdspx ld (ld-op nil nil))
(defgcdspx ldn (ld-op t nil))
(defgcdspx ldm (ld-op nil t))
(defgcdspx ldnm (ld-op t t))

;; 'LDAX (and N, M, NM): $axR.h <- MEM[$arS], $axR.l <- MEM[$ar3] (S: ar0 or ar1)
(defmacro ldax-op (n m)
  `(progn (xset (+ 26 r) (dmem (reg ar s)))
          (xset (+ 24 r) (dmem (ld-second s)))
          (xset s ,(if n `(ar-add cpu s (reg ix s)) `(ar-inc cpu s)))
          (xset 3 ,(if m `(ar-add cpu 3 (reg ix 3)) `(ar-inc cpu 3)))))
(defgcdspx ldax (ldax-op nil nil))
(defgcdspx ldaxn (ldax-op t nil))
(defgcdspx ldaxm (ldax-op nil t))
(defgcdspx ldaxnm (ldax-op t t))
