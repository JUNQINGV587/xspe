;;;; flow.lisp - the 680x0 program control: Bcc BRA BSR DBcc Scc, JMP JSR RTS RTR RTD, TRAP TRAPV TRAPcc, NOP ILLEGAL BKPT STOP RESET TAS.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] chapter 4 and 6. A branch is relative to the address of the
;;;; word after the opcode (pc + 2): an 8-bit displacement in the opcode, 0
;;;; for a 16-bit one in the next word, #xFF for a 32-bit one in the next
;;;; two (68020 and later, CPU32; on the 68000 and 68010 #xFF is an 8-bit
;;;; displacement of -1, an odd target that faults when fetched). The
;;;; decoder takes the most specific encoding: Bcc.W and Bcc.L before Bcc.S.
;;;;
;;;; The traps of the instructions (TRAP, TRAPV, TRAPcc, CHK, zero divide)
;;;; are taken after the instruction: their frame holds the next
;;;; instruction's address (exc.lisp).

(in-package :isa.m68k)

;; the address of the word after the opcode
(defmacro pc2 () `(wrap 32 (+ (m68k-pc cpu) 2)))

;; Bcc: T is BRA (bra*), F is BSR (bsr*) [M68000PM] table 3-19 note
(defmacro bcc-body (cc target)
  (case cc
    (0 `(branch-to ,target))
    (1 `(progn (push32 (link-address)) (branch-to ,target)))
    (t `(when (cond-true ,cc) (branch-to ,target)))))

(defmacro def-bcc ()
  `(progn
     ,@(loop for cc from 0 below 16 for c in *conditions*
             for mn = (case cc (0 "bra") (1 "bsr") (t (format nil "b~A" c)))
             append (list
                     `(defm68k ,(m68k-name "~As.rel" mn) (:doc ,(format nil "~:@(~A~).S" mn))
                        (let ((target (wrap 32 (+ (pc2) (sext 8 disp))))) (bcc-body ,cc target)))
                     `(defm68k ,(m68k-name "~Aw.rel" mn) (:doc ,(format nil "~:@(~A~).W" mn))
                        (let ((target (wrap 32 (+ (pc2) (sext 16 (next-word)))))) (bcc-body ,cc target)))
                     `(defm68k ,(m68k-name "~Al.rel" mn) (:doc ,(format nil "~:@(~A~).L (68020 and later, CPU32)" mn))
                        (let ((target (wrap 32 (+ (pc2) (next-long))))) (bcc-body ,cc target)))))))
(def-bcc)

