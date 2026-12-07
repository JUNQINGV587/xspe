;;;; base.lisp - the GBA's build-time parameters of src/sys/gbads, the area it shares with the DS.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What differs between the GBA and the DS in src/sys/gbads is a constant
;;;; here (XSPE_GBADS_PARAMS, machine.cmake), never a run-time test
;;;; (docs/design.md, "Zero cost"). The names are those of
;;;; src/sys/nds/base.lisp.

(in-package :sys.gbads)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *board-name* "gba" "the machine's name, first in its messages")
  (defparameter *board-cpu* "the CPU" "the CPU, as the messages name it"))

(defconstant +ev-count+ 7)              ; the event slots (sched.lisp): the LCD, the four timers, the sound's two
(defconstant +irq-mask+ #x3FFF)         ; IE and IF have 14 bits
(defconstant +bios-start+ 0)            ; the BIOS's range, 0-3FFFh: a pc there is the HLE BIOS's
(defconstant +bios-end+ #x4000)
(defconstant +bios-fetch-cycles+ 1)     ; the BIOS's code takes the bus too: its fetch, one cycle
(defconstant +insns-per-cycle+ 0)       ; 0: the bus counts each access's cycles (bus.lisp)
(defconstant +bios-idle-irq-cycles+ 0)   ; an IRQ with no handler set returns after these
(defconstant +bios-flags-width+ 16)     ; the bits of IntrWait's flags word the game's handler sets
(defconstant +bios-wait-regs+ 1)        ; the GBA's BIOS leaves R11, R0 and R2 at its waits (mGBA's tests)
(defconstant +board-cpus+ 1)          ; the one CPU
(defconstant +code-lines+ 1152)         ; the recompiler's lines of code: EWRAM's, IWRAM's 256-byte lines (bus.lisp)
