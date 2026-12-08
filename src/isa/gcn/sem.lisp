;;;; sem.lisp - GCN semantics: the registry gen/sem.lisp fills, the lane forms, the hand-written remainder.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defgcnsem v_add_f32 32 (gcn-d (fadd :f32 :rne (gcn-s 0) (gcn-s 1))))
;;;;
;;;; One lane's semantics of an opcode (all its encodings: v_add_f32 is VOP2
;;;; and VOP3a), in the core vocabulary (docs/norm.md; the IEEE primitives of
;;;; docs/float.md on u32 bit patterns) and these forms of a lane's state:
;;;;
;;;;   (gcn-s i)       source i (S0 S1 S2), 32 bits; 64 for a 64-bit opcode (width 64)
;;;;   (gcn-d)         the destination as it was (v_mac_f32's D, s_cmov's)
;;;;   (gcn-scc)       SCC, 0 or 1
;;;;   (gcn-vcc)       this lane's bit of VCC
;;;;   (gcn-exec)      EXEC (64 bits: the saveexec opcodes)
;;;;   (gcn-lane x)    this lane's bit of the lane mask X (VOP3 v_cndmask's S2)
;;;;   (gcn-simm16)    SOPK's immediate; (gcn-k) the literal of v_madak/v_madmk
;;;;   (gcn-d x) (gcn-set-scc x) (gcn-set-vcc x) (gcn-set-exec x)   the writes
;;;;
;;;; Every read is of the values before the instruction (a body's forms are
;;;; its writes, in any order). For a compare (VOPC, VOP3's compares) D is
;;;; the lane's bit of the destination mask (VCC, or VOP3's SDST); EXEC's for
;;;; v_cmpx. Floats the core has no primitive for are named here: their
;;;; reference is the host's libm, their host the GPU's own instruction
;;;; (GLSL.std.450's Exp2, Log2, Sin, Cos, Ldexp in the translator):
;;;; GCN's are approximations themselves ([AMDCI] 12, "1 ULP").
;;;;
;;;; gen/sem.lisp is generated (tools/gcngen/sem.c, from the guide's
;;;; descriptions); what it could not read is in gen/unread.lisp as
;;;; (:sem name why). The hand-written remainder that the translator needs is
;;;; below, each with its source; the memory, export, interpolation, image,
;;;; branch and wave opcodes are the translator's (src/isel/amdspvt.lisp), by
;;;; what they do to the shader's interface, not lane maps.

(in-package :isa.gcn)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct (gcn-sem (:conc-name gcns-)) name width body (hand nil))
  (defvar *gcn-sems* (make-hash-table :test 'equal))
  (defun find-gcn-sem (name)
    "the semantics of the opcode NAME (a symbol or string), or nil"
    (gethash (string-downcase (string name)) *gcn-sems*))
  (defun register-gcn-sem (name width body hand)
    (setf (gethash (string-downcase (string name)) *gcn-sems*)
          (make-gcn-sem :name name :width width :body body :hand hand))
    name)
  (defun gcn-sem-list ()
    (let ((l nil)) (maphash (lambda (k v) (declare (ignore k)) (push v l)) *gcn-sems*)
      (sort l #'string< :key (lambda (s) (string (gcns-name s)))))))

(defmacro defgcnsem (name width &body body)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (register-gcn-sem ',name ,width ',body nil)))

(defmacro defgcnsem-hand (name width source &body body)
  "a hand-written semantics, SOURCE saying why and from where"
  (declare (ignore source))
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (register-gcn-sem ',name ,width ',body t)))

;;; ---- the hand-written remainder ----------------------------------------------------------------

;; G-14: the guide's V_BFE_I32 formula, (S0.i>>S1.u[4:0]) & ((1<<S2.u[4:0])-1), does not sign-extend
;; the field; the hardware does (LLVM's AMDGPU BFE_I32 [LLVM-AMDGPU], shadPS4's V_BFE_I32 as
;; BitFieldSExtract [SHADPS4] src/shader_recompiler/frontend/translate/vector_alu.cpp). Width 0 gives 0.
(defgcnsem-hand v_bfe_i32 32 "G-14"
  (gcn-d (let ((w (ldb (byte 5 0) (gcn-s 2))) (o (ldb (byte 5 0) (gcn-s 1))))
           (if (= w 0) 0 (wrap 32 (ash (sext 32 (wrap 32 (ash (gcn-s 0) (- 32 (+ o w))))) (- w 32)))))))
(defgcnsem-hand s_bfe_i32 32 "G-14: S1[4:0] offset, S1[22:16] width"
  (gcn-d (let ((w (min 32 (ldb (byte 7 16) (gcn-s 1)))) (o (ldb (byte 5 0) (gcn-s 1))))
           (if (= w 0) 0 (wrap 32 (ash (sext 32 (wrap 32 (ash (gcn-s 0) (- 32 (+ o w))))) (- w 32))))))
  (gcn-set-scc (let ((w (min 32 (ldb (byte 7 16) (gcn-s 1)))) (o (ldb (byte 5 0) (gcn-s 1))))
                 (b2i (and (/= w 0) (/= (wrap 32 (ash (gcn-s 0) (- 32 (+ o w)))) 0))))))
;; "Dword SAD with accum": |S0 - S1| + S2, unsigned, modulo 2^32 ([AMDCI] 6.4 VOP3 opcode 349; shadPS4's
;; V_SAD_U32 as max - min + S2 [SHADPS4] src/shader_recompiler/frontend/translate/vector_alu.cpp).
(defgcnsem-hand v_sad_u32 32 "the name Dword (unread.lisp)"
  (gcn-d (wrap 32 (+ (if (>= (gcn-s 0) (gcn-s 1)) (- (gcn-s 0) (gcn-s 1)) (- (gcn-s 1) (gcn-s 0))) (gcn-s 2)))))
;; S_WQM_B64 "D = wholequadmode(S0); SCC = (D != 0)": each 4-lane group (a pixel quad) all set when any
;; lane of it is ([AMDCI] 5.2 SOP1 opcode 10; shadPS4 ignores it, S_WQM_B64 in
;; scalar_alu.cpp [SHADPS4]). A quad never straddles a dword, so it reads dword by dword; on the
;; translator's one-lane masks it keeps the lane's own bit.
(defgcnsem-hand s_wqm_b64 64 "prose, no 'D = ' form"
  (gcn-d (let ((q (logand (logior (gcn-s 0) (ash (gcn-s 0) (- 1)) (ash (gcn-s 0) (- 2)) (ash (gcn-s 0) (- 3)))
                          #x1111111111111111)))
           (logior q (ash q 1) (ash q 2) (ash q 3))))
  (gcn-set-scc (b2i (/= (logand (logior (gcn-s 0) (ash (gcn-s 0) (- 1)) (ash (gcn-s 0) (- 2)) (ash (gcn-s 0) (- 3)))
                                #x1111111111111111)
                        0))))
;; s_mov_b64 (and the 64-bit bitwise opcodes) are read with width 64; the lane masks the translator keeps
;; per lane (one bit) are their low bit's view.