;; DBcc Dn,<label>: if the condition is false, Dn.W - 1, and branch unless it became -1
(defmacro def-dbcc ()
  `(progn
     ,@(loop for cc from 0 below 16 for c in *conditions*
             collect `(defm68k ,(m68k-name "db~A.d.rel" c) (:doc ,(format nil "DB~:@(~A~) Dn,<label>" c))
                        (let ((target (wrap 32 (+ (pc2) (sext 16 (next-word))))))
                          (unless (cond-true ,cc)
                            (let ((n (wrap 16 (- (reg d dy) 1))))
                              (set-dn 16 dy n)
                              (unless (= n #xFFFF) (branch-to target)))))))))
(def-dbcc)

;; Scc <ea>: the byte all ones if the condition is true, else zero
(defmacro def-scc ()
  `(progn
     ,@(loop for cc from 0 below 16 for c in *conditions*
             collect `(defm68k ,(m68k-name "s~A.ea" c) (:doc ,(format nil "S~:@(~A~) <ea>" c))
                        (with-ea (loc ea 1)
                          (loc-write 8 loc (if (cond-true ,cc) #xFF 0)))))))
(def-scc)

;; TRAPcc (68020 and later, CPU32): an optional word or long operand,
;; read and ignored; vector 7 when the condition is true
(defmacro def-trapcc ()
  `(progn
     ,@(loop for cc from 0 below 16 for c in *conditions*
             append (list
                     `(defm68k ,(m68k-name "trap~A" c) (:doc ,(format nil "TRAP~:@(~A~)" c))
                        (when (cond-true ,cc) (raise :trap)))
                     `(defm68k ,(m68k-name "trap~Aw.i" c) (:doc ,(format nil "TRAP~:@(~A~).W #<data>" c))
                        (next-word)
                        (when (cond-true ,cc) (raise :trap)))
                     `(defm68k ,(m68k-name "trap~Al.i" c) (:doc ,(format nil "TRAP~:@(~A~).L #<data>" c))
                        (next-long)
                        (when (cond-true ,cc) (raise :trap)))))))
(def-trapcc)

(defm68k trapv (:doc "TRAPV: vector 7 if V") (when (= (reg-field sr v) 1) (raise :trap)))
(defm68k trap.i (:doc "TRAP #n: vector 32 + n (exc.lisp takes n from the opcode)") (raise :syscall))

(defm68k jmp.ea (:doc "JMP <ea>")
  (with-ea (loc ea 4) (branch-to (ea-address loc))))
(defm68k jsr.ea (:doc "JSR <ea>: push the next instruction's address")
  (with-ea (loc ea 4)
    (push32 (link-address))
    (branch-to (ea-address loc))))
(defm68k rts (:doc "RTS")
  (let ((sp (reg a 7)))
    (let ((to (rd 32 sp)))
      (set-reg a 7 (wrap 32 (+ sp 4)))
      (branch-to to))))
(defm68k rtr (:doc "RTR: the CCR, then the PC, from the stack")
  (let* ((sp (reg a 7)) (ccr (rd 16 sp)) (to (rd 32 (wrap 32 (+ sp 2)))))
    (set-reg a 7 (wrap 32 (+ sp 6)))
    (set-reg sr (logior (logand (reg sr) #xFF00) (logand ccr #x1F)))
    (branch-to to)))
(defm68k rtd.i (:doc "RTD #<displacement> (68010 and later): RTS, then SP + displacement")
  (let* ((disp (sext 16 (next-word))) (sp (reg a 7)) (to (rd 32 sp)))
    (set-reg a 7 (wrap 32 (+ sp 4 disp)))
    (branch-to to)))

(defm68k nop (:doc "NOP") nil)
(defm68k illegal (:doc "ILLEGAL: vector 4") (raise :illegal))

;; BKPT #n (68010 and later): a breakpoint acknowledge cycle; a system
;; that answers it with no instruction (none is modelled) makes it an
;; illegal instruction [M68000PM] "BKPT"
(defm68k bkpt.i (:doc "BKPT #n") (raise :breakpoint))

;; STOP #<data>: SR loaded, then the processor waits for an interrupt
;; (or a trace: T set by the new SR traces the STOP) [M68000PM] "STOP"
(defm68k stop.i (:doc "STOP #<data> (privileged)")
  (supervisor-only
    (let ((v (next-word)))
      (mcall set-sr v)
      (setf (m68k-stop cpu) 1))))

;; LPSTOP #<data> (CPU32, 68060): STOP with the low-power mode; the power
;; mode is not state of the processor's programming model
(defm68k lpstop.i (:doc "LPSTOP #<data> (privileged)")
  (supervisor-only
    (let ((v (next-word)))
      (mcall set-sr v)
      (setf (m68k-stop cpu) 1))))

;; RESET: the RESET line asserted for the external devices; the processor's
;; own state is unchanged. The machine sees the count (m68k-resets)
(defm68k reset (:doc "RESET (privileged)")
  (supervisor-only
    (setf (m68k-resets cpu) (wrap 32 (+ (m68k-resets cpu) 1)))))

;; TAS <ea>: test the byte, then set its bit 7 (one indivisible cycle)
(defm68k tas.ea (:doc "TAS <ea>")
  (with-ea (loc ea 1)
    (let ((v (loc-read 8 loc)))
      (ccr-logic 8 v)
      (loc-write 8 loc (logior v #x80)))))

;;; Instructions that are not described yet: refused (state.lisp,
;;; :not-described), the reason in m68k-refused.

;; CALLM/RTM (68020 only): module calls through a module descriptor, its
;; access levels the 68851's; not described yet
(defm68k callm.i.ea (:doc "CALLM #<data>,<ea> (68020): refused")
  (refuse +refused-callm+))
(defm68k rtm.r (:doc "RTM Rn (68020): refused")
  (refuse +refused-callm+))

;; BGND (CPU32): background debug mode when it is enabled, else an
;; illegal instruction; the debug port that enables it is the machine's
;; and is not described: refused
(defm68k bgnd (:doc "BGND (CPU32): refused")
  (refuse +refused-bdm+))

;; HALT (68060): the halted state, which the debug pipe control mode and
;; the PCR decide; not described yet
(defm68k halt (:doc "HALT (68060, privileged): refused")
  (supervisor-only (refuse +refused-halt+)))
