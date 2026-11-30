;;;; bus0.lisp - the PS2's EE sees memory through the machine's bus: set before the MIPS ISA loads.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; src/isa/mips/state.lisp, "A machine's bus": with CL-USER::*MIPS-BUS*
;;;; true, MIPS-LOAD and MIPS-STORE (every load, store and fetch) call
;;;; ISA.MIPS::MIPS-BUS-READn / -WRITEn, which src/sys/ps2/bus.lisp defines
;;;; (the EE's memory map). Loaded by machine.cmake right after the core.

(in-package :cl-user)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *mips-bus* t))
