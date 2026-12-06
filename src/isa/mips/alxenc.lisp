;;;; alxenc.lisp - the Allegrex's encodings that have semantics of their own, apart from the other models'.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MADD and MADDU accumulate into HI:LO alone on the Allegrex, with no
;;;; destination register as the R5900's (ee.lisp) has: the same name, its
;;;; own encoding and semantics (allegrex.lisp). Loaded after gen/opcodes.lisp,
;;;; before any shared semantics expands (defmips.lisp, "DEFMIPSENC :own").

(in-package :isa.mips)

(defmipsenc madd "000000 rs:5 rt:5 0000000000011100" :in (:allegrex) :args "s,t" :own t)
(defmipsenc maddu "000000 rs:5 rt:5 0000000000011101" :in (:allegrex) :args "s,t" :own t)
