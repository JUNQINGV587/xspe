;;;; i486.lisp - IA-32 cost model intel486: the Intel486 (XSPE_I386_MODELS=i486).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [I486PRM] (Intel486 Microprocessor Family Programmer's Reference Manual, 1992): Table 10.1
;;;; "Intel486 Microprocessor Integer Clock Count Summary" (appendix E, page E-3 on) and the clocks of
;;;; the instruction pages of chapter 26 (FADD 26-75, FDIV 26-87, FMUL 26-109, FST 26-130, IDIV 26-157,
;;;; IMUL 26-160, Jcc 26-178, LEA 26-190, RET 26-247, SETcc 26-259, FSQRT, FSCALE, FXCH, FILD). The
;;;; i486 runs one instruction at a time: the reciprocal throughput is the clock count and so is the
;;;; latency. A range (IMUL's early out, 13-42) is given as its middle; the manual's assumptions hold
;;;; (cache hits, aligned operands, one base register).
;;;;
;;;; A row: (class (width latency reciprocal-throughput uops "ports" source)); :p is [I486PRM].

(in-package :isa.i386)

(defcostmodel intel486 :isa :i386 :role :cpu :unit :cycle
  :doc "Intel486: one instruction at a time, the x87 on the chip"
  :props (:march "i486")
  :rows
  ((:alu (:x 1 1 1 "" :p))          ; MOV, ADD ... reg to reg: 1
   (:lea (:x 1 1 1 "" :p))          ; LEA, no index: 1 (2 with one)
   (:shift (:x 2 2 1 "" :p))        ; SHL r, imm8: 2
   (:shiftcl (:x 3 3 1 "" :p))      ; SHL r, CL: 3
   (:imul (:x 26 26 1 "" :p))       ; IMUL r32, r/m32: 13-42
   (:mulx (:x 26 26 1 "" :p))       ; MUL r/m32: 13-42
   (:div32 (:x 40 40 1 "" :p))      ; DIV r/m32: 40 (IDIV 43/44)
   (:adc (:x 1 1 1 "" :p))
   (:setcc (:x 4 4 1 "" :p))        ; SETcc: 4 true, 3 false
   (:br (:x 3 3 1 "" :p))           ; Jcc rel8: 3 taken, 1 not
   (:load (:x 1 1 1 "" :p))         ; MOV memory to reg: 1
   (:store (:x 1 1 1 "" :p))        ; MOV reg to memory: 1
   (:lock (:x 6 6 1 "" :p))         ; CMPXCHG, XADD reg to memory: 6
   (:bitcnt (:x 6 6 1 "" :p))       ; BSF r, r: 6-42 (no POPCNT; BSF is :bitcnt's nearest)
   (:libm (:x 100 100 1 "" :p))     ; a call of a few dozen instructions
   (:fadd (:x 10 10 1 "" :p))       ; FADD: 10 (8-20)
   (:fmul (:x 16 16 1 "" :p))       ; FMUL ST, ST(i): 16
   (:fdiv (:x 73 73 1 "" :p))       ; FDIV: 73
   (:fsqrt (:x 85 85 1 "" :p))      ; FSQRT: 85.5 (83-87)
   (:fld (:x 3 3 1 "" :p))          ; FLD m32real: 3
   (:fst (:x 7 7 1 "" :p))          ; FST m32real: 7 (FSTP m64real 8)
   (:fldcw (:x 4 4 1 "" :p))        ; FLDCW: 4
   (:fnstcw (:x 3 3 1 "" :p))       ; FNSTCW: 3
   (:fxch (:x 4 4 1 "" :p))         ; FXCH: 4
   (:fscale (:x 31 31 1 "" :p))))   ; FSCALE: 31 (30-32)
