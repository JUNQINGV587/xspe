;;;; package.lisp - the SYS.GBA package: the Nintendo Game Boy Advance machine.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GBA (src/sys/gba/README.md): the constants of its board (params.lisp),
;;;; its clock, events and interrupts (sched.lisp), its memory map under the
;;;; CPU with each access's cycles (bus.lisp), the cartridge (cart.lisp), the
;;;; LCD's timing (lcd.lisp), the registers at 04000000h (io.lisp), the CPU's
;;;; run loop (cpu.lisp) and the state the BIOS's boot leaves (boot.lisp). The
;;;; HLE BIOS (bios/) is in this package too, as the DS's is in SYS.NDS;
;;;; nothing outside it depends on it: the machine calls the hooks sched.lisp
;;;; declares, which it defines again.

(defpackage :sys.gba
  (:use :cl :core :lib :isa.a32)
  (:export
    ;; the board (params.lisp, sched.lisp)
    #:+cpu-hz+ #:+line-cycles+ #:+frame-lines+ #:*cycles* #:*frames* #:*insns* #:*gba-stop* #:*frame-done*
    #:gba-irq-raise #:*ime* #:*ie* #:*if* #:*cpu*
    ;; the cartridge (cart.lisp), the boot (boot.lisp), the run (cpu.lisp)
    #:gba-load-cart #:gba-cart-say #:gba-boot #:gba-power-on #:gba-run-frame #:gba-say-summary #:gba-keys-update
    #:say-trail #:+ewram-base+ #:+ewram-size+ #:+iwram-base+ #:+iwram-size+ #:*opt-saves* #:*gba-deterministic*
    ;; the display (gpu.lisp)
    #:gba-frame-hash #:*gba-frame*))
