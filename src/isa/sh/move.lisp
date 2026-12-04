;;;; move.lisp - the SuperH data transfers: MOV in its addressing modes, MOVA, the cache hints.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH1SH2PM] 6, [SH4SM] 9 *(unverified)*, [MAME] sh.cpp. A byte or word
;;;; load is sign-extended. A displacement is unsigned and scaled by the
;;;; size. @-Rn stores Rm as it was before Rn decreases (MAME's MOVLM);
;;;; @Rm+ into Rn = Rm leaves the loaded value (MAME's MOVLP: Rm advances
;;;; only when m /= n).

(in-package :isa.sh)

(defsh mov.m.n (:doc "MOV Rm,Rn") (set-reg r n (reg r m)))
(defsh mov.i.n (:doc "MOV #imm,Rn") (set-reg r n (wrap 32 (sext 8 i))))

;; a load of SIZE bits, sign-extended to 32
(defmacro ld (size a)
  (if (= size 32) `(rd 32 ,a) `(wrap 32 (sext ,size (rd ,size ,a)))))

(defmacro define-moves (suffix size)
  (flet ((nm (fmt) (intern (format nil fmt suffix) :isa.sh)))
    `(progn
       (defsh ,(nm "MOV.~A.M.ATN") (:doc ,(format nil "MOV.~A Rm,@Rn" suffix))
         (wr ,size (reg r n) (reg r m)))
       (defsh ,(nm "MOV.~A.M.PDN") (:doc ,(format nil "MOV.~A Rm,@-Rn" suffix))
         (let ((v (reg r m)) (a (wrap 32 (- (reg r n) ,(/ size 8)))))
           (wr ,size a v)
           (set-reg r n a)))
       (defsh ,(nm "MOV.~A.M.R0N") (:doc ,(format nil "MOV.~A Rm,@(R0,Rn)" suffix))
         (wr ,size (wrap 32 (+ (reg r 0) (reg r n))) (reg r m)))
       (defsh ,(nm "MOV.~A.ATM.N") (:doc ,(format nil "MOV.~A @Rm,Rn" suffix))
         (set-reg r n (ld ,size (reg r m))))
       (defsh ,(nm "MOV.~A.PIM.N") (:doc ,(format nil "MOV.~A @Rm+,Rn" suffix))
         (let* ((a (reg r m)) (v (ld ,size a)))
           (unless (= m n) (set-reg r m (wrap 32 (+ a ,(/ size 8)))))
           (set-reg r n v)))
       (defsh ,(nm "MOV.~A.R0M.N") (:doc ,(format nil "MOV.~A @(R0,Rm),Rn" suffix))
         (set-reg r n (ld ,size (wrap 32 (+ (reg r 0) (reg r m))))))
       ,@(if (= size 32)
             nil
             `((defsh ,(nm "MOV.~A.R0.DISPM") (:doc ,(format nil "MOV.~A R0,@(disp,Rn)" suffix))
                 (wr ,size (wrap 32 (+ (reg r m) (* d ,(/ size 8)))) (reg r 0)))
               (defsh ,(nm "MOV.~A.DISPM.R0") (:doc ,(format nil "MOV.~A @(disp,Rm),R0" suffix))
                 (set-reg r 0 (ld ,size (wrap 32 (+ (reg r m) (* d ,(/ size 8))))))))))))

(define-moves "B" 8)
(define-moves "W" 16)
(define-moves "L" 32)

(defsh mov.l.m.dispn (:doc "MOV.L Rm,@(disp,Rn)")
  (wr 32 (wrap 32 (+ (reg r n) (* d 4))) (reg r m)))
(defsh mov.l.dispm.n (:doc "MOV.L @(disp,Rm),Rn")
  (set-reg r n (rd 32 (wrap 32 (+ (reg r m) (* d 4))))))

;;; GBR-relative (the byte forms' displacement is binutils' i field)

(defsh mov.b.r0.dispgbr (:doc "MOV.B R0,@(disp,GBR)") (wr 8 (wrap 32 (+ (reg gbr) i)) (reg r 0)))
(defsh mov.w.r0.dispgbr (:doc "MOV.W R0,@(disp,GBR)") (wr 16 (wrap 32 (+ (reg gbr) (* d 2))) (reg r 0)))
(defsh mov.l.r0.dispgbr (:doc "MOV.L R0,@(disp,GBR)") (wr 32 (wrap 32 (+ (reg gbr) (* d 4))) (reg r 0)))
(defsh mov.b.dispgbr.r0 (:doc "MOV.B @(disp,GBR),R0") (set-reg r 0 (ld 8 (wrap 32 (+ (reg gbr) i)))))
(defsh mov.w.dispgbr.r0 (:doc "MOV.W @(disp,GBR),R0") (set-reg r 0 (ld 16 (wrap 32 (+ (reg gbr) (* d 2))))))
(defsh mov.l.dispgbr.r0 (:doc "MOV.L @(disp,GBR),R0") (set-reg r 0 (rd 32 (wrap 32 (+ (reg gbr) (* d 4))))))

;;; PC-relative: from the operand PC (state.lisp, op-pc); a longword's
;;; base is that PC rounded down to a multiple of 4

(defsh mov.w.disppc.n (:doc "MOV.W @(disp,PC),Rn")
  (set-reg r n (ld 16 (wrap 32 (+ (op-pc) (* d 2))))))
(defsh mov.l.disppc.n (:doc "MOV.L @(disp,PC),Rn")
  (set-reg r n (rd 32 (wrap 32 (+ (logandc2 (wrap 32 (op-pc)) 3) (* d 4))))))
(defsh mova.disppc.r0 (:doc "MOVA @(disp,PC),R0")
  (set-reg r 0 (wrap 32 (+ (logandc2 (wrap 32 (op-pc)) 3) (* d 4)))))

;;; the operand cache instructions (level 4). The caches are not
;;; described (README.md): MOVCA.L is the store it makes, OCBI OCBP OCBWB
;;; change only the cache. LLE: their TLB checks (a write access) are not
;;; made.

(defsh movca.l.r0.atn (:doc "MOVCA.L R0,@Rn: a store (the cache line it allocates is not described)")
  (wr 32 (reg r n) (reg r 0)))
(defsh ocbi.atn (:doc "OCBI @Rn: the line invalidated (no cache described)") nil)
(defsh ocbp.atn (:doc "OCBP @Rn: the line written back and invalidated (no cache described)") nil)
(defsh ocbwb.atn (:doc "OCBWB @Rn: the line written back (no cache described)") nil)
