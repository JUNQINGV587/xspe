;;;; ctl.lisp - SPU branches, hints, stop, halt and the other control insns.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SPU-STEP sets npc to pc + 4 before an instruction runs; a branch writes
;;;; npc. Targets are masked with 0x3FFFC. Link registers receive pc + 4 in
;;;; the preferred slot, 0 elsewhere. Conditional branches test the word (or
;;;; halfword: bytes 2-3) preferred slot of rt. Branch hints and the D/E
;;;; interrupt bits of indirect branches have no effect (TODO: interrupts).
;;;;
;;;; stop / stopd end execution: the running flag is cleared, the stopped
;;;; flag set and the 14-bit code recorded; npc points after the stop (as the
;;;; SPU's NPC register does), so a resumed SPU continues there. A halt
;;;; (heq, hgt, hlgt and immediates) sets the halted flag instead.

(in-package :lps3.spu)

(defconstant +spu-bmask+ #x3FFFC)

(defmacro branch-to (addr) `(setf (spu-npc cpu) (logand ,addr +spu-bmask+)))
(defmacro rel-target () `(+ (spu-pc cpu) (ash (sext 16 i16) 2)))
(defmacro abs-target () `(ash (sext 16 i16) 2))
(defmacro link-value () `(pref32 (logand (+ (spu-pc cpu) 4) +spu-lslr+)))

(defun spu-stop (cpu code)
  (declare (type spu cpu))
  (setf (spu-stop-code cpu) code
        (spu-status cpu) (logior (logandc2 (spu-status cpu) +spu-running+) +spu-stopped+))
  nil)

(defun spu-halt (cpu)
  (declare (type spu cpu))
  (setf (spu-status cpu) (logior (logandc2 (spu-status cpu) +spu-running+) +spu-halted+))
  nil)

;;; ---- relative and absolute branches --------------------------------------------

(defspu br :ri16 #x064 ((rel i16)) (branch-to (rel-target)))
(defspu bra :ri16 #x060 ((abs i16)) (branch-to (abs-target)))
(defspu brsl :ri16 #x066 (rt (rel i16))
  (setf (gpr rt) (link-value))
  (branch-to (rel-target)))
(defspu brasl :ri16 #x062 (rt (abs i16))
  (setf (gpr rt) (link-value))
  (branch-to (abs-target)))
(defspu brz :ri16 #x040 (rt (rel i16))
  (when (= (slot32 rt) 0) (branch-to (rel-target))))
(defspu brnz :ri16 #x042 (rt (rel i16))
  (when (/= (slot32 rt) 0) (branch-to (rel-target))))
(defspu brhz :ri16 #x044 (rt (rel i16))
  (when (= (lane 16 (gpr rt) 1) 0) (branch-to (rel-target))))
(defspu brhnz :ri16 #x046 (rt (rel i16))
  (when (/= (lane 16 (gpr rt) 1) 0) (branch-to (rel-target))))

;;; ---- indirect branches (target in the preferred slot of ra) ---------------------

(defspu bi :rr #x1a8 (ra) (branch-to (slot32 ra)))
(defspu bisl :rr #x1a9 (rt ra)
  (let ((target (slot32 ra)))
    (setf (gpr rt) (link-value))
    (branch-to target)))
(defspu iret :rr #x1aa () (branch-to (spu-srr0 cpu)))
;; branch indirect and set link if an (unmasked) event is pending
(defspu bisled :rr #x1ab (rt ra)
  (let ((target (slot32 ra)))
    (setf (gpr rt) (link-value))
    (when (/= (logand (spu-event-stat cpu) (spu-event-mask cpu)) 0)
      (branch-to target))))
(defspu biz :rr #x128 (rt ra)
  (when (= (slot32 rt) 0) (branch-to (slot32 ra))))
(defspu binz :rr #x129 (rt ra)
  (when (/= (slot32 rt) 0) (branch-to (slot32 ra))))
(defspu bihz :rr #x12a (rt ra)
  (when (= (lane 16 (gpr rt) 1) 0) (branch-to (slot32 ra))))
(defspu bihnz :rr #x12b (rt ra)
  (when (/= (lane 16 (gpr rt) 1) 0) (branch-to (slot32 ra))))

;;; ---- branch hints: no architectural effect ------------------------------------------

(defspu hbr :rr #x1ac (rb ra) nil)
(defspu hbra :ri18 #x08 (rt i18) nil)
(defspu hbrr :ri18 #x09 (rt i18) nil)

;;; ---- stop, halt, no-ops, SPRs ---------------------------------------------------

(definsn spu stop "00000000000 ------- code:14"
  (:asm "stop" code)
  (spu-stop cpu code))
;; stop and signal with dependencies: the debugger stop, code 0x3FFF
(defspu stopd :rr #x140 (rt ra rb)
  (spu-stop cpu #x3FFF))

(defspu heq :rr #x3d8 (ra rb)
  (when (= (slot32 ra) (slot32 rb)) (spu-halt cpu)))
(defspu hgt :rr #x258 (ra rb)
  (when (> (sext 32 (slot32 ra)) (sext 32 (slot32 rb))) (spu-halt cpu)))
(defspu hlgt :rr #x2d8 (ra rb)
  (when (> (slot32 ra) (slot32 rb)) (spu-halt cpu)))
(defspu heqi :ri10 #x7f (ra i10)
  (when (= (slot32 ra) (wrap 32 (sext 10 i10))) (spu-halt cpu)))
(defspu hgti :ri10 #x4f (ra i10)
  (when (> (sext 32 (slot32 ra)) (sext 10 i10)) (spu-halt cpu)))
(defspu hlgti :ri10 #x5f (ra i10)
  (when (> (slot32 ra) (wrap 32 (sext 10 i10))) (spu-halt cpu)))

(definsn spu lnop "00000000001 ---------------------" (:asm "lnop") nil)
(defspu nop :rr #x201 () nil)
(defspu sync :rr #x002 () nil)      ; the C bit (instruction cache sync) is a no-op too
(defspu dsync :rr #x003 () nil)
;; the SPU has no readable SPRs in this model: mfspr reads 0, mtspr is ignored
(defspu mfspr :rr #x00c (rt ra) (setf (gpr rt) 0))
(defspu mtspr :rr #x10c (ra rt) nil)
