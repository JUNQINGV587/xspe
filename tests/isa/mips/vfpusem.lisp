;;;; vfpusem.lisp - the Allegrex's VFPU on sample values: lanes, prefixes, moves, loads, the measured arithmetic, compares, matrices, refusals.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each instruction runs once through ALLEGREX-EXECUTE (alxsem.lisp's
;;;; ALX-RUN); the expected values are [PPSSPP]'s measured rules, each named
;;;; at its line (src/isa/mips/vfpu.lisp cites them).

(in-package :isa.mips)

(defvar *vf-fails* 0)
(defun vf-want (what got expected)
  (format t "~52A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" what got (eql got expected) expected)
  (unless (eql got expected) (incf *vf-fails*)))

(defun vf-run (cpu name &rest fields)
  (setf (mips-exc cpu) 0 (mips-why cpu) 0 (mips-pc cpu) #x08800000 (mips-npc cpu) #x08800004)
  (allegrex-execute cpu (apply #'isa-encode 'allegrex name fields))
  cpu)

(let ((cpu (make-mips)))
  (mips-reset cpu #x08800000)
  (flet ((s (k) (aref (mips-vfr cpu) k))
         (sets (k v) (setf (aref (mips-vfr cpu) k) v))
         (setr (n v) (setf (aref (mips-gpr cpu) n) (ldb (byte 32 0) v))))
    (vf-want "reset: the S prefix none" (aref (mips-vfc cpu) 0) #xE4)
    ;; ---- lanes: column C000 is S000 S001 S002 S003 (singles 0 32 64 96); row R100 (bit 5) singles 4 5 6 7
    (mips-store 32 #x08900000 #x3F800000) (mips-store 32 #x08900004 #x40000000)
    (mips-store 32 #x08900008 #x40400000) (mips-store 32 #x0890000C #x40800000)
    (setr 4 #x08900000)
    (vf-run cpu 'lv.q :vnl 0 :vnh 0 :rs 4 :voffset 0)
    (vf-want "lv.q C000: S002 (single 64) the third word" (s 64) #x40400000)
    (vf-run cpu 'lv.q :vnl 4 :vnh 1 :rs 4 :voffset 0)          ; R100: matrix 1, transposed
    (vf-want "lv.q R100: lane 2 is S120 (single 6)" (s 6) #x40400000)
    (vf-run cpu 'lv.q :vnl 0 :vnh 0 :rs 4 :voffset 1)
    (vf-want "lv.q not 16-byte aligned: address error" (mips-exc cpu) +exc-adel+)
    ;; ---- VADD with prefixes: S swizzled wzyx and lane 0 negated, T the constant 1/2 on lane 1
    (vf-run cpu 'vpfxs :vpfx (logior #x1B #x10000))
    (vf-run cpu 'vpfxt :vpfx (logior #xE4 #x2000 (ash 3 2)))   ; lane 1: constant, swizzle 3 -> 1/2
    (vf-run cpu 'vadd.q :vd 8 :vs 0 :vt 0)                      ; C200 = -(4) + 1, 3 + 1/2, 2 + 3, 1 + 4
    (vf-want "vadd.q prefixed lane 0: -4 + 1 = -3" (s 8) #xC0400000)
    (vf-want "vadd.q prefixed lane 1: 3 + 1/2" (s 40) #x40600000)
    (vf-want "vadd.q prefixed lane 3: 1 + 4" (s 104) #x40A00000)
    (vf-want "the prefixes gone after it" (aref (mips-vfc cpu) 0) #xE4)
    ;; ---- the D prefix: lane 1 masked, lane 0 saturated to [0, 1]
    (vf-run cpu 'vpfxd :vpfx (logior 1 #x200))
    (sets 9 #x12345678) (sets 41 #x12345678)
    (vf-run cpu 'vadd.q :vd 9 :vs 0 :vt 0)                      ; C210 = 2, 4, 6, 8
    (vf-want "vpfxd: lane 0 saturated to 1" (s 9) #x3F800000)
    (vf-want "vpfxd: lane 1 masked, kept" (s 41) #x12345678)
    (vf-want "vpfxd: lane 2 written" (s 73) #x40C00000)
    ;; ---- the measured arithmetic [PPSSPP] vfpu_mul: denormal operands zeros, NaN 7F800001h signed
    (sets 10 #x00080000) (sets 11 #x44800000)                     ; 2^-130 (denormal), 1024
    (vf-run cpu 'vmul.s :vd 12 :vs 10 :vt 11)
    (vf-want "vmul.s denormal * 1024: zero (DAZ)" (s 12) 0)
    (sets 10 #xFF800000) (sets 11 0)
    (vf-run cpu 'vmul.s :vd 12 :vs 10 :vt 11)
    (vf-want "vmul.s -inf * 0: FF800001h" (s 12) #xFF800001)
    (sets 11 #x7F800000)
    (vf-run cpu 'vadd.s :vd 12 :vs 10 :vt 11)
    (vf-want "vadd.s -inf + inf: 7F800001h, positive" (s 12) #x7F800001)
    (sets 10 #xFFBFFFFF) (sets 11 #x3F800000)
    (vf-run cpu 'vsub.s :vd 12 :vs 10 :vt 11)
    (vf-want "vsub.s of a NaN of sign 1: 7F800001h" (s 12) #x7F800001)
    ;; ---- VDOT [PPSSPP] vfpu_dot_reference: 1 + 1.5 * 2^-24 is 1.0 (IEEE: 3F800001h)
    (sets 16 #x3F800000) (sets 48 #x33C00000) (sets 17 #x3F800000) (sets 49 #x3F800000)
    (vf-run cpu 'vdot.p :vd 18 :vs 16 :vt 17)                    ; C400 . C410
    (vf-want "vdot.p (1, 1.5*2^-24).(1, 1): 1.0 (truncation)" (s 18) #x3F800000)
    (vf-run cpu 'vdot.q :vd 19 :vs 0 :vt 0)
    (vf-want "vdot.q (1,2,3,4).(1,2,3,4) = 30" (s 19) #x41F00000)
    ;; ---- VDIV: lanes before the last take no prefix [PPSSPP] Int_VecDo3
    (vf-run cpu 'vpfxs :vpfx (logior #xE4 #x10000))               ; lane 0 negated
    (vf-run cpu 'vdiv.p :vd 20 :vs 0 :vt 0)                       ; C500 = 1/1, -(2)/2
    (vf-want "vdiv.p lane 0: no prefix, 1" (s 20) #x3F800000)
    (vf-want "vdiv.p lane 1: the prefix's lane 0, -1" (s 52) #xBF800000)
    ;; ---- constants and conversions
    (vf-run cpu 'vcst.s :vd 21 :vconst 9)
    (vf-want "vcst.s 9: pi" (s 21) #x40490FDB)
    (sets 22 #x3FA00000)                                          ; 1.25
    (vf-run cpu 'vf2in.s :vd 23 :vs 22 :vscale 1) (vf-want "vf2in.s 1.25 * 2: 2 (ties even)" (s 23) 2)
    (vf-run cpu 'vf2iu.s :vd 23 :vs 22 :vscale 1) (vf-want "vf2iu.s 1.25 * 2: 3" (s 23) 3)
    (sets 22 #x7FC00000)
    (vf-run cpu 'vf2iz.s :vd 23 :vs 22 :vscale 0) (vf-want "vf2iz.s NaN: 7FFFFFFFh" (s 23) #x7FFFFFFF)
    (sets 22 3)
    (vf-run cpu 'vi2f.s :vd 23 :vs 22 :vscale 1) (vf-want "vi2f.s 3 / 2" (s 23) #x3FC00000)
    (vf-run cpu 'viim.s :vt 24 :imm #xFFFD) (vf-want "viim.s -3" (s 24) #xC0400000)
    (vf-run cpu 'vfim.s :vt 24 :vhfloat #x3C00) (vf-want "vfim.s half 1.0" (s 24) #x3F800000)
    (vf-run cpu 'vfim.s :vt 24 :vhfloat #x7C01) (vf-want "vfim.s half NaN: significand unshifted" (s 24) #x7F800001)
    ;; ---- compares and branches
    (vf-run cpu 'vcmp.q :vcc 2 :vs 0 :vt 8)                     ; LT: (1,2,3,4) < (-3, 3.5, 5, 5)
    (vf-want "vcmp.q LT: lanes 1 2 3, any, not all" (aref (mips-vfc cpu) 3) #x1E)
    (sets 127 1) (sets 126 #x80000000)
    (vf-run cpu 'vcmp.s :vcc 1 :vs 127 :vt 126)                 ; EQ: a denormal and -0
    (vf-want "vcmp.s EQ of a denormal and -0: true" (logand (aref (mips-vfc cpu) 3) 1) 1)
    (sets 127 #x40000000)
    (vf-run cpu 'vsgn.s :vd 126 :vs 127) (vf-want "vsgn.s 2: 1" (s 126) #x3F800000)
    (vf-run cpu 'vpfxt :vpfx #x1E4) (vf-run cpu 'vsgn.s :vd 126 :vs 127)
    (vf-want "vsgn.s 2, T's abs: 2 - 3, -1" (s 126) #xBF800000)
    (vf-run cpu 'bvt :vbcond 1 :offset 4)
    (vf-want "bvt on CC bit 1: taken" (mips-nnpc cpu) (+ #x08800004 16))
    ;; ---- min and max: a tie (+0, -0) gives vt's
    (sets 25 0) (sets 26 #x80000000)
    (vf-run cpu 'vmin.s :vd 27 :vs 25 :vt 26) (vf-want "vmin.s +0, -0: vt's" (s 27) #x80000000)
    (vf-run cpu 'vmax.s :vd 27 :vs 26 :vt 25) (vf-want "vmax.s -0, +0: vt's" (s 27) 0)
    ;; ---- moves
    (setr 5 #x40490FDB)
    (vf-run cpu 'mtvc :rt 5 :vcd 28) (vf-want "mtvc to single 28" (s 28) #x40490FDB)
    (vf-run cpu 'mtvc :rt 5 :vcd 131) (vf-want "mtvc to CC: its 6 bits" (aref (mips-vfc cpu) 3) #x1B)
    (vf-run cpu 'mfvc :rt 6 :vcd 128) (vf-want "mfvc the S prefix" (aref (mips-gpr cpu) 6) #xE4)
    ;; ---- matrices: identity times M is M; M transforms (1,0,0,0) to its first column
    (vf-run cpu 'vmidt.q :vd 4)                                 ; M100 = identity
    (vf-run cpu 'vmmul.q :vd 12 :vs 4 :vt 4)                    ; M300 = I * I
    (vf-want "vmmul.q I*I: diagonal one" (s 12) #x3F800000)
    (vf-want "vmmul.q I*I: off-diagonal zero" (s 13) 0)
    ;; under a prefix only the last element's dot product takes it [PPSSPP] Int_Vmmul
    (vf-run cpu 'vpfxs :vpfx (logior #xE4 #x80000))             ; lane 3 negated
    (vf-run cpu 'vmmul.q :vd 12 :vs 4 :vt 4)
    (vf-want "vmmul.q, S lane 3 negated: element (3, 3) -1" (s 111) #xBF800000)
    (vf-want "vmmul.q, S lane 3 negated: element (0, 0) 1" (s 12) #x3F800000)
    ;; under a D prefix that saturates VMIDT writes its constants and eats the prefix
    (vf-run cpu 'vpfxd :vpfx 1)
    (vf-run cpu 'vmidt.q :vd 12)
    (vf-want "vmidt.q, D [0:1]: element (0, 0) 1" (s 12) #x3F800000)
    (vf-want "vmidt.q, D [0:1]: the prefix eaten" (aref (mips-vfc cpu) 2) 0)
    ;; ---- half floats, packed integers, colours (results in matrices 6 and 7)
    (sets 40 #x3C004000)                                        ; the halves 2.0 (low) and 1.0 (high)
    (vf-run cpu 'vh2f.s :vd 24 :vs 40)                          ; a pair: C600 = singles 24 56
    (vf-want "vh2f.s: the low half first, 2.0" (s 24) #x40000000)
    (vf-want "vh2f.s: then 1.0" (s 56) #x3F800000)
    (vf-run cpu 'vf2h.p :vd 25 :vs 24)
    (vf-want "vf2h.p back: 3C00_4000h" (s 25) #x3C004000)
    (sets 26 0) (sets 58 #x7FFFFFFF) (sets 90 #x40000000) (sets 122 #xFFFFFFFF) ; C620 = 0, max, 2^30, -1
    (vf-run cpu 'vi2uc.q :vd 27 :vs 26)
    (vf-want "vi2uc.q (0, max, 2^30, -1): bytes 00 FF 80 00" (s 27) #x0080FF00)
    (sets 26 #xFF0000FF) (sets 58 #xFF00FF00) (sets 90 #xFFFF0000) (sets 122 #xFFFFFFFF) ; red green blue white
    (vf-run cpu 'vt5650.q :vd 28 :vs 26)                        ; a pair: C700 = singles 28 60
    (vf-want "vt5650.q red, green: 07E0_001Fh" (s 28) #x07E0001F)
    (vf-want "vt5650.q blue, white: FFFF_F800h" (s 60) #xFFFFF800)
    ;; ---- butterflies, sorts, sums
    (sets 29 #x3F800000) (sets 61 #x40000000)                   ; C710 = 1, 2
    (vf-run cpu 'vbfy1.p :vd 30 :vs 29)
    (vf-want "vbfy1.p (1, 2): 1 + 2" (s 30) #x40400000)
    (vf-want "vbfy1.p (1, 2): 1 - 2" (s 62) #xBF800000)
    (sets 31 #x40800000) (sets 63 #x40400000) (sets 95 #x40000000) (sets 127 #x3F800000) ; C730 = 4 3 2 1
    (vf-run cpu 'vsrt1.q :vd 30 :vs 31)
    (vf-want "vsrt1.q (4 3 2 1) -> (3 4 1 2): lane 0" (s 30) #x40400000)
    (vf-want "vsrt1.q (4 3 2 1) -> (3 4 1 2): lane 3" (s 126) #x40000000)
    (vf-run cpu 'vfad.q :vd 1 :vs 0)
    (vf-want "vfad.q (1 2 3 4): 10" (s 1) #x41200000)
    (vf-run cpu 'vavg.q :vd 1 :vs 0)
    (vf-want "vavg.q (1 2 3 4): 2.5" (s 1) #x40200000)
    (sets 2 #x3E800000)
    (vf-run cpu 'vocp.s :vd 2 :vs 2)
    (vf-want "vocp.s 0.25: 0.75" (s 2) #x3F400000)
    ;; ---- the cross and quaternion products
    (sets 3 #x3F800000) (sets 35 0) (sets 67 0)                 ; C030 = x
    (sets 7 0) (sets 39 #x3F800000) (sets 71 0)                 ; C130 = y
    (vf-run cpu 'vcrsp.t :vd 11 :vs 3 :vt 7)                    ; C230
    (vf-want "vcrsp.t x cross y = z: lane 2" (s 75) #x3F800000)
    (vf-want "vcrsp.t x cross y = z: lane 0" (s 11) 0)
    (sets 28 #x3F800000) (sets 60 #x40000000) (sets 92 #x40400000) ; C700 = (1, 2, 3)
    (sets 29 #x40800000) (sets 61 #x40A00000) (sets 93 #x40C00000) ; C710 = (4, 5, 6)
    (vf-run cpu 'vcrsp.t :vd 28 :vs 28 :vt 29)                  ; vd = vs: z, then y and x from it
    (vf-want "vcrsp.t vd = vs: z = 1*5 - 2*4" (s 92) #xC0400000)
    (vf-want "vcrsp.t vd = vs: y = -3*4 - 1*6, the new z" (s 60) #xC1900000)
    (vf-want "vcrsp.t vd = vs: x = -18*6 - -3*5, the new y z" (s 28) #xC2BA0000)
    ;; the sizes binutils' table leaves out
    (sets 28 #x3F800000) (sets 60 #x40000000) (sets 92 #x40400000) ; C700 = (1, 2, 3)
    (vf-run cpu 'vdot.s :vd 30 :vs 28 :vt 29) (vf-want "vdot.s 1 * 4" (s 30) #x40800000)
    (vf-run cpu 'vdet.t :vd 30 :vs 28 :vt 29) (vf-want "vdet.t 1*5 - 2*4 + 3*6" (s 30) #x41700000)
    (vf-run cpu 'vdet.s :vd 30 :vs 28 :vt 29) (vf-want "vdet.s: 0" (s 30) 0)
    (vf-run cpu 'vcrsp.p :vd 30 :vs 28 :vt 29) (vf-want "vcrsp.p: zeros" (logior (s 30) (s 62)) 0)
    (sets 3 0) (sets 35 0) (sets 67 0) (sets 99 #x3F800000)     ; C030 = the identity quaternion
    (vf-run cpu 'vqmul.q :vd 7 :vs 3 :vt 0)
    (vf-want "vqmul.q identity * (1 2 3 4): lane 0" (s 7) #x3F800000)
    (vf-want "vqmul.q identity * (1 2 3 4): lane 3" (s 103) #x40800000)
    ;; ---- the functions (their console values: vfpufn.lisp) and the generator (vfpurnd.lisp)
    (sets 4 #x40000000)
    (vf-run cpu 'vrcp.s :vd 5 :vs 4) (vf-want "vrcp.s 2: 0.5" (s 5) #x3F000000)
    ;; ---- exponents
    (sets 4 #x41200000)                                         ; 10.0 = 1.25 * 2^3
    (vf-run cpu 'vlgb.s :vd 5 :vs 4) (vf-want "vlgb.s 10: 3" (s 5) #x40400000)
    (vf-run cpu 'vsbz.s :vd 5 :vs 4) (vf-want "vsbz.s 10: 1.25" (s 5) #x3FA00000)
    (sets 6 #xFFFFFFFF)                                         ; -1
    (vf-run cpu 'vsbn.s :vd 5 :vs 4 :vt 6) (vf-want "vsbn.s 10, -1: 1.25 * 2^-1" (s 5) #x3F200000)
    (vf-run cpu 'vwbn.s :vd 5 :vs 4 :vwrap 128)                ; the significand 1.25 shifted left 2: its bits wrap out
    (vf-want "vwbn.s 10 (1.25 * 2^3) to exponent 128: 2.0" (s 5) #x40000000)
    (vf-run cpu 'mfc2 :rt 1 :rd 0)
    (vf-want "mfc2 (no VFPU instruction): refused" (mips-why cpu) +alx-why-vfpu+)))

(format t "~:[FAIL~;PASS~] (~D wrong)~%" (= *vf-fails* 0) *vf-fails*)
