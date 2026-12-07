;;;; alu.lisp - ir3's ALU semantics (src/isa/adreno/alu.lisp): what is described, and values no judge is needed for.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Prints every instruction and conversion described (its widths, the modifiers its sources take, the fact
;;;; it is written from) and every cat2, cat3 and cat4 instruction of the model that is not, with why. Then,
;;;; through the instructions emit_alu writes (alumap.lisp):
;;;;   values arithmetic fixes: the modifiers as ir3_evaluate_src_mods has them, (sat), the compares, the
;;;;   shifts' amounts, the conversions' rounding, (undefined w) where NIR has poison;
;;;;   every way Mesa writes an operation on a chip like the model (the instruction, what emit_alu writes for
;;;;   a shared destination, the dot products with dp4acc and with dp2acc) gives one value;
;;;;   ir3_nir_imul.py's 32-bit product from madsh.m16 and mull.u is the product; emit_alu's 32-bit bit
;;;;   count and its find_lsb are the count and the lowest bit's index.
;;;; NIR's constant folding judges the rest (alujudge.lisp, REGEN mode).

(in-package :isa.adreno)

(defun at-mods (sem)
  (format nil "~{~A~^, ~}"
          (mapcar (lambda (m) (if m (format nil "~{~(~A~)~^ ~}" m) "-")) (ir3s-mods sem))))

