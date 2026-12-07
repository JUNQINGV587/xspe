;;;; vshift.lisp - A64 Advanced SIMD shifts: by immediate (right, left, insert, narrow, long, saturating) and by register.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As vint.lisp. The shifts by immediate take the element size from the
;;;; highest set bit of immh (1xxx 64, 01xx 32, 001x 16, 0001 8; 0000 is
;;;; the modified immediate space, simd.lisp) and the amount from
;;;; immh:immb: 2 esize - immh:immb to the right, immh:immb - esize to the
;;;; left. A vector of 64-bit elements needs Q 1; the scalar forms of the
;;;; plain shifts need 64-bit elements; a narrow or long form 8, 16 or 32
;;;; (its narrow side). The shifts by register take the amount from the low
;;;; byte of each element of Vm, signed, negative to the right; an amount
;;;; beyond the element gives what a wider shift would, so it is clamped
;;;; to esize + 1 (right) and esize (left) first.

(in-package :isa.a64)

;; (by-immh kind (esizes...) body...): BODY for the element size immh
;; gives, ESIZE and ESIZE2 in it constants; a size not in ESIZES undefined.
;; KIND :vector (a vector of 64-bit elements needs Q 1) or :narrow (a
;; vector form whose 64-bit side is twice the element) or :scalar; in the
;; vector forms immh 0000 is a modified immediate (ADV-SIMD-IMM)
(defmacro by-immh (kind (&rest esizes) &body body)
  `(cond
     ,@(loop for (es test) in '((64 (= (bit-at immh 3) 1)) (32 (= (bit-at immh 2) 1))
                                (16 (= (bit-at immh 1) 1)) (8 (= immh 1)))
             collect `(,test ,(if (member es esizes)
                                  (let ((b `(progn ,@(sublis (list (cons 'esize es) (cons 'esize2 (* 2 es))) body))))
                                    (if (and (eq kind :vector) (= es 64)) `(if (= q 0) (raise :illegal) ,b) b))
                                  '(raise :illegal))))
     (t ,(if (eq kind :scalar) '(raise :illegal) '(adv-simd-imm)))))
(defmacro immhb () '(logior (ash immh 3) immb))
(defmacro rshift (esize) `(- ,(* 2 esize) (immhb)))
(defmacro lshift (esize) `(- (immhb) ,esize))

;; V >> SH (an integer V; SH 1 to 64), rounded where ROUND (+ 2^(SH - 1))
(defmacro shr-int (v sh round)
  (let ((s (gensym "S")))
    `(let ((,s ,sh)) (ash (+ ,v ,(if round `(ash 1 (- ,s 1)) 0)) (- ,s)))))

;;; ---- right shifts -----------------------------------------------------------------------------
;; _shift_right: SSHR, USHR, SRSHR, URSHR, SSRA, USRA, SRSRA, URSRA
(defmacro shr-body (vector u round acc)
  `(by-immh ,(if vector :vector :scalar) (64 ,@(when vector '(32 16 8)))
     (let ((sh (rshift esize)))
       (,(if vector 'a64-vmap 'smap) esize ((x rn) (z rd))
        (+ ,(if acc 'z 0) (shr-int (int-of esize x ,u) sh ,round))))))
(defmacro defshr (name u round acc)
  (let ((v (intern (format nil "~A-RIGHT-SIMD" name) :isa.a64)))
    `(progn (defa64 ,name (:doc ,(format nil "~(~A~) (scalar)" name)) (shr-body nil ,u ,round ,acc))
            (defa64 ,v (:doc ,(format nil "~(~A~) (vector)" name)) (shr-body t ,u ,round ,acc)))))
(defshr sshr-advsimd 0 nil nil)
(defshr ushr-advsimd 1 nil nil)
(defshr srshr-advsimd 0 t nil)
(defshr urshr-advsimd 1 t nil)
(defshr ssra-advsimd 0 nil t)
(defshr usra-advsimd 1 nil t)
(defshr srsra-advsimd 0 t t)
(defshr ursra-advsimd 1 t t)

