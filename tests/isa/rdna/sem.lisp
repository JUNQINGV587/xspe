;;;; sem.lisp - RDNA 1's semantics (gen/sem-rdna1.lisp, sem.lisp's hand forms) run on sample values.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The opcodes the PS5's first shaders use, each on values worked out by
;;;; hand from its row of the RDNA 1 guide's chapter 12 [RDNA1ISA]: the
;;;; scalar unit's 64-bit opcodes on 64-bit values, SCC from the result, the
;;;; literal (v_madak), the old D (v_mac), the float hand forms (v_med3's NaN
;;;; rule, v_rndne's ties, v_cvt_pkrtz's halves).

(in-package :isa.rdna)

(defmacro sem-run (name s0 s1 s2 &key (d 0) (scc 0) (vcc 0) (k 0))
  "the semantics of NAME on S0 S1 S2 (D the destination before, SCC, this lane's VCC bit, the literal K) ->
   the values of D and SCC after"
  (let ((sem (find-rdna-sem name)))
    (unless sem (error "no semantics for ~A" name))
    `(let ((nd ,d) (nscc ,scc))
       (macrolet ((rdna-s (i) (nth i '(,s0 ,s1 ,s2)))
                  (rdna-scc () ,scc) (rdna-vcc () ,vcc) (rdna-k () ,k)
                  (rdna-d (&optional (v nil vp)) (if vp `(setq nd ,v) ,d))
                  (rdna-set-scc (v) `(setq nscc ,v)))
         ,@(rdnas-body sem))
       (list nd nscc))))

(defmacro show (name s0 s1 s2 &rest keys)
  `(destructuring-bind (d scc) (sem-run ,name ,s0 ,s1 ,s2 ,@keys)
     (format t "~(~A~) ~X ~X ~X -> D ~X SCC ~D~%" ',name ,s0 ,s1 ,s2 d scc)))

(defun f (x) (f32-bits (float x 1.0)))

;; scalar: S1[4:0] offset 8, S1[22:16] width 8 (#x80008); SCC from the result
(show s_bfe_u32 #x00123456 #x80008 0)
(show s_bfe_u32 #x00120056 #x80008 0)
;; 64-bit: offset 36 width 12 of a 64-bit value; a shift of all ones by 63 and by 0; selects
(show s_bfe_u64 #x0000ABC000000000 #xC0024 0)
(show s_lshr_b64 #xFFFFFFFFFFFFFFFF 63 0)
(show s_lshr_b64 #xFFFFFFFFFFFFFFFF 0 0)
(show s_cselect_b64 #x1111222233334444 0 0 :scc 1)
(show s_cselect_b64 #x1111222233334444 0 0 :scc 0)
(show s_mov_b64 #x8000000000000001 0 0)
;; (S0 << 4) + S1 and its carry out of 32 bits, S0's shifted-out bits counted
(show s_lshl4_add_u32 #x10 #xC0000 0)
(show s_lshl4_add_u32 #x10000000 1 0)
;; 64 - 3 = 61; SCC: the signs of S0 and S1 differ and the result's is not S0's (overflow)
(show s_sub_i32 64 3 0)
(show s_sub_i32 #x80000000 1 0)
;; whole quad mode: lane 1 set marks lanes 0-3, lane 9 lanes 8-11
(show s_wqm_b64 #x202 0 0)
;; floats: 2 * 3 + K 0.5, 2 * 3 + D 1, the median, NaN gives the least, ties to even
(show v_madak_f32 (f 2) (f 3) 0 :k (f 0.5))
(show v_mac_f32 (f 2) (f 3) 0 :d (f 1))
(show v_mad_f32 (f 2) (f 3) (f 4))
(show v_med3_f32 (f 5) (f 1) (f 3))
(show v_med3_f32 (f 1) (f 5) (f 3))
(show v_med3_f32 (f 3) (f 1) (f 5))
(show v_med3_f32 #x7FC00000 (f 1) (f 3))
(show v_rndne_f32 (f 2.5) 0 0)
(show v_rndne_f32 (f 3.5) 0 0)
(show v_rndne_f32 (f -0.5) 0 0)
;; halves: 1.0 is #x3C00, -2.0 #xC000, 1/3 (#x3EAAAAAB) #x3555 toward zero
(show v_cvt_pkrtz_f16_f32 (f 1) (f -2) 0)
(show v_cvt_pkrtz_f16_f32 #x3EAAAAAB 0 0)
