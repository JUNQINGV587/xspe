;;;; alxenc.lisp - the Allegrex's encodings apart from binutils' table: its own semantics, the fields it ignores.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MADD and MADDU accumulate into HI:LO alone on the Allegrex, with no
;;;; destination register as the R5900's (ee.lisp) has: the same name, its
;;;; own encoding and semantics (allegrex.lisp). The shifts and the bit
;;;; operations decode fewer bits than the table's encodings name
;;;; ([PSPAUTOTESTS] cpu/cpu_alu/shift_encodings, allegrex_encodings, which
;;;; run every value of the fields on the console): the shared semantics
;;;; under the Allegrex's own encodings, a "." a bit it ignores. Loaded after
;;;; gen/opcodes.lisp, before any shared semantics expands (defmips.lisp,
;;;; "DEFMIPSENC :own").

(in-package :isa.mips)

(defmipsenc madd "000000 rs:5 rt:5 0000000000011100" :in (:allegrex) :args "s,t" :own t)
(defmipsenc maddu "000000 rs:5 rt:5 0000000000011101" :in (:allegrex) :args "s,t" :own t)

;; SLL and SRA ignore rs, SLLV and SRAV sa; SRL and SRLV take rs's and sa's bit 0 as ROR's and RORV's
(defmipsenc sll "000000 ..... rt:5 rd:5 sa:5 000000" :in (:allegrex) :args "d,w,<" :pinfo (:wr-1 :rd-2))
(defmipsenc srl "000000 ....0 rt:5 rd:5 sa:5 000010" :in (:allegrex) :args "d,w,<" :pinfo (:wr-1 :rd-2))
(defmipsenc ror "000000 ....1 rt:5 rd:5 sa:5 000010" :in (:allegrex) :args "d,w,<" :pinfo (:wr-1 :rd-2))
(defmipsenc sra "000000 ..... rt:5 rd:5 sa:5 000011" :in (:allegrex) :args "d,w,<" :pinfo (:wr-1 :rd-2))
(defmipsenc sllv "000000 rs:5 rt:5 rd:5 ..... 000100" :in (:allegrex) :args "d,t,s" :pinfo (:wr-1 :rd-2 :rd-3))
(defmipsenc srlv "000000 rs:5 rt:5 rd:5 ....0 000110" :in (:allegrex) :args "d,t,s" :pinfo (:wr-1 :rd-2 :rd-3))
(defmipsenc rorv "000000 rs:5 rt:5 rd:5 ....1 000110" :in (:allegrex) :args "d,t,s" :pinfo (:wr-1 :rd-2 :rd-3))
(defmipsenc srav "000000 rs:5 rt:5 rd:5 ..... 000111" :in (:allegrex) :args "d,t,s" :pinfo (:wr-1 :rd-2 :rd-3))
;; SPECIAL3 function 20h ignores rs; its operation is sa's: 0xxx0 WSBH, 0xxx1 WSBW, 100xx SEB,
;; 110xx SEH, 1x1xx BITREV. Function 18h does nothing (SP3NOP, allegrex.lisp)
(defmipsenc wsbh "011111 ..... rt:5 rd:5 0...0 100000" :in (:allegrex) :args "d,w" :pinfo (:wr-1 :rd-2))
(defmipsenc wsbw "011111 ..... rt:5 rd:5 0...1 100000" :in (:allegrex) :args "d,w" :pinfo (:wr-1 :rd-2))
(defmipsenc seb "011111 ..... rt:5 rd:5 100.. 100000" :in (:allegrex) :args "d,w" :pinfo (:wr-1 :rd-2))
(defmipsenc seh "011111 ..... rt:5 rd:5 110.. 100000" :in (:allegrex) :args "d,w" :pinfo (:wr-1 :rd-2))
(defmipsenc bitrev "011111 ..... rt:5 rd:5 1.1.. 100000" :in (:allegrex) :args "d,w" :pinfo (:wr-1 :rd-2))
(defmipsenc sp3nop "011111 .................... 011000" :in (:allegrex) :args "" :own t)

