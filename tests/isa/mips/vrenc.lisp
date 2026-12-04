;;;; vrenc.lisp - VR4300 encodings against LLVM's assembler, and its decoder round trip.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/opcodes.lisp has the VR4300's table from binutils (tools/mipsgen,
;;;; target vr4300:3, plain MIPS III: binutils 2.44 has no VR4300 flag).
;;;; LLVM's assembler is a reference written apart from binutils.

(in-package :isa.mips)

;; [LLVMMC] llvm-mc23 -triple=mips64 -mcpu=mips3 -show-encoding (LLVM
;; 23.1.2), after ".set noreorder", the instructions of *VR-PROGRAM* in
;; the assembler's syntax: "ll $2,4($3)" "sc $4,-8($5)" "lld $6,16($7)"
;; "scd $8,0($9)" "dmult $10,$11" "dmultu $12,$13" "ddiv $zero,$14,$15"
;; "ddivu $zero,$16,$17" "mult $18,$19" "multu $20,$21" "div
;; $zero,$22,$23" "divu $zero,$24,$25" "mfc0 $2,$12" "mtc0 $3,$13" "dmfc0
;; $4,$14" "dmtc0 $5,$30" "eret" "tlbr" "tlbwi" "tlbwr" "tlbp" "cache
;; 0x19,16($4)" "sync" "lwl $2,1($3)" "lwr $2,4($3)" "swl $2,3($3)" "swr
;; $2,0($3)" "ldl $4,7($5)" "ldr $4,0($5)" "sdl $6,15($7)" "sdr $6,8($7)"
;; "lwu $8,4($9)" "lwc1 $f2,8($4)" "swc1 $f3,-4($5)" "ldc1 $f4,16($6)"
;; "sdc1 $f6,24($7)" "mfc1 $2,$f1" "mtc1 $3,$f2" "dmfc1 $4,$f3" "dmtc1
;; $5,$f4" "cfc1 $6,$31" "ctc1 $7,$31", the arithmetic, conversions and
;; compares as the list gives them ("add.s $f0,$f2,$f4" ...), "bc1f 8"
;; "bc1t -4" "bc1fl 16" "bc1tl 0" "dsll32 $2,$3,4" "daddiu $4,$5,-1".
(defparameter *llvm-vr-words*
  '(#xc0620004 #xe0a4fff8 #xd0e60010 #xf1280000 #x014b001c #x018d001d #x01cf001e #x0211001f
    #x02530018 #x02950019 #x02d7001a #x0319001b #x40026000 #x40836800 #x40247000 #x40a5f000
    #x42000018 #x42000001 #x42000002 #x42000006 #x42000008 #xbc990010 #x0000000f #x88620001
    #x98620004 #xa8620003 #xb8620000 #x68a40007 #x6ca40000 #xb0e6000f #xb4e60008 #x9d280004
    #xc4820008 #xe4a3fffc #xd4c40010 #xf4e60018 #x44020800 #x44831000 #x44241800 #x44a52000
    #x4446f800 #x44c7f800 #x46041000 #x462a4180 #x46051841 #x46262081 #x460b49c2 #x46307302
    #x46117b43 #x4636a483 #x46001044 #x462020c4 #x46003145 #x462041c5 #x46005247 #x462062c7
    #x46007346 #x462083c6 #x46201020 #x46801860 #x46a03120 #x46003961 #x46804a21 #x46a062a1
    #x46006ae4 #x462083a4 #x46008be5 #x4620a4a5 #x4600104c #x462020cc #x46003148 #x462041c8
    #x4600524d #x462062cd #x46007349 #x462083c9 #x4600944e #x4620a4ce #x4600b54a #x4620c5ca
    #x4600d64f #x4620e6cf #x4600f74b #x462007cb #x46020830 #x46241831 #x46062832 #x46283833
    #x460a4834 #x462c5835 #x460e6836 #x46307837 #x46128838 #x46349839 #x4616a83a #x4638b83b
    #x461ac83c #x463cd83d #x461ee83e #x4620f83f #x45000002 #x4501ffff #x45020004 #x45030000
    #x0003113c #x64a4ffff))

(defparameter *vr-program*
  '((ll 2 4 3) (sc 4 -8 5) (lld 6 16 7) (scd 8 0 9)
    (dmult 10 11) (dmultu 12 13) (ddiv 14 15) (ddivu 16 17)
    (mult 18 19) (multu 20 21) (div 22 23) (divu 24 25)
    (mfc0 2 12) (mtc0 3 13) (dmfc0 4 14) (dmtc0 5 30)
    (eret) (tlbr) (tlbwi) (tlbwr) (tlbp) (cache #x19 16 4) (sync)
    (lwl 2 1 3) (lwr 2 4 3) (swl 2 3 3) (swr 2 0 3)
    (ldl 4 7 5) (ldr 4 0 5) (sdl 6 15 7) (sdr 6 8 7) (lwu 8 4 9)
    (lwc1 2 8 4) (swc1 3 -4 5) (ldc1 4 16 6) (sdc1 6 24 7)
    (mfc1 2 1) (mtc1 3 2) (dmfc1 4 3) (dmtc1 5 4) (cfc1 6 31) (ctc1 7 31)
    (add.s 0 2 4) (add.d 6 8 10) (sub.s 1 3 5) (sub.d 2 4 6)
    (mul.s 7 9 11) (mul.d 12 14 16) (div.s 13 15 17) (div.d 18 20 22)
    (sqrt.s 1 2) (sqrt.d 3 4) (abs.s 5 6) (abs.d 7 8) (neg.s 9 10) (neg.d 11 12)
    (mov.s 13 14) (mov.d 15 16)
    (cvt.s.d 0 2) (cvt.s.w 1 3) (cvt.s.l 4 6) (cvt.d.s 5 7) (cvt.d.w 8 9) (cvt.d.l 10 12)
    (cvt.w.s 11 13) (cvt.w.d 14 16) (cvt.l.s 15 17) (cvt.l.d 18 20)
    (round.w.s 1 2) (round.w.d 3 4) (round.l.s 5 6) (round.l.d 7 8)
    (trunc.w.s 9 10) (trunc.w.d 11 12) (trunc.l.s 13 14) (trunc.l.d 15 16)
    (ceil.w.s 17 18) (ceil.w.d 19 20) (ceil.l.s 21 22) (ceil.l.d 23 24)
    (floor.w.s 25 26) (floor.w.d 27 28) (floor.l.s 29 30) (floor.l.d 31 0)
    (c.f.s 1 2) (c.un.d 3 4) (c.eq.s 5 6) (c.ueq.d 7 8) (c.olt.s 9 10) (c.ult.d 11 12)
    (c.ole.s 13 14) (c.ule.d 15 16) (c.sf.s 17 18) (c.ngle.d 19 20) (c.seq.s 21 22)
    (c.ngl.d 23 24) (c.lt.s 25 26) (c.nge.d 27 28) (c.le.s 29 30) (c.ngt.d 31 0)
    (bc1f 8) (bc1t -4) (bc1fl 16) (bc1tl 0) (dsll32 2 3 4) (daddiu 4 5 -1)))

(let ((words (mips-assemble :vr4300 *vr-program* #x80001000)))
  (format t "vr4300 assembler: ~D words~%" (length words))
  (loop for w in words for l in *llvm-vr-words* for x in *vr-program*
        do (unless (= w l)
             (error "vr4300 ~(~A~): ~8,'0X, LLVM ~8,'0X" (car x) w l))
           ;; the decoder finds each one
           (unless (eql (vr4300-decode w) (insn-index (find-insn 'vr4300 (car x))))
             (error "vr4300: ~8,'0X does not decode as ~(~A~)" w (car x))))
  (format t "vr4300: ~D words as LLVM's, each decoded as its instruction~%" (length words)))

;; random fields: encode, decode, the same fields; a catch-all (c0, c1, c1x,
;; c2, c2rsv) decodes as the more specific instruction that has the word:
;; counted as shadowed (c2rsv, with no fields, always as mfc2; c0's random
;; words with a TLB or ERET function, whose bits 24..6 are not decoded)
(let ((ok 0) (shadowed 0) (seed 7) (isa 'vr4300))
  (flet ((rnd (bits)
           (setq seed (mod (+ (* seed 1103515245) 12345) 2147483648))
           (ldb (byte bits 0) (ash seed -3))))
    (dolist (i (isa-insn-list isa))
      (dotimes (k 20)
        (let* ((plist (loop for (f pos w) in (insn-fields i)
                            append (list (intern (symbol-name f) :keyword) (rnd w))))
               (word (apply #'isa-encode isa (insn-name i) plist))
               (j (find (vr4300-decode word) (isa-insn-list isa) :key #'insn-index)))
          (cond ((and (eq j i) (equal (isa-fields-of isa (insn-name i) word) plist))
                 (incf ok))
                ((and j (= (logand word (insn-mask j)) (insn-match j))
                      (>= (logcount (insn-mask j)) (logcount (insn-mask i))))
                 (incf shadowed))
                (t (error "vr4300 ~(~A~) ~S: ~8,'0X does not decode back" (insn-name i) plist word)))))))
  (format t "vr4300: ~D instructions, round trips: ~D, decoded as another instruction with the word: ~D~%"
          (length (isa-insn-list 'vr4300)) ok shadowed))

;; what the VR4300 lacks: MIPS IV (movn, pref), the R5900's own (mult with
;; rd, mmi), the R3000A's rfe (its own entry, a reserved instruction)
(dolist (n '(movn movz pref madd mult1 lq paddw))
  (format t "vr4300 ~(~A~): ~:[none~;present~]~%" n (find n (isa-insn-list 'vr4300) :key #'insn-name)))
