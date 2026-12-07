;;;; sem.lisp - RDNA semantics: the registry gen/sem-<table>.lisp fills, the lane forms, the hand-written remainder.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defrdnasem v_add_nc_u32 32 (rdna-d (wrap 32 (+ (rdna-s 0) (rdna-s 1)))))
;;;;
;;;; One lane's semantics of an opcode (all its encodings: v_add_nc_u32 is VOP2
;;;; and VOP3), in the core vocabulary (docs/norm.md; the IEEE primitives of
;;;; docs/float.md on u32 bit patterns) and these forms of a lane's state, as
;;;; GCN's (src/isa/gcn/sem.lisp):
;;;;
;;;;   (rdna-s i)       source i (S0 S1 S2), 32 bits
;;;;   (rdna-d)         the destination as it was (s_cmovk's D)
;;;;   (rdna-scc)       SCC, 0 or 1 (with no argument: not the state's accessor (rdna-scc wave))
;;;;   (rdna-vcc)       this lane's bit of VCC (VOP3's v_cndmask: of S2)
;;;;   (rdna-simm16)    SOPK's immediate
;;;;   (rdna-d x) (rdna-set-scc x) (rdna-set-vcc x)   the writes
;;;;
;;;; Every read is of the values before the instruction. For a compare (VOPC,
;;;; VOP3's compares) D is the lane's bit of the destination mask: VCC, or
;;;; VOP3's SDST.
;;;;
;;;; gen/sem-rdna2.lisp is generated (tools/gcngen --family gfx10 --sem, from
;;;; chapter 12's pseudo-code of the RDNA 2 guide [RDNA2ISA]); what it could not
;;;; read is in gen/unread-rdna2.lisp as (:sem name why). The hand-written
;;;; remainder is below, each with its source. tests/isa/rdna/semgpu.lisp runs
;;;; every 32-bit integer VALU semantics here on the GPU (rdna_sem_gpu).

(in-package :isa.rdna)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct (rdna-sem (:conc-name rdnas-)) name width body (hand nil))
  (defvar *rdna-sems* (make-hash-table :test 'equal))
  (defun find-rdna-sem (name)
    "the semantics of the opcode NAME (a symbol or string), or nil"
    (gethash (string-downcase (string name)) *rdna-sems*))
  (defun register-rdna-sem (name width body hand)
    (setf (gethash (string-downcase (string name)) *rdna-sems*)
          (make-rdna-sem :name name :width width :body body :hand hand))
    name)
  (defun rdna-sem-list ()
    (let ((l nil)) (maphash (lambda (k v) (declare (ignore k)) (push v l)) *rdna-sems*)
      (sort l #'string< :key (lambda (s) (string (rdnas-name s)))))))

(defmacro defrdnasem (name width &body body)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (register-rdna-sem ',name ,width ',body nil)))

(defmacro defrdnasem-hand (name width source &body body)
  "a hand-written semantics, SOURCE saying why and from where"
  (declare (ignore source))
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (register-rdna-sem ',name ,width ',body t)))

;;; ---- the hand-written remainder ----------------------------------------------------------------

;; GCN's G-14 again: RDNA 2's V_BFE_I32, (S0.i >> S1.u[4:0]) & ((1 << S2.u[4:0]) - 1) [RDNA2ISA] 12.12,
;; does not sign-extend the field; the hardware does (LLVM's AMDGPU BFE_I32 [LLVM-AMDGPU]). A field that
;; runs past bit 31 (offset + width > 32) is bits 31..offset, sign-extended from bit 31: the device's
;; answer (rdna_sem_gpu: S0 80000001h, offset 24, width 22 gives FFFFFF80h). Width 0 gives 0.
(defrdnasem-hand v_bfe_i32 32 "G-14, as GCN's; past bit 31 by the device"
  (rdna-d (let ((w (ldb (byte 5 0) (rdna-s 2))) (o (ldb (byte 5 0) (rdna-s 1))))
            (if (= w 0)
                0
                (if (> (+ o w) 32)
                    (wrap 32 (ash (sext 32 (rdna-s 0)) (- o)))
                    (wrap 32 (ash (sext 32 (wrap 32 (ash (rdna-s 0) (- 32 (+ o w))))) (- w 32))))))))

;; RDNA 2 32-bit float VALU operations unread by gcngen's pseudo-code reader [RDNA2ISA] 12.8:
;;   V_FLOOR_F32: round toward -infinity (floor).
;;   V_SIN_F32 / V_COS_F32: D.f = sin/cos(S0.f * 2 * PI) (input in turns, not radians).
(defrdnasem-hand v_floor_f32 32 "[RDNA2ISA] 12.8 V_FLOOR_F32: round toward -infinity"
  (rdna-d (fround-int :f32 :rdn (rdna-s 0))))
(defrdnasem-hand v_sin_f32 32 "[RDNA2ISA] 12.8 V_SIN_F32: sin(S0.f * 2 * PI)"
  (rdna-d (fsin :f32 (fmul :f32 :rne (rdna-s 0) (fconst :f32 6.2831855)))))
(defrdnasem-hand v_cos_f32 32 "[RDNA2ISA] 12.8 V_COS_F32: cos(S0.f * 2 * PI)"
  (rdna-d (fcos :f32 (fmul :f32 :rne (rdna-s 0) (fconst :f32 6.2831855)))))

;;; ---- the integer VALU view (the ROCm host's tiles, src/isel/rdna.lisp; rdna_sem_gpu) -------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rdna-float-names*
    '("FADD" "FSUB" "FMUL" "FFMA" "FDIV" "FSQRT" "FCONST" "FLT" "FLE" "FEQ" "FUNORD" "FMINNUM" "FMAXNUM" "FNEG"
      "FCVT" "INT-TO-F" "FCVT-TO-INT" "FROUND-INT" "FABS")
    "the core's float primitives, by name: a body that names one computes with floats")

  (defun rdna-forms-named (form test)
    "the subforms of FORM whose car is a symbol whose name TEST accepts, each once (not looked into)"
    (let ((out nil))
      (labels ((walk (x)
                 (when (consp x)
                   (if (and (symbolp (car x)) (funcall test (symbol-name (car x))))
                       (pushnew x out :test #'equal)
                       (mapc #'walk x)))))
        (walk form))
      out))

  (defun rdna-int-valu (s)
    "S (an RDNA-SEM) as a 32-bit integer VALU operation of one lane -> its value form, the number of sources it
     reads (S0 ... S(n-1)), whether it is a compare (D: the lane's bit of a mask), whether it reads VCC; nil when
     S is not one: a scalar or 64-bit opcode, a body that writes more than D or reads D, SCC, an immediate or
     another lane form, or computes with a float primitive"
    (let ((name (string-downcase (string (rdnas-name s)))) (body (rdnas-body s)))
      (when (and (= (rdnas-width s) 32) (eql (search "v_" name) 0)
                 (= (length body) 1) (consp (first body)) (eq (car (first body)) 'rdna-d)
                 (= (length (first body)) 2)
                 (null (rdna-forms-named body (lambda (n) (member n *rdna-float-names* :test #'string=)))))
        (let* ((value (second (first body)))
               (reads (rdna-forms-named value (lambda (n) (eql (search "RDNA-" n) 0)))))
          (when (every (lambda (r) (or (and (eq (car r) 'rdna-s) (integerp (second r)) (<= 0 (second r) 2))
                                       (equal r '(rdna-vcc))))
                       reads)
            (values value
                    (1+ (reduce #'max (mapcar (lambda (r) (if (eq (car r) 'rdna-s) (second r) -1)) reads)
                                :initial-value -1))
                    (eql (search "v_cmp_" name) 0)
                    (and (member '(rdna-vcc) reads :test #'equal) t)))))))

  (defparameter *rdna-float-valu-names*
    '("v_add_f32" "v_sub_f32" "v_subrev_f32" "v_mul_f32" "v_fma_f32"
      "v_floor_f32" "v_trunc_f32" "v_rcp_f32" "v_rsq_f32" "v_sqrt_f32"
      "v_exp_f32" "v_log_f32" "v_sin_f32" "v_cos_f32"
      "v_cmp_lt_f32" "v_cmp_eq_f32" "v_cmp_le_f32" "v_cmp_gt_f32"
      "v_cmp_lg_f32" "v_cmp_ge_f32" "v_cmp_neq_f32" "v_cmp_nlt_f32"
      "v_cmp_nle_f32" "v_cmp_ngt_f32" "v_cmp_nge_f32" "v_cmp_nlg_f32"
      "v_cndmask_b32" "v_and_b32" "v_xor_b32")
    "32-bit RDNA 2 VALU opcodes exposed to the float lane view (src/isel/rdna.lisp :rdna-float)")

  (defun rdna-normalize-float (form)
    "map gcngen's RDNA-EXP2 / RDNA-LOG2 forms to core's FEXP2 / FLOG2"
    (cond ((atom form) form)
          ((eq (car form) 'rdna-exp2) `(fexp2 :f32 ,(rdna-normalize-float (second form))))
          ((eq (car form) 'rdna-log2) `(flog2 :f32 ,(rdna-normalize-float (second form))))
          (t (mapcar #'rdna-normalize-float form))))

  (defun rdna-float-valu (s)
    "S (an RDNA-SEM) as a 32-bit float VALU lane operation -> value, nargs, cmp-p, vcc-p; or nil"
    (let ((name (string-downcase (string (rdnas-name s)))) (body (rdnas-body s)))
      (when (and (= (rdnas-width s) 32)
                 (member name *rdna-float-valu-names* :test #'string=)
                 (= (length body) 1) (consp (first body)) (eq (car (first body)) 'rdna-d)
                 (= (length (first body)) 2))
        (let* ((value (rdna-normalize-float (second (first body))))
               (reads (rdna-forms-named value (lambda (n) (eql (search "RDNA-" n) 0)))))
          (when (every (lambda (r) (or (and (eq (car r) 'rdna-s) (integerp (second r)) (<= 0 (second r) 2))
                                       (equal r '(rdna-vcc))))
                       reads)
            (values value
                    (1+ (reduce #'max (mapcar (lambda (r) (if (eq (car r) 'rdna-s) (second r) -1)) reads)
                                :initial-value -1))
                    (eql (search "v_cmp_" name) 0)
                    (and (member '(rdna-vcc) reads :test #'equal) t))))))))
