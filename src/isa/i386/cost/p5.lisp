;;;; p5.lisp - IA-32 cost model p5: the Pentium and Pentium MMX (XSPE_I386_MODELS=i586).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AGNER], "Intel Pentium and Pentium MMX": the integer table (pages 178-179) and the floating
;;;; point table (page 180). Its columns are clock cycles and pairability (uv, u, v, np).
;;;;
;;;; The U/V pairing is an APPROXIMATION: the cost machinery prices one instruction at a time
;;;; (reciprocal throughput and latency, src/core/cost.lisp) and has no pair of slots, so a form that
;;;; pairs (uv, u or v) gets the reciprocal throughput 0.5 (two in one clock when the next one pairs
;;;; too) and a form that does not (np) its clock count. Whether two neighbours really pair (the pipes,
;;;; the dependencies, the u-only and v-only forms) is not modelled.
;;;;
;;;; The machine of the simulated block (isel's mca.lisp, I386-PLAN-COST) is the pipes as ports, u and
;;;; v, and the x87 unit, fp: a pairable form takes the pipe its column names (uv: either), one that
;;;; does not pair (np) both, as two uops; an x87 form the x87 unit, whose last clocks overlap the
;;;; integer forms after it (the table's i-ov), so the x87 and the pipes are resources of their own. Its
;;;; window of two (:dispatch, :rob, :sched) is the in-order pair of [AGNERMA], 4.1, approximated: the
;;;; issue cycle an x87 form takes from the u pipe and the overlap's limit are not modelled.
;;;;
;;;; MMX (Pentium MMX, page 180): every form one clock and pairable in either pipe, the multiplies
;;;; three clocks with a throughput of one a clock; one shifter and one multiplier (two shifts or two
;;;; multiplies do not pair: [AGNERMA], 4.1, rule 10), so their reciprocal throughput is 1;
;;;; EMMS one clock, not pairable. Switching between MMX and the x87 (58 clocks after EMMS, 38 after an
;;;; x87 form) is not in the rows: no plan holds both yet.
;;;;
;;;; A row: (class (width latency reciprocal-throughput uops "ports" source)); :a is [AGNER].

(in-package :isa.i386)

(defcostmodel p5 :isa :i386 :role :cpu :unit :cycle
  :doc "Intel Pentium (P5, P54C) and Pentium MMX (P55C): two pipes, U and V; the pairing approximated"
  :props (:march "pentium" :pairing :approximated :dispatch 2 :rob 2 :sched 2 :ports ("u" "v" "fp"))
  :rows
  ((:alu (:x 1 0.5 1 "u v" :a))      ; ADD SUB AND OR XOR r, r/i: 1 uv; MOV r/m, r/m/i: 1 uv
   (:lea (:x 1 0.5 1 "u v" :a))      ; LEA r, m: 1 uv
   (:shift (:x 1 0.5 1 "u" :a))      ; SHR SHL SAR SAL r, i: 1 u
   (:shiftcl (:x 4 4 2 "u v" :a))    ; ... r/m, CL: 4/5 np
   (:imul (:x 9 9 2 "u v" :a))       ; MUL IMUL, all other versions: 9 np
   (:mulx (:x 9 9 2 "u v" :a))
   (:div32 (:x 41 41 2 "u v" :a))    ; DIV r32: 41 (IDIV 46) np
   (:adc (:x 1 0.5 1 "u" :a))        ; ADC SBB r, r/i: 1 u
   (:setcc (:x 1 1 2 "u v" :a))      ; SETcc r/m: 1/2 np
   (:br (:x 1 0.5 1 "v" :a))         ; conditional jump short/near: 1/4/5/6 v (1 predicted)
   (:load (:x 1 0.5 1 "u v" :a))     ; MOV r, m: 1 uv
   (:store (:x 1 0.5 1 "u v" :a))    ; MOV m, r: 1 uv
   (:lock (:x 6 6 2 "u v" :a))       ; XCHG r, m: >15 np (CMPXCHG, XADD: not listed; i486's 6)
   (:bitcnt (:x 7 7 2 "u v" :a))     ; BSF BSR: 7-73 np
   (:libm (:x 100 100 2 "u v" :a))
   (:fadd (:x 3 1 1 "fp" :a))        ; FADD(P) r/m: 3, pipelined (fp-ov 2)
   (:fmul (:x 3 2 1 "fp" :a))        ; FMUL(P) r/m: 3 (fp-ov 2, 1 if the next is an FMUL)
   (:fdiv (:x 33 33 1 "fp" :a))      ; FDIV: 19/33/39 at 24/53/64-bit precision: 33 at 53
   (:fsqrt (:x 70 70 1 "fp" :a))     ; FSQRT: 70
   (:fld (:x 1 1 1 "fp" :a))         ; FLD r/m32/m64: 1
   (:fst (:x 2 2 1 "fp" :a))         ; FST(P) m32/m64: 2
   (:fldcw (:x 8 8 2 "u v" :a))      ; FLDCW m16: 8
   (:fnstcw (:x 2 2 2 "u v" :a))     ; FNSTCW m16: 2
   (:fxch (:x 1 1 2 "u v" :a))       ; FXCH r: 1 (pairs with the FP instruction before it)
   (:fscale (:x 20 20 2 "u v" :a))   ; FSCALE: 20-32
   (:mmx (:x 1 0.5 1 "u v" :a))      ; MMX: 1, uv (page 180)
   (:mmxshift (:x 1 1 1 "u v" :a))   ; shifts, packs, unpacks: 1, one shifter
   (:mmxmul (:x 3 1 1 "u v" :a))     ; multiplies: 3, one a clock
   (:emms (:x 1 1 2 "u v" :a))))     ; EMMS: 1, not pairable
