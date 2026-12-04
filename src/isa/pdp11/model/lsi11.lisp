;;;; lsi11.lisp - the PDP-11 model lsi11: the LSI-11 (KD11-F, the 11/03) with the KEV11 option, EIS and FIS.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11PH] [SIMH] pdp11_cpumod.h (11/03): no processor modes (always
;;;; kernel) and a PSW of one byte, reached by MTPS and MFPS only; no MMU
;;;; (16-bit addresses), no stack limit, no odd address trap (a word access
;;;; takes the even word); the limited EIS (MARK RTT SOB SXT XOR), not
;;;; MFPI MTPI MFPD MTPD. The KEV11 option adds the EIS's MUL DIV ASH ASHC
;;;; and the FIS (fis.lisp) *(unverified: [SIMH] lists both as options of
;;;; the 11/03)*. The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel lsi11 :family pdp11
  :doc "the LSI-11 (KD11-F, PDP-11/03) with the KEV11 EIS/FIS option"
  :modes nil
  :psw-mask #o377
  :mmu nil
  :par-mask 0 :pdr-mask 0 :mmr0-mask 0 :mmr3-mask 0
  :stack-limit nil
  :jmp-reg-vector #o4
  :fpu :fis
  :mfpt nil
  :features (:rti-trace))
(defisa lsi11 :width 16 :endian :little :state pdp11 :doc "PDP-11, the model lsi11")
