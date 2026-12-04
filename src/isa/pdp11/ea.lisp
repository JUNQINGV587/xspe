;;;; ea.lisp - the PDP-11's eight addressing modes, with the PC's and the SP's, as one description.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] 3 *(unverified: the chapter's numbers)*. An operand
;;;; specifier is six bits, the mode (5-3) and the register (2-0):
;;;;
;;;;   0 R      1 (R)      2 (R)+     3 @(R)+
;;;;   4 -(R)   5 @-(R)    6 X(R)     7 @X(R)
;;;;
;;;; With R7 the same modes are the PC's: 27 #n (immediate), 37 @#a
;;;; (absolute), 67 a (relative), 77 @a (relative deferred). An operand's
;;;; location is computed once (M-OPERAND, a function per model: its
;;;; index words, its deferred reads) as a LOC,
;;;;
;;;;   bit 23      1 a register (bits 2-0 its number)
;;;;   bits 21-16  else the address space (state.lisp), bits 15-0 the
;;;;               virtual address
;;;;
;;;; which (loc-read sz loc) and (loc-write sz loc v) read and write, so
;;;; that a read-modify-write instruction computes its address once.
;;;;
;;;; (R)+ and -(R) step by the operand's bytes: 1 for a byte instruction,
;;;; but 2 for R6 and R7, which stay even; 2 for a word; the FP11's 4 or 8,
;;;; but 2 for R7 (an immediate is one word). The deferred modes 3 and 5
;;;; step by 2 (the pointer). The index word of modes 6 and 7 is the next
;;;; word of the instruction stream, the PC then past it.
;;;;
;;;; I and D space [SIMH] GeteaW's table: the instruction stream (the
;;;; immediate of 27, the address of 37, the index word of 6x and 7x) is
;;;; in I space, every operand and every pointer of a deferred mode in D
;;;; space; (R7), (R7)+ and -(R7) are in I space.
;;;;
;;;; MMR1 records each change of a register but R7 (mmu.lisp); an
;;;; autodecrement of R6 in kernel mode is checked against the stack
;;;; limit (state.lisp).

(in-package :isa.pdp11)

(defmacro loc-reg-p (loc) `(= (bit-at ,loc 23) 1))
(defmacro loc-space (loc) `(bit-field ,loc 16 6))
(defmacro loc-va (loc) `(wrap 16 ,loc))
(defmacro make-loc-mem (sp va) `(logior (ash ,sp 16) (wrap 16 ,va)))
(defmacro make-loc-reg (r) `(logior #x800000 ,r))

;; the location of the operand SPEC whose (R)+ and -(R) step by BYTES
;; (header) -> a LOC
(defpdpfn (operand (unsigned-byte 24)) ((spec (unsigned-byte 6)) (bytes (unsigned-byte 8)))
  (let* ((rn (bit-field spec 0 3)) (mode (bit-field spec 3 3))
         (sp (if (= rn 7) (space-i) (space-d)))
         (step (cond ((= rn 7) 2) ((and (= rn 6) (= bytes 1)) 2) (t bytes))))
    (case mode
      (0 (make-loc-reg rn))
      (1 (make-loc-mem sp (reg r rn)))
      (2 (let ((a (reg r rn)))
           (set-reg r rn (wrap 16 (+ a step)))
           (mmr1-note rn step)
           (make-loc-mem sp a)))
      (3 (let ((a (reg r rn)))
           (set-reg r rn (wrap 16 (+ a 2)))
           (mmr1-note rn 2)
           (make-loc-mem (space-d) (rdw a sp))))
      (4 (let ((a (wrap 16 (- (reg r rn) step))))
           (set-reg r rn a)
           (mmr1-note rn (- step))
           (when (= rn 6) (stack-check a))
           (make-loc-mem sp a)))
      (5 (let ((a (wrap 16 (- (reg r rn) 2))))
           (set-reg r rn a)
           (mmr1-note rn -2)
           (when (= rn 6) (stack-check a))
           (make-loc-mem (space-d) (rdw a sp))))
      (6 (let ((x (fetch-word)))
           (make-loc-mem (space-d) (+ (reg r rn) x))))
      (t (let ((x (fetch-word)))
           (make-loc-mem (space-d) (rdw (+ (reg r rn) x) (space-d))))))))

;; the operand SPEC of a SZ-bit (8 or 16) instruction: its LOC bound to
;; LOC in BODY, the body left when it raised
(defmacro with-operand ((loc spec sz) &body body)
  `(let ((,loc (mcall operand ,spec ,(/ sz 8))))
     (exit-if-raised)
     ,@body))

;; the SZ-bit value at LOC: a register's low byte for a byte
(defmacro loc-read (sz loc)
  `(if (loc-reg-p ,loc)
       (wrap ,sz (reg r (wrap 3 ,loc)))
       ,(if (= sz 8)
            `(rdb (loc-va ,loc) (loc-space ,loc))
            `(rdw (loc-va ,loc) (loc-space ,loc)))))

;; write the SZ-bit V at LOC: a byte to a register replaces its low byte
;; only [PDP11AH] 4.? *(unverified)* (MOVB's own sign extension is MOVB's);
;; a write of R7 is a jump
(defmacro loc-write (sz loc v)
  `(let ((x ,v))
     (if (loc-reg-p ,loc)
         (let ((rn (wrap 3 ,loc)))
           (set-gpr rn ,(if (= sz 8) `(logior (logand (reg r rn) #xFF00) (wrap 8 x)) `(wrap 16 x))))
         ,(if (= sz 8)
              `(wrb (loc-va ,loc) (loc-space ,loc) x)
              `(wrw (loc-va ,loc) (loc-space ,loc) x)))))

;; R <- V; R7 is the PC, a write of it a jump
(defmacro set-gpr (rn v)
  `(let ((g ,rn) (y ,v))
     (if (= g 7) (branch-to y) (set-reg r g y))))

;; the address of a control operand (JMP, JSR): the operand's virtual address
(defmacro loc-address (loc) `(loc-va ,loc))