(format t "model ~(~A~), 16-bit denormals ~:[kept~;flushed~]~%" (adreno-model) (ir3-f16-flushes-p))
(let ((n 0) (missing nil))
  (dolist (s (ir3-sem-list))
    (incf n)
    (unless (ir3-leaf-exists-p (ir3s-name s)) (pushnew (ir3s-name s) missing :test #'string=))
    (format t "  ~A at ~D bits, sources' modifiers ~A: ~A~%" (ir3s-name s) (ir3s-width s) (at-mods s) (ir3s-fact s)))
  (format t "~D semantics of ~D instructions; not on this model's generation:~:[ none~;~:*~{ ~A~}~]~%" n
          (length (remove-duplicates (mapcar #'ir3s-name (ir3-sem-list)) :test #'string=)) (reverse missing)))
(dolist (c (reverse *ir3-covs*))
  (format t "  cov ~A to ~A: ~A~%" (first c) (second c) (third c)))
(format t "~D conversions~%" (length *ir3-covs*))
(let ((none (ir3-alu-not-described)))
  (dolist (n none) (format t "  no semantics, ~A: ~A~%" (first n) (second n)))
  (format t "~D cat2, cat3 and cat4 instructions of the model without one~%" (length none)))

;;; ---- values arithmetic fixes ----------------------------------------------------------------------------

(defun at-value (op w &rest srcs)
  (setq *undefined* 0)
  (let ((v (funcall (alu-function op w) (first srcs) (or (second srcs) 0) (or (third srcs) 0))))
    (format t "  ~A at ~D bits of~{ ~X~}: ~X~:[~; (undefined)~]~%" op w srcs v (/= *undefined* 0))
    (setq *undefined* 0)
    v))

(format t "floats~%")
(at-value "fsub" 32 #x3F800000 #x40000000)       ; 1 - 2 = -1
(at-value "fsub" 16 #x3C00 #x4000)
(at-value "fneg" 32 #x00000001)                  ; a float instruction flushes: -0
(at-value "fabs" 16 #x8001)                      ; flushed on the a6xx, kept on the a8xx
(at-value "fsat" 32 #x40400000)                  ; 3 -> 1
(at-value "fsat" 32 #x7FC00000)                  ; a NaN -> 0
(at-value "fsat" 32 #x80000000)                  ; -0 -> +0
(at-value "fmin" 32 #x7FC00000 #x3F800000)       ; a NaN gives the other
(at-value "fmax" 32 #x80000000 #x00000000)       ; -0 < +0
(at-value "fsign" 32 #xC0400000)
(at-value "fsign" 32 #x80000000)
(at-value "flt" 32 #x3F800000 #x7FC00000)
(at-value "fneu" 32 #x3F800000 #x7FC00000)
(at-value "fge" 32 #x40000000 #x40000000)
(at-value "ffloor" 32 #xBFC00000)                ; -1.5 -> -2
(at-value "fceil" 32 #xBFC00000)                 ; -1.5 -> -1
(at-value "fround_even" 32 #x40200000)           ; 2.5 -> 2
(at-value "ftrunc" 16 #xC380)                    ; -3.75 -> -3
(at-value "fmad" 32 #x40000000 #x40400000 #x3F800000) ; 2 * 3 + 1
(at-value "frcp" 32 #x40000000)
(at-value "frsq" 32 #x40800000)
(at-value "fsqrt" 32 #x80000000)                 ; -0
(at-value "flog2" 32 #x00000000)                 ; -infinity
(at-value "fexp2" 32 #x40400000)                 ; 8
(format t "integers~%")
(at-value "iabs" 16 #x8000)                      ; abs((int16_t)val), back to 16 bits
(at-value "ineg" 16 #x0001)
(at-value "inot" 32 #x0F0F0F0F)
(at-value "uadd_sat" 32 #xFFFFFFFF #x00000002)
(at-value "iadd_sat" 32 #x7FFFFFFF #x00000002)
(at-value "usub_sat" 16 #x0001 #x0002)
(at-value "isub_sat" 16 #x8000 #x0001)
(at-value "ilt" 32 #xFFFFFFFF #x00000001)        ; -1 < 1
(at-value "ult" 32 #xFFFFFFFF #x00000001)
(at-value "ishl" 32 #x00000001 33)               ; the amount's low 5 bits
(at-value "ishl" 16 #x0001 17)                   ; its low 4 bits at 16
(at-value "ishr" 32 #x80000000 4)
(at-value "ushr" 32 #x80000000 4)
(at-value "bitz" 32 #x00000004 2)
(at-value "bitnz" 32 #x00000004 2)
(at-value "umul_16x16" 32 #x0001FFFF #x0002FFFF)
(at-value "imul24" 32 #x00FFFFFF #x00000002)     ; -1 * 2 in 24 bits
(at-value "umul24" 32 #x01FFFFFF #x00000002)
(at-value "bfm" 32 4 8)
(at-value "ufind_msb_rev" 32 #x00000000)
(at-value "ufind_msb_rev" 32 #x00010000)
(at-value "ifind_msb_rev" 32 #xFFFF0000)
(at-value "find_lsb" 32 #x00010000)
(at-value "bit_count" 32 #xF0F0F0F1)
(at-value "bcsel" 32 1 #x11111111 #x22222222)
(at-value "icsel_eqz" 32 0 #x11111111 #x22222222)
(at-value "imadsh_mix16" 32 #x00010003 #x00050007 #x00000001) ; (3 * 5 << 16) + 1
(at-value "shrm_ir3" 32 #x12345678 8 #x0000FFFF)
(at-value "shlg_ir3" 16 #x1234 4 #x000F)
(at-value "udot_4x8_uadd" 32 #x01020304 #x05060708 1)   ; 4*8 + 3*7 + 2*6 + 1*5 + 1
(at-value "sudot_4x8_iadd" 32 #x000000FF #x000000FF 0)  ; -1 * 255
(at-value "udot_4x8_uadd_sat" 32 #xFFFFFFFF #xFFFFFFFF #xFFFFFFFF)
(at-value "sudot_4x8_iadd_sat" 32 #x80808080 #xFFFFFFFF #x80000000)
(format t "conversions~%")
(at-value "f2f16_rtne" 32 #x3EFFFFFF)            ; just under 0.5: to nearest 0.5
(at-value "f2f16_rtz" 32 #x3EFFFFFF)             ; toward zero: the half under 0.5
(at-value "f2f32" 16 #x0001)                     ; a 16-bit denormal: flushed on the a6xx
(at-value "f2i32" 32 #xBFC00000)                 ; -1.5 -> -1
(at-value "f2i32" 32 #x4F000000)                 ; 2^31
(at-value "f2u32" 32 #xBF000000)                 ; -0.5: below zero
(at-value "f2u16" 32 #x477FE000)                 ; 65504
(at-value "f2i16" 32 #x477FE000)
(at-value "i2f32" 32 #x01000003)                 ; 2^24 + 3 under RTE: 2^24 + 4
(at-value "u2f32" 32 #xFFFFFFFF)
(at-value "i2f16" 32 #x7FFFFFFF)                 ; past the largest half: infinity
(at-value "i2i32" 16 #x8000)
(at-value "u2u32" 16 #x8000)
(at-value "b2f32" 1 1)
(at-value "fquantize2f16" 32 #x33800000)         ; 2^-24, the smallest half's value

;; a conversion to float that names no rounding is ROUND 0, toward zero: 2^24 + 3 is 2^24 + 2, and a value
;; past the largest half is the largest half, no infinity
(let ((c32 (find-ir3-cov "s32" "f32")) (c16 (find-ir3-cov "s32" "f16")))
  (format t "  cov s32 to f32 of 1000003, ROUND 0 ~X, (even) ~X, (pos_infinity) ~X, (neg_infinity) ~X~%"
          (eval (ir3-cov-form c32 :src #x01000003 :round 0)) (eval (ir3-cov-form c32 :src #x01000003 :round 1))
          (eval (ir3-cov-form c32 :src #x01000003 :round 2)) (eval (ir3-cov-form c32 :src #x01000003 :round 3)))
  (format t "  cov s32 to f16 of 7FFFFFFF, ROUND 0 ~X, (even) ~X~%"
          (eval (ir3-cov-form c16 :src #x7FFFFFFF :round 0)) (eval (ir3-cov-form c16 :src #x7FFFFFFF :round 1))))

;; the modifiers, as ir3_evaluate_src_mods: abs before neg; the float ones touch the sign alone (a denormal
;; and a signaling NaN keep their bits); the integer ones wrap at the width
(format t "modifiers~%")
(dolist (c '((:fabs 32 #xBF800000) (:fneg 32 #x3F800000) (:fabs 32 #xFF800001) (:fneg 32 #x00000001)
             (:fneg 16 #x3C00) (:sabs 32 #x80000000) (:sabs 16 #x8001) (:sneg 16 #x0001) (:sneg 32 #x80000000)
             (:bnot 16 #x00FF) (:bnot 32 #x00000000)))
  (destructuring-bind (m w x) c
    (format t "  ~(~A~) of ~X at ~D bits: ~X~%" m x w (eval (ir3-mod-form m w x)))))
(format t "  fabs and fneg of 3F800000: ~X; sabs and sneg of 5: ~X~%"
        (eval (ir3-apply-mods "absneg.f" 32 '(:fabs :fneg) '(:fneg :fabs) #x3F800000))
        (eval (ir3-apply-mods "absneg.s" 32 '(:sabs :sneg) '(:sneg :sabs) 5)))

;;; ---- Mesa's two ways, and its expansions ----------------------------------------------------------------

(defvar *at-rng* #x2545F491)
(defun at-next ()
  (setq *at-rng* (logxor *at-rng* (ldb (byte 32 0) (ash *at-rng* 13))))
  (setq *at-rng* (logxor *at-rng* (ash *at-rng* -17)))
  (setq *at-rng* (logxor *at-rng* (ldb (byte 32 0) (ash *at-rng* 5))))
  *at-rng*)

(defun at-float32 ()
  "a 32-bit float pattern: any bits one time in four, else an exponent near 1"
  (let ((r (at-next)))
    (if (= (logand r 3) 0)
        (at-next)
        (logior (logand (at-next) #x807FFFFF) (ash (+ 120 (mod (ash r -27) 16)) 23)))))

(defun at-int32 ()
  "a 32-bit pattern: one time in four within 2^17 of 0, 2^31 or 2^32, where sums saturate"
  (let ((r (at-next)))
    (if (= (logand r 3) 0)
        (ldb (byte 32 0) (+ (nth (logand (ash r -2) 3) '(0 #x7FFFFFFF #x80000000 #xFFFFFFFF))
                            (- (logand (ash r -4) #x3FFFF) #x20000)))
        (at-next))))

;; every operation more than one way writes: each way's value on the same operands
(let ((ops nil))
  (dolist (way (alu-ways))
    (dolist (e (second way)) (pushnew (first e) ops :test #'string=)))
  (dolist (op (sort ops #'string<))
    (let ((ways (alu-ways-of op)) (same 0) (n 0))
      (when (cdr ways)
        (dolist (w (if (member op '("fmad" "iadd3") :test #'string=) '(32 16) '(32)))
          (dotimes (i 2000)
            (let* ((mask (1- (ash 1 w)))
                   (srcs (if (and (string= op "fmad") (= w 32))
                             (list (at-float32) (at-float32) (at-float32))
                             (list (logand (at-int32) mask) (logand (at-int32) mask) (logand (at-int32) mask))))
                   (vs (mapcar (lambda (way) (apply (alu-function op w (second way)) srcs)) ways)))
              (incf n)
              (if (every (lambda (v) (= v (first vs))) vs)
                  (incf same)
                  (format t "~A at ~D bits of~{ ~X~}:~{ ~X~}~%" op w srcs vs)))))
        (format t "~A, ~{~A~^; ~}: one value on ~D of ~D operands~%" op (mapcar #'first ways) same n)))))

(let ((imul 0) (count 0) (lsb 0) (n 4000))
  (dotimes (i n)
    (let* ((a (at-next)) (b (if (< i 8) (ash 1 (* 4 i)) (at-next)))
           (lo (funcall (alu-function "umul_16x16" 32) a b 0))
           (mid (funcall (alu-function "imadsh_mix16" 32) a b lo))
           (p (funcall (alu-function "imadsh_mix16" 32) b a mid)))
      (when (= p (ldb (byte 32 0) (* a b))) (incf imul))
      (when (= (funcall (alu-function "bit_count" 32) b 0 0) (logcount b)) (incf count))
      (when (= (funcall (alu-function "find_lsb" 32) b 0 0) (if (= b 0) #xFFFFFFFF (ctz 32 b))) (incf lsb))))
  (format t "ir3_nir_imul.py's product (madsh.m16, madsh.m16, mull.u) is a * b modulo 2^32 on ~D of ~D; emit_alu's ~
             32-bit bit count is the count on ~D, its find_lsb the lowest bit's index on ~D~%" imul n count lsb))
