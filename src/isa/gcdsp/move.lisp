;;;; move.lisp - the DSP's loads, stores, register moves, address register steps and status bits.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GCDSPUM] 4.8. A register named by number is read and written as a move
;;;; reads and writes it (regs.lisp: a stack popped or pushed, $acX.m
;;;; saturated in 40-bit mode); a load into $acX.m sets the whole
;;;; accumulator in 40-bit mode (2.2.4). LRS, SRS and SRSH address config's
;;;; page: config << 8 | M; SI the address M sign-extended (#xFFxx for the
;;;; hardware registers) ([DOLPHINDSP] DSPIntLoadStore.cpp). An address
;;;; register steps as regs.lisp's AR-INC, AR-DEC, AR-ADD, AR-SUB say.

(in-package :isa.gcdsp)

;;; ---- loads ---------------------------------------------------------------------------

(defgcdsp lr (wr-reg-load d (dmem m)))
(defgcdsp lri (wr-reg-load d i))
(defgcdsp lris (wr-reg-load (+ #x18 d) (sext 8 i)))
(defgcdsp lrs (wr-reg-load (+ #x18 d) (dmem (logior (ash (reg cr) 8) m))))
(defgcdsp mrr (wr-reg-load d (rd-reg s)))

;; LRR and its steps: $D <- MEM[$arS], then $arS stepped (the load first, as $D may be $arS)
(defmacro lrr-step (step)
  (let ((v (gensym "V")))
    `(let ((,v (dmem (rd-reg s))))
       (wr-reg-load d ,v)
       ,@(when step `((set-reg ar s ,step))))))
(defgcdsp lrr (lrr-step nil))
(defgcdsp lrrd (lrr-step (ar-dec cpu s)))
(defgcdsp lrri (lrr-step (ar-inc cpu s)))
(defgcdsp lrrn (lrr-step (ar-add cpu s (reg ix s))))

;; ILRR and its steps: $acD.m <- IMEM[$arS]
(defmacro ilrr-step (step)
  `(progn (wr-reg-load (+ 30 d) (imem (reg ar s)))
          ,@(when step `((set-reg ar s ,step)))))
(defgcdsp ilrr (ilrr-step nil))
(defgcdsp ilrrd (ilrr-step (ar-dec cpu s)))
(defgcdsp ilrri (ilrr-step (ar-inc cpu s)))
(defgcdsp ilrrn (ilrr-step (ar-add cpu s (reg ix s))))

;;; ---- stores --------------------------------------------------------------------------

(defgcdsp sr (set-dmem m (rd-reg s)))
(defgcdsp si (set-dmem (sext 8 m) i))
(defgcdsp srs (set-dmem (logior (ash (reg cr) 8) m) (rd-reg (+ #x1C s))))
(defgcdsp srsh (set-dmem (logior (ash (reg cr) 8) m) (rd-reg (+ 16 s))))

;; SRR and its steps: MEM[$arD] <- $S, then $arD stepped
(defmacro srr-step (step)
  `(progn (set-dmem (reg ar d) (rd-reg s))
          ,@(when step `((set-reg ar d ,step)))))
(defgcdsp srr (srr-step nil))
(defgcdsp srrd (srr-step (ar-dec cpu d)))
(defgcdsp srri (srr-step (ar-inc cpu d)))
(defgcdsp srrn (srr-step (ar-add cpu d (reg ix d))))

;;; ---- address registers ---------------------------------------------------------------

(defgcdsp dar (set-reg ar d (ar-dec cpu d)))
(defgcdsp iar (set-reg ar d (ar-inc cpu d)))
(defgcdsp addarn (set-reg ar d (ar-add cpu d (reg ix s))))
(defgcdsp subarn (set-reg ar d (ar-sub cpu d (reg ix d))))

;;; ---- status bits ---------------------------------------------------------------------
;;;
;;; SBSET and SBCLR set and clear sr bit I + 6; the others one mode bit
;;; [GCDSPUM] 2.5 ([DOLPHINDSP] DSPIntMisc.cpp, sbclr, sbset, srbith).

(defgcdsp sbclr (set-reg sr (logand (reg sr) (lognot (ash 1 (+ i 6))))))
(defgcdsp sbset (set-reg sr (logior (reg sr) (ash 1 (+ i 6)))))
(defgcdsp m2 (set-reg-field sr am 0))
(defgcdsp m0 (set-reg-field sr am 1))
(defgcdsp clr15 (set-reg-field sr su 0))
(defgcdsp set15 (set-reg-field sr su 1))
(defgcdsp set16 (set-reg-field sr sxm 0))
(defgcdsp set40 (set-reg-field sr sxm 1))
