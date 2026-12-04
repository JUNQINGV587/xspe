;;;; sem.lisp - the PICA200 shader: the decoder, the float formats, each instruction on values (pica_sem).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every program here is ours, assembled from the encodings. Each expected
;;;; value is computed by hand from the semantics (the comment beside it),
;;;; not from a run. The opcodes are checked against nihstro's table
;;;; (shader_bytecode.h, as ScarletNX's pica.decode copies it) [NIHSTRO].

(in-package :isa.pica)

;;; ---- the decoder: each instruction decodes to itself; the opcodes are nihstro's ----

(let ((n 0))
  (dolist (i (isa-insn-list 'pica))
    (dotimes (k 16)
      (let* ((fields (loop for (fn nil w) in (insn-fields i) append (list (intern (symbol-name fn) :keyword) (rnd w))))
             (word (logior (apply #'pica-assemble (insn-name i) fields)
                           (logand (rnd 32) (lognot (logior (insn-mask i)
                                                            (loop for (nil pos w) in (insn-fields i)
                                                                  sum (ash (- (ash 1 w) 1) pos))))))))
        (incf n)
        (check (list 'decode (insn-name i) word) (pica-decode word) (insn-index i)))))
  (format t "decoder: ~D instructions, ~D words decoded~%" (length (isa-insn-list 'pica)) n))

(dolist (p '((add #x00) (dp3 #x01) (dp4 #x02) (dph #x03) (dst #x04) (ex2 #x05) (lg2 #x06) (litp #x07)
             (mul #x08) (sge #x09) (slt #x0A) (flr #x0B) (max #x0C) (min #x0D) (rcp #x0E) (rsq #x0F)
             (mova #x12) (mov #x13) (dphi #x18) (dsti #x19) (sgei #x1A) (slti #x1B) (break #x20) (nop #x21)
             (end #x22) (breakc #x23) (call #x24) (callc #x25) (callu #x26) (ifu #x27) (ifc #x28) (loop #x29)
             (emit #x2A) (setemit #x2B) (jmpc #x2C) (jmpu #x2D) (cmp #x2E) (cmp #x2F)
             (madi #x30) (madi #x37) (mad #x38) (mad #x3F)))
  (destructuring-bind (name op) p
    (check (list 'opcode name) (insn-name (nth (pica-decode (ash op 26)) (isa-insn-list 'pica))) name)))
(dolist (op '(#x10 #x11 #x14 #x15 #x16 #x17 #x1C #x1D #x1E #x1F))
  (check (list 'no-instruction op) (pica-decode (ash op 26)) -1))

;;; ---- the float formats ----

(check "f24 1.0" (pica-f24->f32 #x3F0000) (f 1.0))             ; exponent 63 = the bias
(check "f24 -2.5" (pica-f24->f32 #xC04000) (f -2.5))           ; sign, exponent 64, mantissa .25
(check "f24 +0" (pica-f24->f32 0) 0)
(check "f24 -0" (pica-f24->f32 #x800000) #x80000000)
(check "f24 inf" (pica-f24->f32 #x7F0000) #x7F800000)
(check "f24 NaN" (pica-f24->f32 #x7F0001) #x7F800080)          ; the mantissa moved up 7
(check "f24 denormal" (pica-f24->f32 1) (ash 49 23))            ; 2^-62 * 2^-16 = 2^-78: f32 exponent 49
(check "f16 1.0" (pica-f16->f32 #x3C00) (f 1.0))                ; float16 is binary16 for normal numbers
(check "f20 -1.0" (pica-f20->f32 #xBF000) (f -1.0))            ; sign bit 19, exponent 63
(check "f24 round trip" (pica-f24->f32 (pica-f32->f24 (f 0.375))) (f 0.375))

;;; ---- arithmetic ----

(fresh)
(pica-set-input *cpu* 0 (v 1 2 3 4))
(pica-set-unif *cpu* 0 (v 10 20 30 40))
;; ADD r0 = c0 + v0 (src1 0x20 is c0, src2 0 is v0)
(run-prog (list (insn add :dest #x10 :src1 #x20 :src2 0 :desc 0) (end-word)))
(check "add" (floats (pica-temp-ref *cpu* 0)) '(11.0 22.0 33.0 44.0))
(check "end" (pica-done *cpu*) 1)

;; descriptor 1: only x and y written, src1 as wzyx, src2 negated: r1 = (40 - 1, 30 - 2, keep, keep)
(put-opdescs (list (pica-opdesc-word) (pica-opdesc-word :mask "xy" :src1 "wzyx" :neg2 1)))
(pica-set-temp *cpu* 1 (v 7 7 7 7))
(run-prog (list (insn add :dest #x11 :src1 #x20 :src2 0 :desc 1) (end-word)))
(check "swizzle, negation, mask" (floats (pica-temp-ref *cpu* 1)) '(39.0 28.0 7.0 7.0))

;; MUL: 0 * inf and inf * 0 are +0 (the PICA's rule), 2 * 3 = 6, a NaN stays
(fresh)
(pica-set-unif *cpu* 1 (vec4-bits 0 #x7F800000 (f 2) #x7FC00000))
(pica-set-input *cpu* 1 (vec4-bits #x7F800000 0 (f 3) (f 1)))
(run-prog (list (insn mul :dest #x12 :src1 #x21 :src2 1 :desc 0) (end-word)))
(check "mul" (bits4 (pica-temp-ref *cpu* 2)) (list 0 0 (f 6) #x7FC00000))

;; DP3, DP4 of (1 2 3 4) and (5 6 7 8): 38, 70; DPH (5 6 7 1) . (1 2 3 4) = 42; DPHI (1 2 3 1) . (5 6 7 8) = 46
(fresh)
(pica-set-input *cpu* 0 (v 1 2 3 4))
(pica-set-unif *cpu* 0 (v 5 6 7 8))
(run-prog (list (insn dp3 :dest #x10 :src1 #x20 :src2 0 :desc 0)
                (insn dp4 :dest #x11 :src1 #x20 :src2 0 :desc 0)
                (insn dph :dest #x12 :src1 #x20 :src2 0 :desc 0)
                (insn dphi :dest #x13 :src1 0 :src2 #x20 :desc 0)
                (end-word)))
(check "dp3" (floats (pica-temp-ref *cpu* 0)) '(38.0 38.0 38.0 38.0))
(check "dp4" (floats (pica-temp-ref *cpu* 1)) '(70.0 70.0 70.0 70.0))
(check "dph" (floats (pica-temp-ref *cpu* 2)) '(42.0 42.0 42.0 42.0))  ; (5 6 7 1) . (1 2 3 4)
(check "dphi" (floats (pica-temp-ref *cpu* 3)) '(46.0 46.0 46.0 46.0))

;; MIN and MAX: the second operand where the comparison fails (a NaN): max(0, NaN) = NaN, max(NaN, 0) = 0
(fresh)
(pica-set-input *cpu* 0 (vec4-bits 0 #x7FC00000 (f 1) (f -1)))
(pica-set-input *cpu* 1 (vec4-bits #x7FC00000 0 (f 2) (f -2)))
(run-prog (list (insn max :dest #x10 :src1 0 :src2 1 :desc 0)
                (insn min :dest #x11 :src1 0 :src2 1 :desc 0)
                (end-word)))
(check "max" (bits4 (pica-temp-ref *cpu* 0)) (list #x7FC00000 0 (f 2) (f -1)))
(check "min" (bits4 (pica-temp-ref *cpu* 1)) (list #x7FC00000 0 (f 1) (f -2)))

;; SGE, SLT, FLR, MOV
(fresh)
(pica-set-input *cpu* 0 (v 1 2 3 -1.5))
(pica-set-input *cpu* 1 (v 2 2 2 2))
(run-prog (list (insn sge :dest #x10 :src1 0 :src2 1 :desc 0)
                (insn slt :dest #x11 :src1 0 :src2 1 :desc 0)
                (insn flr :dest #x12 :src1 0 :src2 0 :desc 0)
                (insn mov :dest 3 :src1 0 :src2 0 :desc 0)
                (end-word)))
(check "sge" (floats (pica-temp-ref *cpu* 0)) '(0.0 1.0 1.0 0.0))
(check "slt" (floats (pica-temp-ref *cpu* 1)) '(1.0 0.0 0.0 1.0))
(check "flr" (floats (pica-temp-ref *cpu* 2)) '(1.0 2.0 3.0 -2.0))
(check "mov to an output" (floats (pica-out-ref *cpu* 3)) '(1.0 2.0 3.0 -1.5))

;; RCP, RSQ, EX2, LG2: of the first source's x, in every enabled component
(fresh)
(pica-set-input *cpu* 0 (v 4 0 0 0))
(pica-set-input *cpu* 1 (v 16 0 0 0))
(pica-set-input *cpu* 2 (v 3 0 0 0))
(pica-set-input *cpu* 3 (v 8 0 0 0))
(put-opdescs (list (pica-opdesc-word) (pica-opdesc-word :mask "yw")))
(run-prog (list (insn rcp :dest #x10 :src1 0 :src2 0 :desc 0)
                (insn rsq :dest #x11 :src1 1 :src2 0 :desc 0)
                (insn ex2 :dest #x12 :src1 2 :src2 0 :desc 0)
                (insn lg2 :dest #x13 :src1 3 :src2 0 :desc 1)
                (end-word)))
(check "rcp" (floats (pica-temp-ref *cpu* 0)) '(0.25 0.25 0.25 0.25))
(check "rsq" (floats (pica-temp-ref *cpu* 1)) '(0.25 0.25 0.25 0.25))
(check "ex2" (floats (pica-temp-ref *cpu* 2)) '(8.0 8.0 8.0 8.0))
(check "lg2, mask yw" (floats (pica-temp-ref *cpu* 3)) '(0.0 3.0 0.0 3.0))

;; MAD and MADI: a * b + c
(fresh)
(pica-set-input *cpu* 0 (v 1 2 3 4))
(pica-set-input *cpu* 1 (v 2 2 2 2))
(pica-set-unif *cpu* 0 (v 10 10 10 10))
(run-prog (list (insn mad :dest #x10 :src1 0 :src2 #x20 :src3 1 :desc 0)   ; v0 * c0 + v1
                (insn madi :dest #x11 :src1 0 :src2 1 :src3 #x20 :desc 0)  ; v0 * v1 + c0
                (end-word)))
(check "mad" (floats (pica-temp-ref *cpu* 0)) '(12.0 22.0 32.0 42.0))
(check "madi" (floats (pica-temp-ref *cpu* 1)) '(12.0 14.0 16.0 18.0))

;;; ---- the address registers ----

;; MOVA a0.x = 2 (2.7 toward zero), a0.y = -1 (-1.2); then c[0 + a0.x] = c2, c[0 + a0.y] = index 127: (1 1 1 1)
(fresh)
(pica-set-input *cpu* 0 (v 2.7 -1.2 0 0))
(pica-set-unif *cpu* 2 (v 5 6 7 8))
(run-prog (list (insn mova :dest 0 :src1 0 :src2 0 :desc 0)
                (insn mov :dest #x10 :addr 1 :src1 #x20 :src2 0 :desc 0)
                (insn mov :dest #x11 :addr 2 :src1 #x20 :src2 0 :desc 0)
                (end-word)))
(check "mova a0.x" (aref (pica-addr *cpu*) 0) 2)
(check "mova a0.y" (aref (pica-addr *cpu*) 1) #xFFFFFFFF)
(check "c[a0.x]" (floats (pica-temp-ref *cpu* 0)) '(5.0 6.0 7.0 8.0))
(check "c[a0.y] past the uniforms" (floats (pica-temp-ref *cpu* 1)) '(1.0 1.0 1.0 1.0))
(check "to_s32 of a NaN" (pica-to-s32 #x7FC00000) #x80000000)
(check "to_s32 of 3e9" (pica-to-s32 (f 3e9)) #x80000000)

;;; ---- flow control ----

;; CMP x: 1 < 2 (mode 2) true, y: 2 == 3 (mode 0) false. IFC on x: the body runs, the else part is skipped.
;; 0 cmp  1 ifc (x, else at 3, 1 word)  2 mov r0 = c0  3 mov r1 = c0 (else)  4 end
(fresh)
(pica-set-input *cpu* 0 (v 1 2 0 0))
(pica-set-input *cpu* 1 (v 2 3 0 0))
(pica-set-unif *cpu* 0 (v 9 9 9 9))
(run-prog (list (insn cmp :cmpx 2 :cmpy 0 :src1 0 :src2 1 :desc 0)
                (insn ifc :refx 1 :refy 1 :cond 2 :dest 3 :num 1)
                (insn mov :dest #x10 :src1 #x20 :src2 0 :desc 0)
                (insn mov :dest #x11 :src1 #x20 :src2 0 :desc 0)
                (end-word)))
(check "cmp" (pica-cc *cpu*) 1)
(check "ifc taken" (floats (pica-temp-ref *cpu* 0)) '(9.0 9.0 9.0 9.0))
(check "ifc's else skipped" (floats (pica-temp-ref *cpu* 1)) '(0.0 0.0 0.0 0.0))
;; the same on y (false): the body is skipped, the else part runs
(fresh)
(pica-set-input *cpu* 0 (v 1 2 0 0))
(pica-set-input *cpu* 1 (v 2 3 0 0))
(pica-set-unif *cpu* 0 (v 9 9 9 9))
(run-prog (list (insn cmp :cmpx 2 :cmpy 0 :src1 0 :src2 1 :desc 0)
                (insn ifc :refx 1 :refy 1 :cond 3 :dest 3 :num 1)
                (insn mov :dest #x10 :src1 #x20 :src2 0 :desc 0)
                (insn mov :dest #x11 :src1 #x20 :src2 0 :desc 0)
                (end-word)))
(check "ifc not taken" (floats (pica-temp-ref *cpu* 0)) '(0.0 0.0 0.0 0.0))
(check "ifc's else" (floats (pica-temp-ref *cpu* 1)) '(9.0 9.0 9.0 9.0))

;; LOOP over i0 = (x 2, y 0, z 1): three turns, aL 0 1 2; r0 += c[aL]: 1 + 2 + 4 = 7
;; 0 loop (to 1)  1 add r0 = c[aL] + r0  2 end
(fresh)
(setf (aref (pica-ints *cpu*) 0) #x00010002)
(pica-set-unif *cpu* 0 (v 1 1 1 1))
(pica-set-unif *cpu* 1 (v 2 2 2 2))
(pica-set-unif *cpu* 2 (v 4 4 4 4))
(run-prog (list (insn loop :id 0 :dest 1)
                (insn add :dest #x10 :addr 3 :src1 #x20 :src2 #x10 :desc 0)
                (end-word)))
(check "loop" (floats (pica-temp-ref *cpu* 0)) '(7.0 7.0 7.0 7.0))
(check "aL after the loop" (aref (pica-addr *cpu*) 2) 3)
(check "loop steps" (pica-steps *cpu*) 5)                    ; loop, add x3, end

;; BREAKC inside a loop of ten turns: CMP sets x (5 > 2), so the first turn breaks
;; 0 loop (to 3)  1 add r0 = c0 + r0  2 cmp x: v0.x > v1.x  3 breakc x  4 end
(fresh)
(setf (aref (pica-ints *cpu*) 0) #x00010009)
(pica-set-unif *cpu* 0 (v 1 1 1 1))
(pica-set-input *cpu* 0 (v 5 0 0 0))
(pica-set-input *cpu* 1 (v 2 0 0 0))
(run-prog (list (insn loop :id 0 :dest 3)
                (insn add :dest #x10 :src1 #x20 :src2 #x10 :desc 0)
                (insn cmp :cmpx 4 :cmpy 7 :src1 0 :src2 1 :desc 0)
                (insn breakc :refx 1 :refy 0 :cond 2 :dest 0 :num 0)
                (end-word)))
(check "breakc" (floats (pica-temp-ref *cpu* 0)) '(1.0 1.0 1.0 1.0))
(check "breakc ends at end" (pica-done *cpu*) 1)

;; CALL: 0 call 3 (2 words)  1 mov r1 = c0  2 end  3 add r0 = c0 + r0  4 add r0 = c0 + r0
(fresh)
(pica-set-unif *cpu* 0 (v 3 3 3 3))
(run-prog (list (insn call :dest 3 :num 2)
                (insn mov :dest #x11 :src1 #x20 :src2 0 :desc 0)
                (end-word)
                (insn add :dest #x10 :src1 #x20 :src2 #x10 :desc 0)
                (insn add :dest #x10 :src1 #x20 :src2 #x10 :desc 0)))
(check "call" (floats (pica-temp-ref *cpu* 0)) '(6.0 6.0 6.0 6.0))
(check "return" (floats (pica-temp-ref *cpu* 1)) '(3.0 3.0 3.0 3.0))
(check "call steps" (pica-steps *cpu*) 5)

;; 0 callu b3 -> 4 (1 word)  1 jmpu b3, num 0: taken (1 /= 0) to 3  2 mov r1 = c0  3 end  4 mov r0 = c0
(fresh)
(setf (pica-bools *cpu*) #x0008)
(pica-set-unif *cpu* 0 (v 2 2 2 2))
(run-prog (list (insn callu :id 3 :dest 4 :num 1)
                (insn jmpu :id 3 :dest 3 :num 0)
                (insn mov :dest #x11 :src1 #x20 :src2 0 :desc 0)
                (end-word)
                (insn mov :dest #x10 :src1 #x20 :src2 0 :desc 0)))
(check "callu" (floats (pica-temp-ref *cpu* 0)) '(2.0 2.0 2.0 2.0))
(check "jmpu" (floats (pica-temp-ref *cpu* 1)) '(0.0 0.0 0.0 0.0))

;; the last word of the program memory is an END; a word of no instruction does nothing, counted
(fresh)
(setf (aref (pica-code *cpu*) 4094) (ash #x10 26))
(pica-run *cpu* 4094 10)
(check "unknown word" (pica-unknown *cpu*) 1)
(check "the last word ends" (pica-done *cpu*) 1)

;; DST is refused by name
(fresh)
(check "dst refused" (run-prog (list (insn dst :dest #x10 :src1 0 :src2 0 :desc 0) (end-word))) +exc-unsupported+)
(check "dst's reason" (pica-why *cpu*) +why-dst+)

;; EMIT in a geometry shader: the bank swaps; in a vertex shader nothing
(fresh)
(setf (pica-geometry *cpu*) 1)
(run-prog (list (insn setemit :vertex 2 :prim 1 :winding 0) (insn emit) (end-word)))
(check "emit" (list (pica-emits *cpu*) (pica-bank *cpu*) (pica-emit-vertex *cpu*) (pica-emit-prim *cpu*)) '(1 1 2 1))

(format t "pica_sem: ~D checks passed~%" *checks*)
