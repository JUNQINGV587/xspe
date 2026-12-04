;;;; mmu.lisp - PDP-11 memory management, abort records and PIRQ per model: relocation on, MMR0-2 after an abort, the program interrupt request.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each model with an MMU: kernel I space mapped page for page (PAR
;;;; i = i * 200, PDR 77406: 128 blocks, read and write), but page 1 to
;;;; the physical 100000 and page 7 to the I/O page (PAR 7600). The
;;;; program turns relocation on by a MOV to MMR0 (777572, the I/O page
;;;; path) and stores through page 1. Then page 2 not resident: MOV
;;;; (R0)+,R1 aborts through 250, MMR0 holds the error and the page, MMR1
;;;; R0's change (+2), MMR2 the instruction; R0 and the pushed PC are the
;;;; instruction's (state.lisp, the precise abort). On a model with PIRQ,
;;;; a request at level 5 written to 777772 interrupts through 240 at
;;;; priority 0. Expected values worked by hand from [PDP11AH] 6 *(the
;;;; MMU chapter)* and [SIMH] (relocR, put_PIRQ).

(in-package :isa.pdp11)

(defun map-kernel (cpu)
  (dotimes (i 8)
    (setf (aref (pdp11-par cpu) i) (* i #o200)
          (aref (pdp11-pdr cpu) i) #o77406))
  (setf (aref (pdp11-par cpu) 1) #o1000
        (aref (pdp11-par cpu) 7) #o7600))

(defun mmu-cases (m)
  (vectors)
  (poke16 #o100000 0)
  (with-case (m ((mov (imm 1) (abs #o177572)) (mov (imm #o1234) (abs #o20000)) (halt)) :steps 2)
      ((map-kernel cpu))
    (want m "relocation on: MMR0" (logand (pdp11-mmr0 cpu) 1) 1)
    (want m "page 1 stores at 100000" (peek16 #o100000) #o1234))
  (with-case (m ((mov (imm 1) (abs #o177572)) (mov (+ r0) r1) (halt)) :steps 3)
      ((map-kernel cpu) (setf (aref (pdp11-pdr cpu) 2) 0) (set-rr cpu 0 #o40000))
    (want m "non-resident: vector 250" (pdp11-pc cpu) #o4250)
    (want m "MMR0: error, page 2, on" (pdp11-mmr0 cpu) #o100005)
    (want m "MMR1: R0 +2" (pdp11-mmr1 cpu) #o20)
    (want m "MMR2: the instruction" (pdp11-mmr2 cpu) #o1006)
    (want m "R0 backed out" (rr cpu 0) #o40000)
    (want m "the pc pushed" (peek16 #o1774) #o1006))
  (when (has m :pirq)
    (with-case (m ((mov (imm #o20000) (abs #o177772)) (nop)) :steps 2)
        ((setf (pdp11-psw cpu) 0))
      (want m "PIRQ level 5" (pdp11-pirq cpu) #o20252)
      (want m "PIRQ: vector 240" (pdp11-pc cpu) #o4240))))

(dolist (m (pdp11-models))
  (when (prop m :mmu) (mmu-cases m)))
(summary)
