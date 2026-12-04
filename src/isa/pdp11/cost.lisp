;;;; cost.lisp - what a PDP-11 instruction takes on each model: the Processor Handbook's timing tables as facts.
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
;;;;
;;;; A row: names, then :ef (the EF time; on the 11/70 a double operand's
;;;; three columns: SRC and DST mode 0, SRC mode 1-7 and DST mode 0, DST
;;;; mode 1-7), :src t (add the SRC time), :dst CLASS (add the DST time of
;;;; that class), :by-dst (the whole time by DST mode), :by-dst-src (MOV on
;;;; the 11/70: EF by DST mode, for SRC mode 0 and 1-7), :taken/:not (a
;;;; branch). A byte instruction is its word instruction's row. The
;;;; handbook's additions per bit or per shift (MUL, ASH, ASHC), for an odd
;;;; byte, for a DST of R7, and DIV's range are not added: the row is the
;;;; least time.
;;;;
;;;; Gaps: the LSI-11 (lsi11, lsi11kev), the 11/45 (pdp1145, pdp1145f) and
;;;; the J-11 have no table here (the 1979 handbook has none; the LSI-11
;;;; and 11/45 handbooks are at bitsavers, not yet read): their price is
;;;; nil. The FP11's times (B.2's FP11-A table, 8.5's FP11-C) are not
;;;; entered: the FP11 is not described yet. Core's generic cost model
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
        ((iot emt sys bpt) :ef 3300) ((spl) :ef 600))))
    "the timing tables (header)")

  (defparameter *pdp11-model-timing*
    '((:pdp1134 . :kd11e) (:pdp1134f . :kd11e) (:pdp1170 . :kb11c) (:pdp1170f . :kb11c))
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
           (row (and tab (find-if (lambda (r) (member (symbol-name w) (first r) :test #'string= :key #'symbol-name))
                                  (getf tab :rows)))))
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
                  (if (getf p :src) (nth src (getf tab :src)) 0)
                  (if cls (nth dst (rest (assoc cls (getf tab :dst)))) 0))))))))

  (defun pdp11-insn-cost-units (m name)
    "the price of instruction NAME on model M: its time with register
     operands (a branch taken), in nanoseconds; nil without a fact (header)"
    (pdp11-insn-time m name :src 0 :dst (if (member (symbol-name (pdp11-word-name name)) '("JMP" "JSR") :test #'string=) 1 0))))
