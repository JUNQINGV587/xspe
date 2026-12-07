;;;; p6.lisp - IA-32 cost model p6: the Pentium Pro, II and III (XSPE_I386_MODELS=i686).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AGNER], "Intel Pentium II and Pentium III" (the Pentium Pro's table): the integer
;;;; instructions (pages 182-183) and the floating point ones (page 184). Its columns are the uops per
;;;; port (p0 p1 p01 p2 p3 p4), the latency and the reciprocal throughput; where the table gives no
;;;; latency or throughput, a one-uop form is 1 and its throughput the ports it may use (p01: 0.5).
;;;;
;;;; A row: (class (width latency reciprocal-throughput uops "ports" source)); :a is [AGNER].

(in-package :isa.i386)

(defcostmodel p6 :isa :i386 :role :cpu :unit :cycle
  :doc "Intel Pentium Pro, Pentium II and Pentium III (P6): out of order, 3 uops a clock"
  :props (:march "pentiumpro" :ports ("p0" "p1" "p2" "p3" "p4"))
  :rows
  ((:alu (:x 1 0.5 1 "p01" :a))     ; ADD SUB AND OR XOR r, r/i: 1 uop p01
   (:lea (:x 1 1 1 "p0" :a))        ; LEA r, m: 1 uop p0
   (:shift (:x 1 1 1 "p0" :a))      ; SHR SHL SAR ROR ROL r, i/CL: 1 uop p0
   (:shiftcl (:x 1 1 1 "p0" :a))
   (:imul (:x 4 1 1 "p0" :a))       ; IMUL r, (r), (i): latency 4, throughput 1
   (:mulx (:x 4 1 3 "p0 p01" :a))
   (:div32 (:x 39 37 3 "p0 p01" :a)) ; DIV IDIV r32: 39, 37
   (:adc (:x 2 1 2 "p01" :a))       ; ADC SBB r, r/i: 2 uops p01
   (:cmov (:x 2 1 2 "p0 p01" :a))   ; CMOVcc r, r: 1 p0 + 1 p01
   (:setcc (:x 1 0.5 1 "p01" :a))   ; SETcc r: 1 uop p01
   (:br (:x 1 2 1 "p1" :a))         ; conditional jump short/near: 1 uop p1, throughput 2
   (:load (:x 3 1 1 "p2" :a))       ; MOV r, m: 1 uop p2 (the load latency of the table's notes: 3)
   (:store (:x 1 1 2 "p3 p4" :a))   ; MOV m, r/i: 1 p3 + 1 p4
   (:lock (:x 20 20 4 "p01 p2 p3 p4" :a)) ; XCHG r, m: "high"
   (:bitcnt (:x 1 1 2 "p1 p01" :a)) ; BSF BSR r, r
   (:libm (:x 100 100 1 "" :a))
   (:fadd (:x 3 1 1 "p0" :a))       ; FADD(P) FSUB(R)(P) r: 3, 1
   (:fmul (:x 5 2 1 "p0" :a))       ; FMUL(P) r: 5, 2
   (:fdiv (:x 38 37 1 "p0" :a))     ; FDIV(R)(P) r: 38, 37
   (:fsqrt (:x 69 69 1 "p0" :a))    ; FSQRT: 69
   (:fld (:x 1 1 1 "p2" :a))        ; FLD m32/64: 1 uop p2
   (:fst (:x 1 1 2 "p3 p4" :a))     ; FST(P) m32/m64: p3 p4
   (:fldcw (:x 10 10 3 "p1 p01 p2" :a)) ; FLDCW m16: 10
   (:fnstcw (:x 1 1 3 "p0 p3 p4" :a))
   (:fxch (:x 0 0.33 1 "" :a))      ; FXCH r: 0, 1/3
   (:fscale (:x 56 56 56 "" :a))))  ; FSCALE: 56 uops