;;; ---- left shifts and inserts ---------------------------------------------------------------------
;; _shift_left: SHL; _shift_left_insert, _right_insert: SLI, SRI keep the
;; bits of Vd the shifted mask leaves (all of them for SRI by esize)
(defmacro shl-imm (vector expr)
  `(by-immh ,(if vector :vector :scalar) (64 ,@(when vector '(32 16 8)))
     (let ((sh ,(if (eq expr :sri) '(rshift esize) '(lshift esize))))
       (,(if vector 'a64-vmap 'smap) esize ((x rn) (z rd))
        ,(ecase expr
           (:shl '(ash x sh))
           (:sli '(logior (logand z (lognot (ash (ones esize) sh))) (ash x sh)))
           (:sri '(logior (logand z (lognot (ash (ones esize) (- sh)))) (ash x (- sh)))))))))
(defa64 shl-advsimd (:doc "shl (scalar)") (shl-imm nil :shl))
(defa64 shl-advsimd-left-simd (:doc "shl (vector)") (shl-imm t :shl))
(defa64 sli-advsimd (:doc "sli (scalar)") (shl-imm nil :sli))
(defa64 sli-advsimd-insert-simd (:doc "sli (vector)") (shl-imm t :sli))
(defa64 sri-advsimd (:doc "sri (scalar)") (shl-imm nil :sri))
(defa64 sri-advsimd-insert-simd (:doc "sri (vector)") (shl-imm t :sri))

;; _shift_left_sat: SQSHL, UQSHL, SQSHLU (immediate): the shift saturated;
;; every element size in the scalar forms
(defmacro qshl-imm (vector src-u dst-u)
  `(by-immh ,(if vector :vector :scalar) (64 32 16 8)
     (let ((sh (lshift esize)))
       (,(if vector 'a64-vmap 'smap) esize ((x rn))
        (satq esize (ash (int-of esize x ,src-u) sh) ,dst-u)))))
(defa64 sqshl-advsimd-imm (:doc "sqshl (scalar, immediate)") (qshl-imm nil 0 0))
(defa64 sqshl-advsimd-imm-sat-simd (:doc "sqshl (vector, immediate)") (qshl-imm t 0 0))
(defa64 uqshl-advsimd-imm (:doc "uqshl (scalar, immediate)") (qshl-imm nil 1 1))
(defa64 uqshl-advsimd-imm-sat-simd (:doc "uqshl (vector, immediate)") (qshl-imm t 1 1))
(defa64 sqshlu-advsimd (:doc "sqshlu (scalar)") (qshl-imm nil 0 1))
(defa64 sqshlu-advsimd-sat-simd (:doc "sqshlu (vector)") (qshl-imm t 0 1))

;;; ---- narrow and long ------------------------------------------------------------------------------
;; _shift_right_narrow_logical: SHRN, RSHRN: the 2 esize-bit elements of Vn
;; shifted right, their low esize bits
(defmacro shrn-body (round)
  `(by-immh :narrow (32 16 8)
     (let ((sh (rshift esize))) (vnarrow esize ((x rn)) (shr-int x sh ,round)))))
(defa64 shrn-advsimd (:doc "shrn") (shrn-body nil))
(defa64 rshrn-advsimd (:doc "rshrn") (shrn-body t))

;; _shift_right_narrow_uniform, _nonuniform: SQSHRN, UQSHRN, SQRSHRN,
;; UQRSHRN, SQSHRUN, SQRSHRUN: the same saturated (QC)
(defmacro qshrn (vector src-u dst-u round)
  `(by-immh ,(if vector :narrow :scalar) (32 16 8)
     (let ((sh (rshift esize)))
       ,(if vector
            `(vnarrow esize ((x rn)) (satq esize (shr-int (int-of esize2 x ,src-u) sh ,round) ,dst-u))
            `(set-v rd esize (satq esize (shr-int (int-of esize2 (el esize2 (vreg rn) 0) ,src-u) sh ,round) ,dst-u))))))
(defa64 sqshrn-advsimd (:doc "sqshrn (scalar)") (qshrn nil 0 0 nil))
(defa64 sqshrn-advsimd-uniform-simd (:doc "sqshrn (vector)") (qshrn t 0 0 nil))
(defa64 uqshrn-advsimd (:doc "uqshrn (scalar)") (qshrn nil 1 1 nil))
(defa64 uqshrn-advsimd-uniform-simd (:doc "uqshrn (vector)") (qshrn t 1 1 nil))
(defa64 sqrshrn-advsimd (:doc "sqrshrn (scalar)") (qshrn nil 0 0 t))
(defa64 sqrshrn-advsimd-uniform-simd (:doc "sqrshrn (vector)") (qshrn t 0 0 t))
(defa64 uqrshrn-advsimd (:doc "uqrshrn (scalar)") (qshrn nil 1 1 t))
(defa64 uqrshrn-advsimd-uniform-simd (:doc "uqrshrn (vector)") (qshrn t 1 1 t))
(defa64 sqshrun-advsimd (:doc "sqshrun (scalar)") (qshrn nil 0 1 nil))
(defa64 sqshrun-advsimd-nonuniform-simd (:doc "sqshrun (vector)") (qshrn t 0 1 nil))
(defa64 sqrshrun-advsimd (:doc "sqrshrun (scalar)") (qshrn nil 0 1 t))
(defa64 sqrshrun-advsimd-nonuniform-simd (:doc "sqrshrun (vector)") (qshrn t 0 1 t))

