;;;; lsi11kev.lisp - the PDP-11 model lsi11kev: the LSI-11 with the KEV11 option, EIS and FIS.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/03): no processor
;;;; modes (always kernel) and a PSW of one byte, reached by MTPS and MFPS
;;;; only; no MMU (16-bit addresses), no stack limit, no odd address trap
;;;; (a word access takes the even word); the base set with MARK RTT SOB
;;;; SXT XOR, not MFPI MTPI MFPD MTPD.
;;;; The KEV11 adds MUL DIV ASH ASHC and the FIS ([PDP11AH] Appendix C,
;;;; fis.lisp).
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel lsi11kev :family pdp11
  :doc "the LSI-11 (KD11-F, PDP-11/03) with the KEV11 EIS/FIS option"
  :modes nil
  :psw-mask #o377
  :mmu nil
  :par-mask 0 :pdr-mask 0 :mmr0-mask 0 :mmr3-mask 0
  :stack-limit nil
  :jmp-reg-vector #o4
  :fpu :fis :fp-option nil
  :mfpt nil
  :features (:rti-trace))
(defisa lsi11kev :width 16 :endian :little :state pdp11 :doc "PDP-11, the model lsi11kev")
