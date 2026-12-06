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