;; VFPU forms binutils' table leaves out, which the console runs ([PSPAUTOTESTS] cpu/vfpu/undefined,
;; convert, vrnd): VDOT VHDP VSCL VDET of one lane, VDET of three and four, VCRSP's encoding at the
;; sizes .s and .p (it writes zeros), VC2I and VUC2I with the size bits of .q (the same operation),
;; VRNDS with its vd field set (ignored)
(defmipsenc vdot.s "011001001 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s0a,?t0a" :pinfo (:rd-c2))
(defmipsenc vhdp.s "011001100 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s0f,?t0a" :pinfo (:rd-c2))
(defmipsenc vscl.s "011001010 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s0a,?t0f" :pinfo (:rd-c2))
(defmipsenc vdet.s "011001110 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s0a,?t0f" :pinfo (:rd-c2))
(defmipsenc vdet.t "011001110 vt:7 1 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s2a,?t2f" :pinfo (:rd-c2))
(defmipsenc vdet.q "011001110 vt:7 1 vs:7 1 vd:7" :in (:allegrex) :args "?d0a,?s3a,?t3f" :pinfo (:rd-c2))
(defmipsenc vcrsp.s "111100101 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?v0f,?s0f,?t0f" :pinfo (:rd-c2))
(defmipsenc vcrsp.p "111100101 vt:7 0 vs:7 1 vd:7" :in (:allegrex) :args "?v1f,?s1f,?t1f" :pinfo (:rd-c2))
(defmipsenc vc2i.q "11010000001110011 vs:7 1 vd:7" :in (:allegrex) :args "?d3m,?s0f" :pinfo (:rd-c2))
(defmipsenc vuc2ifs.q "11010000001110001 vs:7 1 vd:7" :in (:allegrex) :args "?d3m,?s0f" :pinfo (:rd-c2))
(defmipsenc vrnds.s "11010000001000000 vs:7 0 ......." :in (:allegrex) :args "?s0f" :pinfo (:rd-c2))
;; VTFM2 VTFM3 VTFM4 at the sizes the table leaves out (vfpu.lisp DEFINE-VFPU-TFM)
(defmipsenc vtfm2.t "111100001 vt:7 1 vs:7 0 vd:7" :in (:allegrex) :args "?v1f,?s4f,?t1f" :pinfo (:rd-c2))
(defmipsenc vtfm2.q "111100001 vt:7 1 vs:7 1 vd:7" :in (:allegrex) :args "?v1f,?s4f,?t1f" :pinfo (:rd-c2))
(defmipsenc vtfm3.s "111100010 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?v2f,?s5f,?t0f" :pinfo (:rd-c2))
(defmipsenc vtfm3.q "111100010 vt:7 1 vs:7 1 vd:7" :in (:allegrex) :args "?v2f,?s5f,?t2f" :pinfo (:rd-c2))
(defmipsenc vtfm4.s "111100011 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?v3f,?s6f,?t0f" :pinfo (:rd-c2))
(defmipsenc vtfm4.p "111100011 vt:7 0 vs:7 1 vd:7" :in (:allegrex) :args "?v3f,?s6f,?t1f" :pinfo (:rd-c2))
;; VCMOVT and VCMOVF ignore bit 20 ([PSPAUTOTESTS] cpu/vfpu/undefined)
(defmipsenc vcmovt.s "11010010101.0 vmcond:3 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s0a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovf.s "11010010101.1 vmcond:3 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0a,?s0a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovt.p "11010010101.0 vmcond:3 0 vs:7 1 vd:7" :in (:allegrex) :args "?d1a,?s1a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovf.p "11010010101.1 vmcond:3 0 vs:7 1 vd:7" :in (:allegrex) :args "?d1a,?s1a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovt.t "11010010101.0 vmcond:3 1 vs:7 0 vd:7" :in (:allegrex) :args "?d2a,?s2a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovf.t "11010010101.1 vmcond:3 1 vs:7 0 vd:7" :in (:allegrex) :args "?d2a,?s2a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovt.q "11010010101.0 vmcond:3 1 vs:7 1 vd:7" :in (:allegrex) :args "?d3a,?s3a,?e" :pinfo (:rd-c2))
(defmipsenc vcmovf.q "11010010101.1 vmcond:3 1 vs:7 1 vd:7" :in (:allegrex) :args "?d3a,?s3a,?e" :pinfo (:rd-c2))
;; VMMUL of a 1 x 1 matrix: a single's product ([PSPAUTOTESTS] cpu/vfpu/undefined)
(defmipsenc vmmul.s "111100000 vt:7 0 vs:7 0 vd:7" :in (:allegrex) :args "?d0f,?s0f,?t0f" :pinfo (:rd-c2))
