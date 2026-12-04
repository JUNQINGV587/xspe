;;;; flow.lisp - VAX control: branches, jumps and subroutines, loops, CASE, CALLS/CALLG/RET with the entry mask, PUSHR/POPR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Control Instructions" and "Procedure Call Instructions"
;;;; *(unverified: every fact of this file is from memory)*. A branch's
;;;; target is its displacement plus the address after it (defvax.lisp's
;;;; b operands); CASE's displacements are from the address of the table.
;;;;
;;;; The call frame of CALLG and CALLS (from the top of the stack): the
;;;; condition handler (0), the mask and PSW word, the saved AP, FP and PC,
;;;; then the registers of the entry mask (R0 lowest), then for CALLS the
;;;; argument count. The mask and PSW word: bits 31-30 the bits of SP
;;;; dropped to align it on a longword (SPA), bit 29 S (1 for CALLS), bit
;;;; 28 0, bits 27-16 the entry mask's register bits, bits 15-0 the PSW
;;;; with T, N, Z, V and C cleared *(unverified: which PSW bits are kept)*.
;;;; The entry mask (the word at the procedure's address): bits 11-0 the
;;;; registers R0-R11 to save, bits 13-12 must be zero (else a reserved
;;;; operand fault), bit 14 the new PSW<IV>, bit 15 the new PSW<DV>; the
;;;; procedure runs from the address after it, with N Z V C and FU cleared.

(in-package :isa.vax)

;;; ---- branches -------------------------------------------------------------------

(defvax brb (dst) (:doc "BRB displ.bb") (branch-to dst))
(defvax brw (dst) (:doc "BRW displ.bw") (branch-to dst))

(defmacro def-bcc (name test)
  `(defvax ,name (dst) (:doc ,(format nil "~A displ.bb" name))
     (when ,test (branch-to dst))))

(defmacro flag (f) `(= (reg-field psl ,f) 1))

(def-bcc bneq (not (flag z)))
(def-bcc beql (flag z))
(def-bcc bgtr (not (or (flag n) (flag z))))
(def-bcc bleq (or (flag n) (flag z)))
(def-bcc bgeq (not (flag n)))
(def-bcc blss (flag n))
(def-bcc bgtru (not (or (flag c) (flag z))))
(def-bcc blequ (or (flag c) (flag z)))
(def-bcc bvc (not (flag v)))
(def-bcc bvs (flag v))
(def-bcc bcc (not (flag c)))
(def-bcc blssu (flag c))

(defvax blbs (src dst) (:doc "BLBS src.rl, displ.bb") (when (= (bit-at src 0) 1) (branch-to dst)))
(defvax blbc (src dst) (:doc "BLBC src.rl, displ.bb") (when (= (bit-at src 0) 0) (branch-to dst)))

;;; ---- jumps and subroutines ----------------------------------------------------------

(defvax jmp (dst) (:doc "JMP dst.ab") (branch-to dst))
(defvax jsb (dst) (:doc "JSB dst.ab: -(SP) <- PC") (push32 (vax-npc cpu)) (branch-to dst))
(defvax bsbb (dst) (:doc "BSBB displ.bb") (push32 (vax-npc cpu)) (branch-to dst))
(defvax bsbw (dst) (:doc "BSBW displ.bw") (push32 (vax-npc cpu)) (branch-to dst))
(defvax rsb () (:doc "RSB: PC <- (SP)+") (branch-to (pop32)))

;;; ---- loops ------------------------------------------------------------------------

;; ACBx: index <- index + add; the loop goes on while index <= limit
;; (add >= 0) or index >= limit (add < 0); N Z V of the add, C kept
(defmacro def-acb (name sz)
  `(defvax ,name (limit add index dst)
     (:doc ,(format nil "~A limit, add, index.m, displ.bw" name))
     (let ((r (wrap ,sz (+ index add))))
       (put index r)
       (set-reg-fields psl n (msb ,sz r) z (zbit r) v (add-overflow ,sz index add))
       (when (if (= (msb ,sz add) 0) (<= (sext ,sz r) (sext ,sz limit)) (>= (sext ,sz r) (sext ,sz limit)))
         (branch-to dst))
       (overflow-trap))))

(def-acb acbb 8) (def-acb acbw 16) (def-acb acbl 32)

(defvax aoblss (limit index dst)
  (:doc "AOBLSS limit.rl, index.ml, displ.bb")
  (let ((r (wrap 32 (+ index 1))))
    (put index r)
    (set-reg-fields psl n (msb 32 r) z (zbit r) v (add-overflow 32 index 1))
    (when (< (sext 32 r) (sext 32 limit)) (branch-to dst))
    (overflow-trap)))
(defvax aobleq (limit index dst)
  (:doc "AOBLEQ limit.rl, index.ml, displ.bb")
  (let ((r (wrap 32 (+ index 1))))
    (put index r)
    (set-reg-fields psl n (msb 32 r) z (zbit r) v (add-overflow 32 index 1))
    (when (<= (sext 32 r) (sext 32 limit)) (branch-to dst))
    (overflow-trap)))
(defvax sobgeq (index dst)
  (:doc "SOBGEQ index.ml, displ.bb")
  (let ((r (wrap 32 (- index 1))))
    (put index r)
    (set-reg-fields psl n (msb 32 r) z (zbit r) v (sub-overflow 32 index 1))
    (when (>= (sext 32 r) 0) (branch-to dst))
    (overflow-trap)))
(defvax sobgtr (index dst)
  (:doc "SOBGTR index.ml, displ.bb")
  (let ((r (wrap 32 (- index 1))))
    (put index r)
    (set-reg-fields psl n (msb 32 r) z (zbit r) v (sub-overflow 32 index 1))
    (when (> (sext 32 r) 0) (branch-to dst))
    (overflow-trap)))

;;; ---- CASE ---------------------------------------------------------------------------

;; CASEx selector, base, limit, then limit+1 word displacements: tmp =
;; selector - base; within 0..limit (unsigned) the branch is to the table
;; plus displacement tmp, else past the table. The codes compare tmp with
;; limit.
(defmacro def-case (name sz)
  `(defvax ,name (selector base limit)
     (:doc ,(format nil "~A selector, base, limit, displ[0..limit].bw" name))
     (let ((tmp (wrap ,sz (- selector base))) (table (vax-npc cpu)))
       (cc-cmp ,sz tmp limit)
       (if (<= tmp limit)
           (let ((d (rd 16 (wrap 32 (+ table (* 2 tmp))))))
             (branch-to (wrap 32 (+ table (sext 16 d)))))
           (branch-to (wrap 32 (+ table (* 2 (+ limit 1)))))))))

(def-case caseb 8) (def-case casew 16) (def-case casel 32)

;;; ---- CALLG CALLS RET ------------------------------------------------------------------

;; the call of the procedure at DST with the argument list at AP, S 1 for
;; CALLS (header)
(defvaxfn call ((dst (unsigned-byte 32)) (ap (unsigned-byte 32)) (s (unsigned-byte 1)))
  (let ((mask (rd 16 dst)))
    (if (/= (bit-field mask 12 2) 0)
        (progn (raise :reserved-operand) 0)
        (let* ((sp (reg r 14)) (spa (bit-field sp 0 2)) (psw (bit-field (reg psl) 0 16)))
          (set-reg r 14 (logand sp #xFFFFFFFC))
          (let ((i 12))
            (loop while (> i 0)
                  do (setq i (- i 1))
                     (when (= (bit-at mask i) 1) (push32 (reg r i)))))
          (push32 (vax-npc cpu))
          (push32 (reg r 13))
          (push32 (reg r 12))
          (push32 (logior (ash spa 30) (ash s 29) (ash (bit-field mask 0 12) 16) (logand psw #xFFE0)))
          (push32 0)
          (set-reg r 13 (reg r 14))
          (set-reg r 12 ap)
          (set-reg-fields psl n 0 z 0 v 0 c 0 fu 0 iv (bit-at mask 14) dv (bit-at mask 15))
          (branch-to (wrap 32 (+ dst 2)))
          0))))

(defvax callg (arglist dst)
  (:doc "CALLG arglist.ab, dst.ab")
  (mcall call dst arglist 0))

(defvax calls (numarg dst)
  (:doc "CALLS numarg.rl, dst.ab: the count pushed, AP its address")
  (push32 numarg)
  (mcall call dst (reg r 14) 1))

;; RET: SP <- FP + 4, the mask and PSW word, AP FP PC, the registers, the
;; alignment, and for CALLS the arguments (their count's low byte)
(defvax ret ()
  (:doc "RET")
  (set-reg r 14 (wrap 32 (+ (reg r 13) 4)))
  (let ((w (pop32)))
    (if (/= (bit-field w 8 8) 0)
        (raise :reserved-operand)
        (let* ((ap (pop32)) (fp (pop32)) (pc (pop32)))
          (set-reg r 12 ap)
          (set-reg r 13 fp)
          (dotimes (i 12)
            (when (= (bit-at w (+ 16 i)) 1) (set-reg r i (pop32))))
          (set-reg r 14 (wrap 32 (+ (reg r 14) (bit-field w 30 2))))
          (when (= (bit-at w 29) 1)
            (let ((n (pop32)))
              (set-reg r 14 (wrap 32 (+ (reg r 14) (* 4 (wrap 8 n)))))))
          (set-reg psl (logior (logand (reg psl) #xFFFF0000) (bit-field w 0 16)))
          (branch-to pc)))))

;;; ---- PUSHR POPR -------------------------------------------------------------------------

;; the registers of MASK's bits 14-0 (bit 15, PC, is ignored), R14 pushed
;; first so that R0 is at the lowest address; POPR in the other order
(defvax pushr (mask)
  (:doc "PUSHR mask.rw")
  (let ((sp0 (reg r 14)) (i 15))
    (loop while (> i 0)
          do (setq i (- i 1))
             (when (= (bit-at mask i) 1)
               (push32 (if (= i 14) sp0 (reg r i)))))))

(defvax popr (mask)
  (:doc "POPR mask.rw")
  (dotimes (i 14)
    (when (= (bit-at mask i) 1) (set-reg r i (pop32))))
  (when (= (bit-at mask 14) 1) (set-reg r 14 (pop32))))
