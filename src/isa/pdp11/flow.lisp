;;;; flow.lisp - the PDP-11's branches, jumps and subroutines, trap instructions, RTI/RTT, and the processor control instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] 4 *(unverified: the section numbers)*, each instruction's
;;;; page; [SIMH] pdp11_cpu.c for what the models do differently
;;;; (model.lisp). A branch's offset is a signed word count from the
;;;; updated PC (state.lisp, :rel-base :npc).

(in-package :isa.pdp11)

;;; ---- branches -------------------------------------------------------------------

(defmacro defbranch (name doc test)
  `(defpdp11 ,name (:doc ,doc)
     (when ,test (branch-to (pc-rel (* 2 (sext 8 off)))))))

(defmacro flag-set-p (f) `(= (reg-field psw ,f) 1))

(defbranch br "BR: always" t)
(defbranch bne "BNE: Z = 0" (not (flag-set-p z)))
(defbranch beq "BEQ: Z = 1" (flag-set-p z))
(defbranch bge "BGE: N xor V = 0" (= (reg-field psw n) (reg-field psw v)))
(defbranch blt "BLT: N xor V = 1" (/= (reg-field psw n) (reg-field psw v)))
(defbranch bgt "BGT: Z or (N xor V) = 0" (and (not (flag-set-p z)) (= (reg-field psw n) (reg-field psw v))))
(defbranch ble "BLE: Z or (N xor V) = 1" (or (flag-set-p z) (/= (reg-field psw n) (reg-field psw v))))
(defbranch bpl "BPL: N = 0" (not (flag-set-p n)))
(defbranch bmi "BMI: N = 1" (flag-set-p n))
(defbranch bhi "BHI: C = 0 and Z = 0" (and (not (flag-set-p c)) (not (flag-set-p z))))
(defbranch blos "BLOS: C or Z = 1" (or (flag-set-p c) (flag-set-p z)))
(defbranch bvc "BVC: V = 0" (not (flag-set-p v)))
(defbranch bvs "BVS: V = 1" (flag-set-p v))
(defbranch bcc "BCC (BHIS): C = 0" (not (flag-set-p c)))
(defbranch bcs "BCS (BLO): C = 1" (flag-set-p c))

(defpdp11 sob (:doc "SOB R,off: R <- R - 1; unless 0, PC <- PC - 2 * off")
  (let ((x (wrap 16 (- (reg-n r) 1))))
    (set-reg-n r x)
    (when (/= x 0) (branch-to (pc-rel (- (* 2 off)))))))

;;; ---- jumps and subroutines ------------------------------------------------------

;; JMP or JSR to a register: the model's trap (model.lisp :jmp-reg-vector)
(defmacro jmp-reg-trap (&environment env)
  (if (= (env-model-prop env :jmp-reg-vector) 4) `(raise :privileged) `(raise :illegal)))

(defpdp11 jmp (:doc "JMP dst: PC <- the destination's address; mode 0 traps")
  (if (< dd 8)
      (jmp-reg-trap)
      (with-operand (d dd 16) (branch-to (loc-address d)))))

(defpdp11 jsr (:doc "JSR R,dst: -(SP) <- R, R <- PC, PC <- the destination's address")
  (if (< dd 8)
      (jmp-reg-trap)
      (with-operand (d dd 16)
        (let ((to (loc-address d)))
          (push-word (reg-n r))
          (set-reg-n r (reg-n 7))
          (branch-to to)))))

(defpdp11 rts (:doc "RTS R: PC <- R, R <- (SP)+")
  (let* ((sp (reg-n 6)) (v (rdw sp (space-d))))
    (branch-to (reg-n r))
    (unless (= r 6) (set-reg-n 6 (wrap 16 (+ sp 2))))
    (set-reg-n r v)))

(defpdp11 mark (:doc "MARK n: SP <- PC + 2n, PC <- R5, R5 <- (SP)+")
  (let* ((a (wrap 16 (+ (reg-n 7) (* 2 n)))) (v (rdw a (space-d))))
    (branch-to (reg-n 5))
    (set-reg-n 5 v)
    (set-reg-n 6 (wrap 16 (+ a 2)))))

;;; ---- trap instructions ----------------------------------------------------------

(defpdp11 bpt (:doc "BPT: trap through 14") (raise :breakpoint))
(defpdp11 iot (:doc "IOT: trap through 20") (raise :iot))
(defpdp11 emt (:doc "EMT n: trap through 30 (n is the handler's to read)") (raise :emt))
(defpdp11 sys (:doc "TRAP n: trap through 34") (raise :syscall))

