;;;; exc.lisp - PDP-11 traps and interrupts: the requests in priority order, the vectors, the entry sequence.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] 8 *(unverified: the chapter's numbers)*, [SIMH] pdp11_cpu.c
;;;; (the trap tables trap_vec, trap_clear, trap_load_mmr2, and "Process a
;;;; trap or interrupt").
;;;;
;;;; A raise of an instruction, and a trap an instruction requests without
;;;; stopping (the yellow zone, an MMU trap, the T bit), is a bit of treq
;;;; (state.lisp's codes - 1). Before the next instruction the step serves
;;;; the request of highest priority: the red zone, the odd address, the
;;;; bus error, the MMU, parity, the instruction traps (HALT/JMP R to 4,
;;;; reserved 10, BPT 14, IOT 20, EMT 30, TRAP 34), the T bit 14, the
;;;; yellow zone 4, power fail 24, the floating point 244; then an
;;;; interrupt whose level is above the priority: the bus request the
;;;; machine asserts (irq, its vector ivec; accepting it clears irq, the
;;;; machine's acknowledge) or PIRQ's highest request (vector 240). Serving
;;;; a trap clears the requests trap_clear names (an abort clears the
;;;; pending T bit trap and the traps below it).
;;;;
;;;; The entry: the new PC and PSW read from the vector in kernel D space
;;;; (the PSW cut to the model's bits); the old PSW and PC pushed on the
;;;; stack of the new PSW's mode, in its D space; the new PSW with the
;;;; previous mode the old current mode; R6 that stack; the PC the new
;;;; one. In kernel mode the new SP is checked against the stack limit
;;;; (not for the stack traps themselves). On the 11/45 and 11/70
;;;; (:mmu-traps) MMR1 is cleared and, but for the instruction traps,
;;;; MMR2 takes the vector, while the MMU is not frozen.
;;;;
;;;; An abort while the old PSW and PC are pushed on the kernel stack is a
;;;; red zone abort: the kernel SP is set to 4 and the red zone trap
;;;; served [SIMH]. An abort while the vector is read, or while a stack of
;;;; another mode is pushed, is refused (+refused-nested+): the step stops.

(in-package :isa.pdp11)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *trap-vectors* '(#o4 #o4 #o4 #o250 #o114 #o4 #o10 #o14 #o20 #o30 #o34 #o14 #o4 #o24 #o244)
    "the vector of trap i (a +exc-...+ code - 1)")
  ;; the requests serving trap i clears, as bit masks (header)
  (defparameter *trap-clears*
    (let ((red 0) (odd 1) (nxm 2) (mme 3) (par 4) (trc 11) (yel 12))
      (flet ((m (&rest bits) (reduce #'logior (mapcar (lambda (b) (ash 1 b)) bits))))
        (list (m red odd nxm par yel trc mme) (m odd nxm par yel trc mme) (m nxm par yel trc mme)
              (m mme par yel trc) (m par yel trc)
              (m 5 trc) (m 6 trc) (m 7 trc) (m 8 trc) (m 9 trc) (m 10 trc)
              (m trc) (m yel) (m 13) (m 14)))))
  (defparameter *trap-load-mmr2* '(1 1 1 1 1 0 0 0 0 0 0 1 1 1 1)
    "1 when serving trap i loads MMR2 with its vector (:mmu-traps)"))

(defmacro trap-table (table i)
  `(case ,i ,@(loop for v in (symbol-value table) for k from 0 collect `(,k ,v)) (t 0)))

;; the PIRQ level requested (0 none): PIRQ bits 7-5 (mmu.lisp's pirq-value)
(defmacro pirq-level (&environment env)
  (if (env-model-has env :pirq) `(bit-field (reg pirq) 5 3) 0))

;; the entry through VEC: TRAPNUM the trap served (15 an interrupt)
(defpdpfn enter-trap ((vec (unsigned-byte 16)) (trapnum (unsigned-byte 8)))
  (let ((opsw (reg psw)) (opc (pdp11-pc cpu)) (ocm (cur-mode)))
    (when (and (model-has :mmu-traps) (mm-update-p))
      (set-reg mmr1 0)
      (when (or (>= trapnum 15) (= (trap-table *trap-load-mmr2* trapnum) 1))
        (set-reg mmr2 vec)))
    ;; the red zone: the kernel SP is 4 before the pushes [SIMH]
    (when (= trapnum 0) (set-mode-sp +kernel+ 4))
    (let* ((kd (space-d-of +kernel+))
           (npc (rdw vec kd))
           (npsw (logand (rdw (+ vec 2) kd) (model-value :psw-mask)))
           (nm (bit-field npsw 14 2))
           (sp (mode-sp nm))
           (ds (space-d-of nm)))
      ;; the pushes: an abort here is the red zone (kernel) or refused
      (mcall write16 (wrap 16 (- sp 2)) ds opsw)
      (when (= (pdp11-exc cpu) 0)
        (mcall write16 (wrap 16 (- sp 4)) ds opc))
      (if (/= (pdp11-exc cpu) 0)
          (progn
            (setf (pdp11-exc cpu) 0)
            (if (= nm +kernel+)
                (progn
                  (set-mode-sp +kernel+ 4)
                  (setf (pdp11-treq cpu)
                        (logior (logand (pdp11-treq cpu) (lognot (trap-table *trap-clears* 0))) 1)))
                (setf (pdp11-refused cpu) +refused-nested+ (pdp11-stop cpu) 3)))
          (progn
            (mcall set-psw (logior (logand npsw (lognot #o30000)) (ash ocm 12)))
            (set-reg-n 6 (wrap 16 (- sp 4)))
            (setf (pdp11-npc cpu) npc (pdp11-pc cpu) npc)
            ;; (a block of its own: a raise there leaves the check only)
            (when (and (/= trapnum 0) (/= trapnum 12))
              (block pdp11-sem (stack-check (reg-n 6))))
            ;; a red zone abort of that check: served next (its SP is 4)
            (when (/= (pdp11-exc cpu) 0)
              (setf (pdp11-exc cpu) 0)
              (request-trap +exc-red+))))))
  0)

;; serve the request of highest priority, else an interrupt above the
;; priority; -> 1 when one was taken (header)
(defpdpfn (serve (unsigned-byte 8)) ()
  (let ((t-req (logand (pdp11-treq cpu) #x7FFF)))
    (if (/= t-req 0)
        (let ((i (1- (integer-length (logand t-req (- t-req))))))
          (setf (pdp11-treq cpu) (logand (pdp11-treq cpu) (lognot (trap-table *trap-clears* i))))
          (setf (pdp11-stop cpu) 0)
          (mcall enter-trap (trap-table *trap-vectors* i) i)
          (when (/= (pdp11-exc cpu) 0)
            (setf (pdp11-exc cpu) 0 (pdp11-refused cpu) +refused-nested+ (pdp11-stop cpu) 3))
          1)
        (let ((pri (reg-field psw pri)) (lvl (pdp11-irq cpu)) (pl (pirq-level)))
          (cond
            ((and (> lvl pri) (>= lvl pl))
             (setf (pdp11-irq cpu) 0 (pdp11-stop cpu) 0)
             (mcall enter-trap (pdp11-ivec cpu) 15)
             1)
            ((> pl pri)
             (setf (pdp11-stop cpu) 0)
             (mcall enter-trap #o240 15)
             1)
            (t 0))))))
