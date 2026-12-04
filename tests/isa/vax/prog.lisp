;;;; prog.lisp - a VAX program, assembled by vax-assemble, run by every model (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program (ours), in kernel mode on the interrupt stack, then on
;;;; the kernel stack and in user mode. Each part stores its result in a
;;;; slot; the breakpoint handler at the end loads the slots into R0-R12
;;;; and halts:
;;;;   R0  a loop: 10 + 9 + ... + 1 = 55 (SOBGTR)
;;;;   R1  CALLS of a procedure that adds its two arguments (7 + 5 = 12)
;;;;   R2  CASEL of 2 into a table of three (32)
;;;;   R3  EXTZV of bits 4-11 of #x12345678 (#x67)
;;;;   R4  MOVC3 of "vax!" then CMPC3 of it (R0 left 0), or the opcode the
;;;;       emulation exception stacked (MicroVAX II: CMPC3 is #x29)
;;;;   R5  ADDP4 of two packed decimals then CVTPL (123 + 456 = 579), or
;;;;       on the subsets the last opcode the emulation exception stacked
;;;;       (CVTPL, #x36)
;;;;   R6  F: (1 + 2) / 3 * 120 as F, then to H, times 7 and divided by 7
;;;;       there, then CVTRHL (120); without H (MicroVAX II, NVAX) the
;;;;       reserved instruction fault, whose handler marks #x10 and goes on
;;;;       after the H part
;;;;   R7  the integer overflow trap's type code (1), PSL<IV> set by BISPSW
;;;;   R8  memory management on (S0 and P0 tables, identity): MOVC3 of 8
;;;;       bytes from the end of a valid page into one whose PTE is
;;;;       invalid takes TNV, the handler validates it and REI runs the
;;;;       MOVC3 again: the second longword moved (#xCAFE)
;;;;   R9  the TNV fault parameter (0: a read), plus #x100 when the
;;;;       stacked PSL has FPD set (an LLE build: the MOVC3 had moved the
;;;;       first 4 bytes and goes on from R0-R5; an HLE build runs it whole
;;;;       after translating both pages, so no FPD), plus the first
;;;;       longword moved (#x12345678)
;;;;   R10 a software interrupt at IPL 3 requested by MTPR to SIRR, taken
;;;;       when MTPR lowers IPL: the handler's mark (#x33)
;;;;   R11 a CHMK from user mode: its code (9)
;;;;   R12 the PSL the CHMK handler saw (CUR kernel, PRV user)
;;;;   R13 the arithmetic exception's type of a MULF2 that overflows: the
;;;;       fault (8), or the trap (3) on vax780e; the handler clears the
;;;;       operand, so that the faulting MULF2 runs again
;;;; Every model gives these registers but R4 and R5, which follow the
;;;; subsets (model.lisp), and R13, which follows :float-errors.

(in-package :isa.vax)

(defconstant +org+ #x1000)
(defparameter *prog*
  (coerce
   (vax-assemble
    '((mtpr (imm #x400) 17)                          ; SCBB
      (moval (pcrel h-ovf) (abs #x434))              ; arithmetic
      (moval (pcrel h-tnv) (abs #x424))              ; translation not valid
      (moval (pcrel h-bpt) (abs #x42C))              ; breakpoint
      (moval (pcrel h-chmk) (abs #x440))             ; CHMK
      (moval (pcrel h-sw3) (abs #x48C))              ; software interrupt 3
      (moval (pcrel h-emu) (abs #x4C8))              ; emulation
      (moval (pcrel h-ri) (abs #x410))               ; reserved instruction
      (mtpr (imm #x6000) 0)                          ; KSP
      (mtpr (imm #x7000) 3)                          ; USP
      ;; R0: a loop
      (movl 10 (r 0)) (clrl (r 1))
      top (addl2 (r 0) (r 1)) (sobgtr (r 0) top) (movl (r 1) (pcrel v0))
      ;; R1: CALLS
      (pushl 7) (pushl 5) (calls 2 (pcrel sum)) (movl (r 0) (pcrel v1))
      ;; R2: CASEL
      (casel 2 0 2) (casetab c0 c1 c2) (movl 99 (pcrel v2)) (brb cdone)
      c0 (movl 30 (pcrel v2)) (brb cdone)
      c1 (movl 31 (pcrel v2)) (brb cdone)
      c2 (movl 32 (pcrel v2))
      cdone (movl (imm #x12345678) (r 4)) (extzv 4 8 (r 4) (pcrel v3))
      ;; R4: strings
      (movc3 4 (pcrel s1) (pcrel buf)) (cmpc3 4 (pcrel s1) (pcrel buf)) (movl (r 0) (pcrel v4))
      (tstl (pcrel emu)) (beql nos) (movl (pcrel emu) (pcrel v4)) (clrl (pcrel emu)) nos
      ;; R5: decimal
      (addp4 3 (pcrel pk1) 3 (pcrel pk2)) (cvtpl 3 (pcrel pk2) (pcrel v5))
      (tstl (pcrel emu)) (beql nod) (movl (pcrel emu) (pcrel v5)) (clrl (pcrel emu)) nod
      ;; R6: F
      (addf3 (lit 8) (lit 16) (r 7)) (divf2 (lit 20) (r 7)) (mulf2 (lit 63) (r 7))
      (cvtfh (r 7) (pcrel hx)) (cvtlh 7 (pcrel hy)) (mulh2 (pcrel hy) (pcrel hx)) (divh2 (pcrel hy) (pcrel hx))
      (cvtrhl (pcrel hx) (pcrel v6)) hdone
      ;; R13: a floating overflow, a fault or a trap as the model takes it
      (movl (imm #x7FFF) (r 10)) (mulf2 (r 10) (r 10)) (movl (pcrel v7) (pcrel v13))
      ;; R7: the integer overflow trap
      (bispsw (imm #x20)) (movl (imm #x7FFFFFFF) (r 8)) (incl (r 8)) (bicpsw (imm #x20))
      ;; R8 R9: memory management, the S0 table at #x8000 and the P0 table at #x9000
      (movl (imm #x8000) (r 0)) (clrl (r 1))
      s0loop (bisl3 (imm #xA0000000) (r 1) (inc 0)) (aoblss 128 (r 1) s0loop)
      (bicl2 (imm #x80000000) (abs #x8190))         ; S0 page 100 invalid
      (movl (imm #xCAFE) (abs #xC800))              ; its data (physical)
      (movl (imm #x9000) (r 0)) (clrl (r 1))
      p0loop (bisl3 (imm #xA0000000) (r 1) (inc 0)) (aoblss 128 (r 1) p0loop)
      (mtpr (imm #x8000) 12) (mtpr 128 13)           ; SBR SLR
      (mtpr (imm #x80009000) 8) (mtpr 128 9)         ; P0BR P0LR
      (mtpr 1 56)                                    ; MAPEN
      (movl (imm #x12345678) (abs #xC7FC))          ; the last longword of page 99
      (movc3 8 (abs #x8000C7FC) (pcrel mv))          ; across into page 100
      (movl (pcrel mv2) (pcrel v8)) (addl2 (pcrel mv) (pcrel v9))
      (mtpr 0 56)
      ;; R10: a software interrupt
      (mtpr 3 20) (mtpr 0 18) (nop)
      ;; to user mode on the kernel stack, CHMK there, then BPT
      (pushl (imm #x03C00000)) (pushal (pcrel user)) (rei)
      user (chmk 9) (bpt)
      ;; the procedure
      sum (word 0) (addl3 (disp 4 12) (disp 8 12) (r 0)) (ret)
      ;; the handlers (aligned for their vectors)
      (align 4) h-ovf (movl (inc 14) (pcrel v7)) (clrl (r 10)) (rei)
      (align 4) h-tnv (movl (inc 14) (pcrel v9)) (addl2 4 (r 14))
      (pushl (r 0)) (extzv 27 1 (disp 8 14) (r 0)) (ashl 8 (r 0) (r 0)) (bisl2 (r 0) (pcrel v9))
      (movl (inc 14) (r 0))
      (bisl2 (imm #x80000000) (abs #x8190)) (rei)
      (align 4) h-bpt
      (movl (pcrel v0) (r 0)) (movl (pcrel v1) (r 1)) (movl (pcrel v2) (r 2))
      (movl (pcrel v3) (r 3)) (movl (pcrel v4) (r 4)) (movl (pcrel v5) (r 5))
      (movl (pcrel v6) (r 6)) (movl (pcrel v7) (r 7)) (movl (pcrel v8) (r 8))
      (movl (pcrel v9) (r 9)) (movl (pcrel v10) (r 10)) (movl (pcrel v11) (r 11))
      (movl (pcrel v12) (r 12)) (movl (pcrel v13) (r 13)) (halt)
      (align 4) h-chmk (movl (inc 14) (pcrel v11)) (movpsl (pcrel v12)) (rei)
      (align 4) h-sw3 (movl (imm #x33) (pcrel v10)) (rei)
      (align 4) h-ri (movl (imm #x10) (pcrel v6)) (moval (pcrel hdone) (def 14)) (rei)
      (align 4) h-emu (movl (def 14) (pcrel emu)) (addl2 (imm 40) (r 14)) (rei)
      (align 4)
      v0 (long 0) v1 (long 0) v2 (long 0) v3 (long 0) v4 (long 0) v5 (long 0) v6 (long 0)
      v7 (long 0) v8 (long 0) v9 (long 0) v10 (long 0) v11 (long 0) v12 (long 0) v13 (long 0)
      emu (long 0) hx (long 0 0 0 0) hy (long 0 0 0 0) mv (long 0) mv2 (long 0)
      s1 (byte 118 97 120 33) buf (long 0)
      pk1 (byte #x12 #x3C) pk2 (byte #x45 #x6C))
    +org+)
   'vector))
(defconstant +prog-bytes+ 920)
(declaim (type (simple-array (unsigned-byte 8) (920)) *prog*))

(defun show-reg (name v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 8))

(defun show-rn (n v)
  (declare (type (unsigned-byte 4) n) (type (unsigned-byte 32) v))
  (host-write-string (if (< n 10) "  r" " r"))
  (host-write-dec n)
  (host-write-string "=")
  (host-write-hex v 8))

(defmacro define-cpus ()
  `(progn
     ,@(loop for m in (vax-models)
             for v = (intern (format nil "*CPU-~A*" m) :isa.vax)
             collect `(defvar ,v (make-vax))
             collect `(declaim (type vax ,v)))))
(define-cpus)

(defmacro run-models ()
  `(progn
     ,@(loop for m in (vax-models)
             collect `(let ((cpu ,(intern (format nil "*CPU-~A*" m) :isa.vax)))
                        (dotimes (i +prog-bytes+)
                          (mem-write 8 (+ +org+ i) (aref *prog* i)))
                        (vax-reset cpu +org+ #x5000)
                        (let ((n (,(intern (format nil "~A-RUN" m) :isa.vax) cpu 2000)))
                          (host-write-string ,(format nil "~(~8A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " stop ")
                          (host-write-dec (vax-stop cpu))
                          (host-write-string " refused ")
                          (host-write-dec (vax-refused cpu)))
                        (dotimes (r 7)
                          (show-rn r (aref (vax-r cpu) r)))
                        (host-newline)
                        (host-write-string "        ")
                        (loop for r from 7 below 15
                              do (show-rn r (aref (vax-r cpu) r)))
                        (show-reg "psl" (vax-psl cpu))
                        (show-reg "pc" (vax-pc cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
