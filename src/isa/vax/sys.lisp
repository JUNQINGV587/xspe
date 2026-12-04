;;;; sys.lisp - the VAX system instructions: HALT BPT NOP, CHMx and REI, MTPR/MFPR, PROBE, LDPCTX/SVPCTX, the PSW.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Operating System Support Instructions", "Processor
;;;; Registers" and "Process Structure" *(unverified: every fact of this
;;;; file is from memory)*.
;;;;
;;;; REI pops the PC and a PSL and checks the PSL against the current one;
;;;; any of these is a reserved operand fault: a more privileged CUR_MOD,
;;;; PRV_MOD more privileged than CUR_MOD, IS set with CUR_MOD not kernel or
;;;; from a PSL with IS clear, IPL above the current one, an IPL other than
;;;; 0 outside kernel mode, a must-be-zero bit set (21, 15-8, 29-28). The
;;;; new PSL's TP is the popped TP or'd with the current T *(unverified)*.
;;;; After REI, a pending AST is requested: SISR bit 2 when the new
;;;; CUR_MOD is ASTLVL or less privileged and the new IPL is below 2.
;;;;
;;;; The processor registers (MTPR and MFPR, kernel mode only; a number the
;;;; model lacks (model.lisp :iprs) is a reserved operand fault):
;;;;   0-4 KSP ESP SSP USP ISP   8-13 P0BR P0LR P1BR P1LR SBR SLR
;;;;   16 PCBB  17 SCBB  18 IPL  19 ASTLVL  20 SIRR (write)  21 SISR
;;;;   24 ICCS  25 NICR  26 ICR (read)  27 TODR  32-35 RXCS RXDB TXCS TXDB
;;;;   56 MAPEN  57 TBIA (write)  58 TBIS (write)  62 SID (read)
;;;; A read of a write-only register or a write of a read-only one is a
;;;; reserved operand fault. TBIA and TBIS do nothing: no translation
;;;; buffer is kept (mmu.lisp). The console's TXDB keeps the byte written
;;;; for the machine.
;;;;
;;;; The process control block (PCB, at the physical address PCBB): KSP ESP
;;;; SSP USP at 0-12, R0-R11 at 16-60, AP 64, FP 68, PC 72, PSL 76, P0BR
;;;; 80, P0LR 84 (ASTLVL in bits 26-24), P1BR 88, P1LR 92.

(in-package :isa.vax)

(defvax halt () (:doc "HALT: kernel mode only") (kernel-only (raise :halt)))
(defvax nop () (:doc "NOP"))
(defvax bpt () (:doc "BPT: the breakpoint fault") (raise :breakpoint))
(defvax xfc () (:doc "XFC: the customer reserved instruction fault") (raise :customer))
(defvax bugw (code) (:doc "BUGW: reserved to DIGITAL, a reserved instruction fault") (raise :illegal))
(defvax bugl (code) (:doc "BUGL: reserved to DIGITAL, a reserved instruction fault") (raise :illegal))

(defvax movpsl (dst) (:doc "MOVPSL dst.wl") (put dst (reg psl)))

;; BISPSW and BICPSW: the PSW is PSL<15:0>, of which bits 15-8 must be zero
(defvax bispsw (mask)
  (:doc "BISPSW mask.rw")
  (if (/= (bit-field mask 8 8) 0)
      (raise :reserved-operand)
      (set-reg psl (logior (reg psl) mask))))
(defvax bicpsw (mask)
  (:doc "BICPSW mask.rw")
  (if (/= (bit-field mask 8 8) 0)
      (raise :reserved-operand)
      (set-reg psl (logand (reg psl) (lognot mask)))))

;;; ---- change mode and REI --------------------------------------------------------