;; RTI and RTT: PC and PSW popped. Outside kernel mode the PSW is
;; protected: the modes and the register set can only be raised (OR'd)
;; and the priority is kept [SIMH] put_PSW. RTI that sets T traps at once
;; (the trace of the next instruction for RTT) [PDP11AH] 4.? "RTT"
;; *(unverified)*.
(defmacro return-from-interrupt (rti)
  `(let* ((sp (reg-n 6)) (npc (rdw sp (space-d))) (npsw (rdw (+ sp 2) (space-d))))
     (set-reg-n 6 (wrap 16 (+ sp 4)))
     (mcall set-psw (if (kernel-p)
                        npsw
                        (logior (logand npsw (lognot #o174340))
                                (logand (reg psw) #o174340)
                                (logand npsw #o174000))))
     (branch-to npc)
     ,@(when rti '((when (= (reg-field psw tbit) 1) (request-trap +exc-trc+))))))

(defpdp11 rti (:doc "RTI: PC <- (SP)+, PSW <- (SP)+") (return-from-interrupt t))
(defpdp11 rtt (:doc "RTT: RTI without the trace trap before the next instruction") (return-from-interrupt nil))

;;; ---- processor control ----------------------------------------------------------

;; HALT outside kernel mode: a trap to 4 (:halt-trap) or a reserved instruction
(defpdp11 halt (:doc "HALT: the processor stops (kernel mode)")
  (if (kernel-p)
      (setf (pdp11-stop cpu) 2)
      (feature-case (:halt-trap (raise :privileged)) (t (raise :illegal)))))

(defpdp11 wait (:doc "WAIT: wait for an interrupt") (setf (pdp11-stop cpu) 1))

;; RESET in kernel mode: the bus's INIT (the machine resets its devices:
;; resets counts them), and the processor's registers that INIT clears
;; [SIMH] (RESET); outside kernel mode nothing
(defpdp11 reset (:doc "RESET: INIT on the bus (kernel mode)")
  (when (kernel-p)
    (setf (pdp11-resets cpu) (wrap 32 (+ (pdp11-resets cpu) 1)))
    (set-reg mmr0 0)
    (set-reg mmr3 0)
    (set-reg pirq 0)
    (set-reg stklim 0)))

(defpdp11 spl (:doc "SPL n: priority <- n (kernel mode)")
  (when (kernel-p) (set-reg-field psw pri n)))

(defpdp11 mfpt (:doc "MFPT: R0 <- the processor type")
  (set-reg-n 0 (model-value :mfpt)))

;; the condition code operators 000240-000277: bit 4 set or clear, bits
;; 3-0 the flags N Z V C (NOP is 000240, CCC 000257, SCC 000277)
(defmacro defccop (name)
  (let* ((m (find-if (lambda (e) (eq (first e) name)) *pdp11-encodings*))
         (w (parse-integer (remove #\Space (second m)) :radix 2))
         (on (ldb (byte 1 4) w)) (bits (logand w 15))
         (fl (loop for (f b) in '((n 3) (z 2) (v 1) (c 0))
                   when (logbitp b bits) append (list f on))))
    `(defpdp11 ,name (:doc ,(format nil "~:@(~A~): the flags ~A ~A" name (if (= on 1) "set" "cleared")
                                   (if fl (format nil "~{~A~^ ~}" (loop for (f) on fl by #'cddr collect f)) "none")))
       ,@(when fl `((set-reg-fields psw ,@fl))))))

(defmacro defccops (&rest names) `(progn ,@(mapcar (lambda (n) `(defccop ,n)) names)))
(defccops nop clc clv cl-3 clz cl-5 cl-6 cl-7 cln cl-9 cl-a cl-b cl-c cl-d cl-e ccc
          se-0 sec sev se-3 sez se-5 se-6 se-7 sen se-9 se-a se-b se-c se-d se-e scc)

;;; ---- the PSW and the previous mode's spaces -------------------------------------

;; MTPS src: PSW bits 7-5 and 3-0 from the byte, T kept; outside kernel
;; mode the priority is kept [PDP11AH] 4.? "MTPS" *(unverified)*
(defpdp11 mtps (:doc "MTPS src: the PSW's low byte but T <- src")
  (with-operand (d dd 8)
    (let ((x (loc-read 8 d)))
      (mcall set-psw (logior (logand (reg psw) (if (kernel-p) #o177420 #o177760))
                             (logand x (if (kernel-p) #o357 #o17)))))))

(defpdp11 mfps (:doc "MFPS dst: dst <- the PSW's low byte (to a register sign-extended); N Z, V 0")
  (with-operand (d dd 8)
    (let ((x (wrap 8 (reg psw))))
      (if (loc-reg-p d)
          (set-reg-n (loc-rn d) (wrap 16 (sext 8 x)))
          (loc-write 8 d x))
      (set-reg-fields psw n (bit-at x 7) z (zero-p x) v 0))))

;; MFPI and MFPD: a word of the previous mode's I or D space (R6: its
;; stack pointer) pushed on the current stack; in user mode with a
;; previous mode of user, MFPI reads D space [SIMH] (MFPI). MTPI and MTPD:
;; popped, written there. Not on the LSI-11 (:mxpy).
(defmacro move-from-previous (d-space)
  `(feature-case
     (:mxpy
      (let ((pm (reg-field psw pm)))
        (with-operand (d dd 16)
          (let ((x (if (loc-reg-p d)
                       (let ((rn (loc-rn d))) (if (= rn 6) (mode-sp pm) (reg-n rn)))
                       (rdw (loc-va d) ,(if d-space
                                            `(space-d-of pm)
                                            `(if (and (= pm +user+) (= (cur-mode) +user+))
                                                 (space-d-of pm) (space-of pm 0)))))))
            (set-reg-fields psw n (sign-of 16 x) z (zero-p x) v 0)
            (push-word x)))))
     (t (raise :illegal))))

(defmacro move-to-previous (d-space)
  `(feature-case
     (:mxpy
      (let* ((pm (reg-field psw pm)) (sp (reg-n 6)) (x (rdw sp (space-d))))
        (set-reg-n 6 (wrap 16 (+ sp 2)))
        (note-reg-change 6 2)
        (with-operand (d dd 16)
          (set-reg-fields psw n (sign-of 16 x) z (zero-p x) v 0)
          (if (loc-reg-p d)
              (let ((rn (loc-rn d))) (if (= rn 6) (set-mode-sp pm x) (set-reg-n rn x)))
              (wrw (loc-va d) ,(if d-space `(space-d-of pm) `(space-of pm 0)) x)))))
     (t (raise :illegal))))

;; the D space of MODE (its I space on a model without D space)
(defmacro space-d-of (mode &environment env)
  (if (member (env-model-prop env :mmu) '(:kt11c :kt11c22 :kdj11))
      `(mcall dspace ,mode)
      `(space-of ,mode 0)))

(defpdp11 mfpi (:doc "MFPI src: -(SP) <- the previous mode's I space word") (move-from-previous nil))
(defpdp11 mfpd (:doc "MFPD src: -(SP) <- the previous mode's D space word") (move-from-previous t))
(defpdp11 mtpi (:doc "MTPI dst: the previous mode's I space word <- (SP)+") (move-to-previous nil))
(defpdp11 mtpd (:doc "MTPD dst: the previous mode's D space word <- (SP)+") (move-to-previous t))

;; CSM (the J-11), as [PDP11AH] Table 5-1 "CSM" gives it (the maintainer
;; chose the handbook): with MMR3 bit 3 set and outside kernel mode, the
;; supervisor SP takes the current SP; the PSW with its condition codes
;; cleared, the PC and the word the operand addresses are pushed on it
;; (supervisor D space); the PSW's previous mode takes the current mode,
;; its current mode supervisor, T 0; the PC the word at 10 "in Supervisor
;; space" (I space, as [SIMH]); else a trap to 10. The operand is read in
;; the calling mode *(unverified: the handbook lists "-(SP) <- (dst)"
;; after the mode change)*. [SIMH] agrees. The word at 10 is read before
;; anything is written, so that an abort leaves the state as it was.
(defpdp11 csm (:doc "CSM src: call supervisor mode")
  (if (and (= (bit-at (reg mmr3) 3) 1) (not (kernel-p)))
      (with-operand (d dd 16)
        (let* ((x (loc-read 16 d)) (sp (reg-n 6)) (ssp (space-d-of +super+))
               (opsw (logand (reg psw) (lognot 15))) (cm (cur-mode))
               (npc (rdw #o10 (space-of +super+ 0))))
          (wrw (- sp 2) ssp opsw)
          (wrw (- sp 4) ssp (reg-n 7))
          (wrw (- sp 6) ssp x)
          (mcall set-psw (logior (logand opsw (lognot #o170020)) (ash +super+ 14) (ash cm 12)))
          (set-reg-n 6 (wrap 16 (- sp 6)))
          (branch-to npc)))
      (raise :illegal)))

;; TSTSET and WRTLCK (the J-11's interlocked operations): a memory
;; destination only, else a reserved instruction [SIMH]
(defpdp11 tstset (:doc "TSTSET dst: R0 <- dst, dst <- dst | 1; N Z, V 0, C the old bit 0")
  (if (< dd 8)
      (raise :illegal)
      (with-operand (d dd 16)
        (let ((x (loc-read 16 d)))
          (set-reg-fields psw n (sign-of 16 x) z (zero-p x) v 0 c (bit-at x 0))
          (set-reg-n 0 x)
          (loc-write 16 d (logior x 1))))))

(defpdp11 wrtlck (:doc "WRTLCK dst: dst <- R0; N Z of R0, V 0")
  (if (< dd 8)
      (raise :illegal)
      (with-operand (d dd 16)
        (let ((x (reg-n 0)))
          (set-reg-fields psw n (sign-of 16 x) z (zero-p x) v 0)
          (loc-write 16 d x)))))
