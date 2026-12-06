;;;; gekko.lisp - the PowerPC model of IBM's Gekko, the GameCube's CPU (a PowerPC 750).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A 32-bit big-endian PowerPC of the 750 family (a 750CXe with paired
;;;; singles, *(unverified)*): its registers are 32-bit (:xlen 32,
;;;; util.lisp's header), so it has none of the 64-bit instructions (no
;;;; :ppc64), no VMX (no :vmx) and no fsqrt or fsqrts (no :fsqrt: optional
;;;; in the architecture, and [DOLPHIN]'s table of the Gekko's instructions,
;;;; Interpreter_Tables.cpp, has neither). Its sizes: a 32-byte cache line
;;;; (dcbz clears 32 bytes, [DOLPHIN] Interpreter_LoadStore.cpp dcbz) and
;;;; reservation granule, and a timebase at the core clock (486 MHz) / 12,
;;;; 40.5 MHz ([DOLPHIN] SystemTimers.h TIMER_RATIO, SystemTimers.cpp
;;;; m_cpu_core_clock). Its results where Book I leaves them undefined are
;;;; a 750's as [DOLPHIN]'s interpreter gives them (g750-choice, util.lisp).
;;;; Its operating environment is described (:oea, oea.lisp: no HLE kernel
;;;; runs under a GameCube's program), it has the 32-bit PowerPC's mcrxr
;;;; (:ppc32), and its PVR reads #x00083214, a retail Gekko's ([DOLPHIN]
;;;; PowerPC.cpp, "gekko 2.4e (8SE) - retail HW2"). Its FPU is the paired
;;;; singles' (:paired-singles, ps.lisp): two singles in each FPR, single
;;;; results in both, a single multiply's C operand rounded to 25 bits, its
;;;; own estimate tables.

(in-package :isa.ppc)

(defmodel gekko :family ppc :isa ppu
  :doc "IBM Gekko (GameCube): a 32-bit PowerPC 750"
  :endian :big
  :xlen 32
  :features (:oea :ppc32 :paired-singles)
  :pvr #x00083214
  :cache-line 32
  :reservation 32
  :timebase-hz 40500000)