(defmacro def-chm (name kind)
  `(defvax ,name (code)
     (:doc ,(format nil "~A code.rw: a trap to the mode's handler (exc.lisp)" name))
     (if (= (reg-field psl is) 1)
         (unpredictable +unpred-chm-is+)
         (progn (setf (vax-eparam cpu) (wrap 32 (sext 16 code))) (raise ,kind)))))

(def-chm chmk :chmk) (def-chm chme :chme) (def-chm chms :chms) (def-chm chmu :chmu)

(defvax rei ()
  (:doc "REI: PC and PSL from the stack, checked")
  (let* ((sp (reg r 14)) (pc (rd 32 sp)) (new (rd 32 (wrap 32 (+ sp 4))))
         (old (reg psl))
         (ncur (bit-field new 24 2)) (nprv (bit-field new 22 2)) (nis (bit-at new 26))
         (nipl (bit-field new 16 5)))
    (if (or (< ncur (bit-field old 24 2)) (< nprv ncur)
            (and (= nis 1) (or (/= ncur 0) (= (bit-at old 26) 0)))
            (> nipl (bit-field old 16 5)) (and (/= ncur 0) (/= nipl 0))
            (/= (logand new #x3020FF00) 0))
        (raise :reserved-operand)
        (progn
          (set-reg r 14 (wrap 32 (+ sp 8)))
          (mcall set-psl (logior new (ash (logior (bit-at new 30) (bit-at old 4)) 30)))
          (when (and (>= ncur (vax-astlvl cpu)) (< nipl 2))
            (setf (vax-sisr cpu) (logior (vax-sisr cpu) 4)))
          (branch-to pc)))))

;;; ---- processor registers --------------------------------------------------------------

(defmacro ipr-present (n &environment env)
  `(logbitp ,n ,(vax-iprs (static-value '(model-value :iprs) env))))

(defvax mtpr (src procreg)
  (:doc "MTPR src.rl, procreg.rl")
  (kernel-only
    (if (or (> procreg 63) (not (ipr-present procreg)) (= procreg 26) (= procreg 62))
        (raise :reserved-operand)
        (progn
          (case procreg
            ((0 1 2 3 4) (set-mode-sp procreg src))
            (8 (setf (vax-p0br cpu) src)) (9 (setf (vax-p0lr cpu) (wrap 22 src)))
            (10 (setf (vax-p1br cpu) src)) (11 (setf (vax-p1lr cpu) (wrap 22 src)))
            (12 (setf (vax-sbr cpu) (logand src #xFFFFFFFC))) (13 (setf (vax-slr cpu) (wrap 22 src)))
            (16 (setf (vax-pcbb cpu) (logand src #xFFFFFFFC)))
            (17 (setf (vax-scbb cpu) (logand src #xFFFFFE00)))
            (18 (set-reg-field psl ipl (wrap 5 src)))
            (19 (setf (vax-astlvl cpu) (wrap 3 src)))
            (20 (when (/= (wrap 4 src) 0)
                  (setf (vax-sisr cpu) (logior (vax-sisr cpu) (ash 1 (wrap 4 src))))))
            (21 (setf (vax-sisr cpu) (logand src #xFFFE)))
            (24 (setf (vax-iccs cpu) src)) (25 (setf (vax-nicr cpu) src)) (27 (setf (vax-todr cpu) src))
            (32 (setf (vax-rxcs cpu) src)) (33 (setf (vax-rxdb cpu) src))
            (34 (setf (vax-txcs cpu) src)) (35 (setf (vax-txdb cpu) (wrap 8 src)))
            (56 (setf (vax-mapen cpu) (bit-at src 0)))
            (t nil))
          (set-reg-fields psl n (msb 32 src) z (zbit src) v 0)))))

(defvax mfpr (procreg dst)
  (:doc "MFPR procreg.rl, dst.wl")
  (kernel-only
    (if (or (> procreg 63) (not (ipr-present procreg)) (= procreg 20) (= procreg 57) (= procreg 58))
        (raise :reserved-operand)
        (let ((v (case procreg
                   ((0 1 2 3 4) (mode-sp procreg))
                   (8 (vax-p0br cpu)) (9 (vax-p0lr cpu)) (10 (vax-p1br cpu)) (11 (vax-p1lr cpu))
                   (12 (vax-sbr cpu)) (13 (vax-slr cpu)) (16 (vax-pcbb cpu)) (17 (vax-scbb cpu))
                   (18 (reg-field psl ipl)) (19 (vax-astlvl cpu)) (21 (vax-sisr cpu))
                   (24 (vax-iccs cpu)) (25 (vax-nicr cpu)) (26 (vax-icr cpu)) (27 (vax-todr cpu))
                   (32 (vax-rxcs cpu)) (33 (vax-rxdb cpu)) (34 (vax-txcs cpu)) (35 (vax-txdb cpu))
                   (56 (vax-mapen cpu)) (62 (model-value :sid))
                   (t 0))))
          (put dst v)
          (set-reg-fields psl n (msb 32 v) z (zbit v) v 0)))))

;;; ---- PROBER PROBEW ------------------------------------------------------------------

;; the access of the less privileged of MODE<1:0> and PSL<PRV_MOD> to the
;; first and the last byte; Z 1 when either is not allowed
(defmacro def-probe (name wrt)
  `(defvax ,name (mode len base)
     (:doc ,(format nil "~A mode.rb, len.rw, base.ab" name))
     (let* ((m (max (wrap 2 mode) (reg-field psl prv)))
            (a (mcall probe-ok base m ,wrt)))
       (exit-if-raised)
       (let ((b (mcall probe-ok (wrap 32 (+ base (- len 1) (if (= len 0) 1 0))) m ,wrt)))
         (exit-if-raised)
         (set-reg-fields psl n 0 z (- 1 (logand a b)) v 0)))))

(def-probe prober 0)
(def-probe probew 1)

;;; ---- process context ------------------------------------------------------------------

(defmacro pcb (off) `(wrap 32 (+ (vax-pcbb cpu) ,off)))

(defvax svpctx ()
  (:doc "SVPCTX: the process's registers into its PCB, PC and PSL from the stack")
  (kernel-only
    (let* ((sp (reg r 14)) (pc (rd 32 sp)) (opsl (rd 32 (wrap 32 (+ sp 4)))))
      (set-reg r 14 (wrap 32 (+ sp 8)))
      (phys-wr 32 (pcb 72) pc)
      (phys-wr 32 (pcb 76) opsl)
      (dotimes (i 14) (phys-wr 32 (pcb (+ 16 (* 4 i))) (reg r i)))
      (dotimes (m 4) (phys-wr 32 (pcb (* 4 m)) (mode-sp m)))
      (when (= (reg-field psl is) 0)
        (mcall set-psl (logior (reg psl) (ash 1 26) (if (= (reg-field psl ipl) 0) (ash 1 16) 0)))))))

(defvax ldpctx ()
  (:doc "LDPCTX: the process's registers from its PCB, PSL and PC pushed for REI")
  (kernel-only
    (dotimes (m 4) (set-mode-sp m (phys-rd 32 (pcb (* 4 m)))))
    (dotimes (i 14) (set-reg r i (phys-rd 32 (pcb (+ 16 (* 4 i))))))
    (let ((p0lr (phys-rd 32 (pcb 84))))
      (setf (vax-p0br cpu) (phys-rd 32 (pcb 80)) (vax-p0lr cpu) (wrap 22 p0lr)
            (vax-astlvl cpu) (bit-field p0lr 24 3)
            (vax-p1br cpu) (phys-rd 32 (pcb 88)) (vax-p1lr cpu) (wrap 22 (phys-rd 32 (pcb 92)))))
    (mcall set-psl (logand (reg psl) (lognot (ash 1 26))))
    (push32 (phys-rd 32 (pcb 76)))
    (push32 (phys-rd 32 (pcb 72)))))
