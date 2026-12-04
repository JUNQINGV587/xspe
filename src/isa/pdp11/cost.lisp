;;;; cost.lisp - what a PDP-11 instruction takes on each model: the handbooks' timing tables as facts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A PDP-11's time is a sum over its addressing modes [PDP11PH] (1979)
;;;; Appendix B "Instruction Timing": Instr Time = SRC Time + DST Time +
;;;; EF Time (execute and fetch); a single operand instruction has no SRC
;;;; Time, a branch, jump or trap only its own. The tables give each part
;;;; by mode; the units here are nanoseconds (the handbook's microseconds
;;;; times 1000).
;;;;
;;;;   :kd11e  B.2, the PDP-11/34A, the core memory column (MM11-DP)
;;;;           (pdp1134, pdp1134f)
;;;;   :kb11c  8.5, the PDP-11/70, all reads cache hits (a miss adds
;;;;           1020 per read cycle) (pdp1170, pdp1170f)
;;;;   :kd11f  [LSI11PH] Appendix B, B.1, the LSI-11 (lsi11, lsi11kev):
;;;;           Basic Time by DST mode 0 and 1-7, plus SRC and DST Time,
;;;;           words and bytes apart; the KEV11's EIS with its own SRC
;;;;           Time. "Times are typical; processor timing can vary
;;;;           +-20%"
;;;;   :kb11a  [PDP1145H] Appendix B, B.1, the PDP-11/45, the core column
;;;;           (MOS and bipolar memory are faster), laid out as the 11/70's
;;;;           (pdp1145, pdp1145f)
;;;;   :kdj11a [KDJ11AUG] Appendix A, Tables A-1 to A-6, the KDJ11-A
;;;;           (j11): reads from the cache; the memory write time of a
;;;;           write ("+" in the tables) is not added. The modes' times
;;;;           are those of R0-R6 (the PC's differ: an immediate, mode 27,
;;;;           is cheaper). HALT, RESET and WAIT are "TBD" there: no row
;;;;
;;;; A row: names, then :ef (the EF time; two values: by DST mode 0 and
;;;; 1-7; three, on the 11/45 and 11/70, a double operand's columns: SRC
;;;; and DST mode 0, SRC mode 1-7 and DST mode 0, DST mode 1-7), :src t
;;;; (add the SRC time) or :src KEY (the SRC times under KEY: the
;;;; LSI-11's bytes, its EIS), :dst CLASS (add the DST time of that class), :by-dst (the whole time by DST mode), :by-dst-src (MOV on
;;;; the 11/70: EF by DST mode, for SRC mode 0 and 1-7), :taken/:not (a
;;;; branch). A byte instruction is its word instruction's row unless a
;;;; row names it (the LSI-11's). The
;;;; handbook's additions per bit or per shift (MUL, ASH, ASHC), for an odd
;;;; byte, for a DST of R7, and DIV's range are not added: the row is the
;;;; least time.
;;;;
;;;; Some rows are not the least time: the LSI-11's DIV (78 us, the only
;;;; figure, "Worst Case"), its MUL (24 us, both operands under 256), the
;;;; J-11's DIV (34 cycles, "Other"; by zero is 5). Gaps: the FP11's and
;;;; the FIS's times ([PDP11PH] B.2's FP11-A table, 8.5's FP11-C,
;;;; [PDP1145H] B.3, [LSI11PH] B.1's FIS, [KDJ11AUG] Table A-13) are not
;;;; entered: neither is described yet. Core's generic cost model
;;;; prices a body by its kinds of operation (docs/cost.md); a time by
;;;; addressing mode has no form there (docs/cost.md, "Known gaps").