;; _shift_left_long: SSHLL, USHLL: the elements of Vn's half Q extended,
;; shifted left
(defmacro shll-imm (u)
  `(by-immh :narrow (32 16 8)
     (let ((sh (lshift esize))) (vlong esize ((x rn :part)) (ash (int-of esize x ,u) sh)))))
(defa64 sshll-advsimd (:doc "sshll") (shll-imm 0))
(defa64 ushll-advsimd (:doc "ushll") (shll-imm 1))
;; _arithmetic_unary_shift: SHLL: by the element size
(defa64 shll-advsimd (:doc "shll") (vsized (0 1 2) (vlong esize ((x rn :part)) (ash x esize))))

;; _arithmetic_unary_extract_nosat, _sat, _sqxtun: XTN, SQXTN, UQXTN,
;; SQXTUN: the 2 esize-bit elements of Vn to esize bits, saturated but in XTN
(defmacro xtn-body (vector src-u dst-u)
  (let ((v (if (eq src-u :none) 'x `(satq esize (int-of esize2 x ,src-u) ,dst-u))))
    (if vector
        `(vsized (0 1 2) (vnarrow esize ((x rn)) ,v))
        `(ssized (0 1 2) (let ((x (el esize2 (vreg rn) 0))) (set-v rd esize ,v))))))
(defa64 xtn-advsimd (:doc "xtn") (xtn-body t :none nil))
(defa64 sqxtn-advsimd (:doc "sqxtn (scalar)") (xtn-body nil 0 0))
(defa64 sqxtn-advsimd-sat-simd (:doc "sqxtn (vector)") (xtn-body t 0 0))
(defa64 uqxtn-advsimd (:doc "uqxtn (scalar)") (xtn-body nil 1 1))
(defa64 uqxtn-advsimd-sat-simd (:doc "uqxtn (vector)") (xtn-body t 1 1))
(defa64 sqxtun-advsimd (:doc "sqxtun (scalar)") (xtn-body nil 0 1))
(defa64 sqxtun-advsimd-sqxtun-simd (:doc "sqxtun (vector)") (xtn-body t 0 1))

;;; ---- by register ----------------------------------------------------------------------------------
;; _arithmetic_binary_uniform_shift: the integer V shifted by the signed
;; byte SH of Vm's element, rounded where ROUND; saturated to esize bits
;; (QC) where SAT, unsigned where U
(defmacro shl-reg (esize v y u round sat)
  (let ((r `(let ((s (max ,(- (+ esize 1)) (min (sext 8 (logand ,y #xFF)) ,esize))))
              (if (< s 0) (shr-int ,v (- s) ,round) (ash ,v s)))))
    (if sat `(satq ,esize ,r ,u) r)))
(defmacro shl-reg-body (vector u round sat)
  `(,(if vector 'vsized 'ssized) ,(if (or vector sat) '(0 1 2 3) '(3))
     (,(if vector 'a64-vmap 'smap) esize ((x rn) (y rm))
      (shl-reg esize (int-of esize x ,u) y ,u ,round ,sat))))
(defmacro defshl-reg (sname vname u round sat)
  `(progn (defa64 ,sname (:doc ,(format nil "~(~A~) (scalar)" sname)) (shl-reg-body nil ,u ,round ,sat))
          (defa64 ,vname (:doc ,(format nil "~(~A~) (vector)" sname)) (shl-reg-body t ,u ,round ,sat))))
(defshl-reg sshl-advsimd sshl-advsimd-shift-simd 0 nil nil)
(defshl-reg ushl-advsimd ushl-advsimd-shift-simd 1 nil nil)
(defshl-reg srshl-advsimd srshl-advsimd-shift-simd 0 t nil)
(defshl-reg urshl-advsimd urshl-advsimd-shift-simd 1 t nil)
(defshl-reg sqshl-advsimd-reg sqshl-advsimd-reg-shift-simd 0 nil t)
(defshl-reg uqshl-advsimd-reg uqshl-advsimd-reg-shift-simd 1 nil t)
(defshl-reg sqrshl-advsimd sqrshl-advsimd-shift-simd 0 t t)
(defshl-reg uqrshl-advsimd uqrshl-advsimd-shift-simd 1 t t)