(in-package :isa.pdp11)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *pdp11-timing*
    '((:kd11e
       :src (0 1130 1330 2370 1280 2570 2570 3800)
       :dst ((:modify 0 1620 1770 2900 1770 3000 3100 4290)
             (:mov 0 930 930 2170 1130 2220 2370 3500)
             (:shift 0 1420 1570 2700 1620 2800 2900 4090)
             (:test 0 1130 1280 2420 1330 2520 2620 3800)
             (:mtps 0 950 1130 2260 1130 2260 2440 3570)
             (:mfps 0 640 640 1950 820 1950 2130 3260)
             (:mxpi 0 980 1320 2200 1180 2200 2400 3590))
       :rows
       (((add sub bic bis xor) :ef 2030 :src t :dst :modify)
        ((cmp bit) :ef 2030 :src t :dst :test)
        ((mov) :ef 1830 :src t :dst :mov)
        ((clr com inc dec adc sbc) :ef 1830 :dst :modify)
        ((tst) :ef 1830 :dst :test)
        ((neg) :ef 2030 :dst :modify)
        ((swab) :ef 2030 :dst :shift)
        ((ror rol asr asl) :ef 2180 :dst :shift)
        ((mtps) :ef 2990 :dst :mtps)
        ((mfps) :ef 1990 :dst :mfps)
        ((mul) :ef 8820 :dst :test)
        ((div) :ef 12480 :dst :test)
        ((ash ashc) :ef 4180 :dst :test)
        ((mfpi mfpd) :ef 3070 :dst :mxpi)
        ((mtpi mtpd) :ef 3370 :dst :mxpi)
        ((br bne beq bpl bmi bvc bvs bcc bcs bge blt bgt ble bhi blos) :taken 2180 :not 1630)
        ((sob) :taken 2380 :not 1980)
        ((jmp) :by-dst (nil 1830 2180 3120 2030 3070 3070 4250))
        ((jsr) :by-dst (nil 3320 3470 4400 3320 4400 4600 5690))
        ((rts) :ef 3320) ((mark) :ef 4270) ((rti rtt) :ef 4600)
        ((nop clc clv clz cln ccc sec sev sez sen scc) :ef 2030)
        ((halt wait) :ef 1680) ((reset) :ef 100000000)
        ((iot emt sys bpt) :ef 7320)))
      (:kb11c
       :src (0 300 300 750 450 900 600 1050)
       :dst ((:modify 0 300 300 750 450 900 600 1050))
       :rows
       (((add sub bic bis) :ef (300 450 1200) :src t :dst :modify)
        ((cmp bit) :ef (300 450 450) :src t :dst :modify)
        ((xor) :ef (300 300 1200) :src t :dst :modify)
        ((mov) :src t :by-dst-src ((300 450) (1200 1200) (1200 1200) (1650 1650) (1350 1350)
                                   (1800 1800) (1500 1650) (1950 2100)))
        ((clr com inc dec adc sbc rol asl swab sxt ror asr) :ef (300 1200) :dst :modify)
        ((neg) :ef (750 1500) :dst :modify)
        ((tst) :ef (300 450) :dst :modify)
        ((ash ashc) :ef (750 900) :dst :modify)
        ((mul) :ef 3300 :src t) ((div) :ef 7050 :src t)
        ((mfpi mfpd) :ef 1500 :src t)
        ((mtpi mtpd) :by-dst (900 1650 1650 2100 1800 2250 2100 2550))
        ((br bne beq bpl bmi bvc bvs bcc bcs bge blt bgt ble bhi blos) :taken 600 :not 300)
        ((sob) :taken 600 :not 750)
        ((jmp) :by-dst (nil 900 900 1200 900 1350 1050 1500))
        ((jsr) :by-dst (nil 1950 1950 2250 1950 2400 2100 2550))
        ((rts) :ef 1050) ((mark) :ef 900) ((rti rtt) :ef 1500)
        ((nop clc clv clz cln ccc sec sev sez sen scc) :ef 600)
        ((halt) :ef 1050) ((wait) :ef 450) ((reset) :ef 10000000)
        ((iot emt sys bpt) :ef 3300) ((spl) :ef 600)))
      (:kd11f
       :src (0 1400 1400 3500 2100 4200 4200 6300)
       :src8 (0 1050 1050 3150 1750 3850 3850 5950)
       :srceis (350 2100 2800 3150 2800 3850 3850 5600)
       :dst ((:word 0 2100 2100 4200 2800 4900 4900 6650)
             (:byte 0 1750 1750 4200 2450 4900 4550 7000)
             (:jmp 0 700 1400 2100 1400 2800 2800 4900))
       :rows
       (((mov) :ef (3500 2450) :src t :dst :word)
        ((add xor sub bic bis) :ef (3500 4200) :src t :dst :word)
        ((cmp bit) :ef (3500 3150) :src t :dst :word)
        ((movb bicb bisb) :ef (3850 3850) :src :src8 :dst :byte)
        ((cmpb bitb) :ef (3150 2800) :src :src8 :dst :byte)
        ((clr) :ef (3850 4200) :dst :word)
        ((inc adc dec sbc) :ef (4200 4900) :dst :word)
        ((com neg) :ef (4200 4550) :dst :word)
        ((rol asl) :ef (3850 4550) :dst :word)
        ((tst) :ef (4200 3850) :dst :word)
        ((ror) :ef (5250 5950) :dst :word)
        ((asr) :ef (5600 6300) :dst :word)
        ((clrb comb negb rolb aslb) :ef (3850 4200) :dst :byte)
        ((incb decb sbcb adcb) :ef (3850 4550) :dst :byte)
        ((tstb) :ef (3850 3500) :dst :byte)
        ((rorb) :ef (4200 4900) :dst :byte)
        ((asrb) :ef (4550 5950) :dst :byte)
        ((swab) :ef (4200 3850) :dst :word)
        ((sxt) :ef (5950 6650) :dst :word)
        ((mfps) :ef (4900 6650) :dst :byte)
        ((mtps) :ef (7000 7000) :dst :byte)
        ((jmp) :ef 3500 :dst :jmp) ((jsr) :ef 5250 :dst :jmp)
        ((br bne beq bpl bmi bvc bvs bcc bcs bge blt bgt ble bhi blos) :taken 3500 :not 3500)
        ((sob) :taken 4900 :not 4200)
        ((nop clc clv clz cln ccc sec sev sez sen scc) :ef 3500)
        ((rts) :ef 5250) ((mark) :ef 11550) ((rti rtt) :ef 8750)
        ((emt sys) :ef 16800) ((iot bpt) :ef 18550)
        ((wait) :ef 6300) ((halt) :ef 5600) ((reset) :ef 105950)
        ((mul) :ef 24000 :src :srceis) ((div) :ef 78000 :src :srceis)
        ((ash ashc) :ef 10100 :src :srceis)))
      (:kb11a
       :src (0 830 830 1810 980 1960 1730 2710)
       :dst ((:modify 0 830 830 1810 980 1960 1730 2710))
       :rows
       (((add sub bic bis) :ef (900 1050 2000) :src t :dst :modify)
        ((cmp bit) :ef (900 1050 1130) :src t :dst :modify)
        ((xor) :ef (900 900 2000) :src t :dst :modify)
        ((mov) :src t :by-dst-src ((900 1050) (2000 1950) (2000 1950) (2980 3050) (2150 2030)
                                   (3130 3130) (2900 3050) (3880 3960)))
        ((clr com inc dec adc sbc rol asl swab sxt ror asr) :ef (900 2000) :dst :modify)
        ((neg) :ef (1280 2180) :dst :modify)
        ((tst) :ef (900 1130) :dst :modify)
        ((ash ashc) :ef (1280 1430) :dst :modify)
        ((mul) :ef 3830 :src t) ((div) :ef 7830 :src t)
        ((mfpi mfpd) :ef 2180 :src t)
        ((mtpi mtpd) :by-dst (2030 2930 2930 4030 3010 4110 4030 5010))
        ((br bne beq bpl bmi bvc bvs bcc bcs bge blt bgt ble bhi blos) :taken 1130 :not 900)
        ((sob) :taken 1130 :not 1280)
        ((jmp) :by-dst (nil 1430 1430 2260 1430 2410 2180 3160))
        ((jsr) :by-dst (nil 2630 2630 3460 2630 3610 3380 4360))
        ((rts) :ef 2110) ((mark) :ef 2030) ((rti rtt) :ef 3160)
        ((nop clc clv clz cln ccc sec sev sez sen scc) :ef 1130)
        ((halt) :ef 1050) ((wait) :ef 450) ((reset) :ef 10000000)
        ((iot emt sys bpt) :ef 5260) ((spl) :ef 1130)))
      (:kdj11a
       :src (0 534 534 1068 801 1335 1068 1602)
       :dst ((:read1 0 534 534 1068 801 1335 1068 1602)
             (:read2 0 801 801 1335 1068 1602 1335 1869)
             (:write 0 534 534 1068 801 1335 1068 1602)
             (:modify 0 801 801 1335 1068 1602 1335 1869))
       :rows
       (((add sub bic bis xor) :ef 267 :src t :dst :modify)
        ((cmp bit) :ef 267 :src t :dst :read2)
        ((mov) :ef 267 :src t :dst :write)
        ((clr sxt mfps) :ef 267 :dst :write)
        ((swab com inc dec neg adc sbc rol ror asl asr) :ef 267 :dst :modify)
        ((tst) :ef 267 :dst :read1)
        ((mfpi mfpd) :ef 1335 :dst :read1) ((mtps) :ef 2136 :dst :read1)
        ((mtpi mtpd) :ef 801 :dst :write) ((csm) :ef 7476 :dst :read1)
        ((mul) :ef 5874 :dst :read1) ((div) :ef 9078 :dst :read1)
        ((ash) :ef 1068 :dst :read1) ((ashc) :ef 1335 :dst :read1)
        ((br bne beq bpl bmi bvc bvs bcc bcs bge blt bgt ble bhi blos) :taken 1068 :not 534)
        ((sob) :taken 1335 :not 801)
        ((iot emt sys bpt) :ef 5340) ((mark) :ef 2670)
        ((jmp) :by-dst (nil 1068 1602 1335 1335 1602 1602 1869))
        ((jsr) :by-dst (nil 2403 2670 2670 2670 2937 2670 3204))
        ((rts) :ef 1602) ((rti rtt) :ef 2403)
        ((mfpt) :ef 534) ((nop clc clv clz cln ccc sec sev sez sen scc) :ef 801)
        ((spl) :ef 1869))))
    "the timing tables (header)")

  (defparameter *pdp11-model-timing*
    '((:lsi11 . :kd11f) (:lsi11kev . :kd11f) (:pdp1134 . :kd11e) (:pdp1134f . :kd11e)
      (:pdp1145 . :kb11a) (:pdp1145f . :kb11a) (:pdp1170 . :kb11c) (:pdp1170f . :kb11c)
      (:j11 . :kdj11a))
    "the table of each model that has one")

  (defun pdp11-word-name (name)
    "a byte instruction's word instruction (movb -> mov), else NAME"
    (let ((s (symbol-name name)))
      (if (and (> (length s) 1) (char-equal (char s (1- (length s))) #\B)
               (find (intern (subseq s 0 (1- (length s))) :isa.pdp11) (pdp11-encodings) :key #'first))
          (intern (subseq s 0 (1- (length s))) :isa.pdp11)
          name)))

  (defun pdp11-insn-time (m name &key (src 0) (dst 0) (taken t))
    "-> the nanoseconds of instruction NAME on model M (a keyword) with the
     SRC and DST addressing modes (0-7) and, for a branch, TAKEN; nil when
     M has no table or the table no row for NAME (header)"
    (let* ((tab (cdr (assoc (cdr (assoc m *pdp11-model-timing*)) *pdp11-timing*)))
           (w (pdp11-word-name name))
           (row (and tab (flet ((row-of (n) (find-if (lambda (r) (member (symbol-name n) (first r) :test #'string=
                                                                          :key #'symbol-name))
                                                        (getf tab :rows))))
                           (or (row-of name) (row-of w))))))
      (when row
        (let* ((p (rest row)) (ef (getf p :ef)) (cls (getf p :dst)))
          (cond
            ((getf p :taken) (if taken (getf p :taken) (getf p :not)))
            ((getf p :by-dst) (nth dst (getf p :by-dst)))
            (t (+ (cond ((getf p :by-dst-src) (let ((c (nth dst (getf p :by-dst-src)))) (if (> src 0) (second c) (first c))))
                        ((null ef) 0)
                        ((atom ef) ef)
                        ((= (length ef) 2) (if (> dst 0) (second ef) (first ef)))
                        ((> dst 0) (third ef))
                        ((> src 0) (second ef))
                        (t (first ef)))
                  (let ((k (getf p :src))) (if k (nth src (getf tab (if (eq k t) :src k))) 0))
                  (if cls (nth dst (rest (assoc cls (getf tab :dst)))) 0))))))))

  (defun pdp11-insn-cost-units (m name)
    "the price of instruction NAME on model M: its time with register
     operands (a branch taken), in nanoseconds; nil without a fact (header)"
    (pdp11-insn-time m name :src 0 :dst (if (member (symbol-name (pdp11-word-name name)) '("JMP" "JSR") :test #'string=) 1 0))))
