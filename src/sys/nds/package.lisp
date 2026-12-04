;;;; package.lisp - the SYS.NDS package: the Nintendo DS machine.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The DS (src/sys/nds/README.md): the constants of its board (params.lisp),
;;;; its clock, events and interrupts (sched.lisp), its VRAM banks (vram.lisp),
;;;; its memory map under the ARM9 (bus.lisp), the registers at 04000000h
;;;; (io.lisp and the devices' files), the card image's loader (card.lisp,
;;;; key1.lisp), the direct boot (boot.lisp) and the ARM9's run loop (cpu.lisp).
;;;; The HLE areas (bios/, arm7/) are in this package too, as the Vita's HLE is
;;;; in SYS.VITA; nothing outside them depends on them: the machine calls the
;;;; hooks sched.lisp declares, which they define again.

(defpackage :sys.nds
  (:use :cl :core :lib :isa.a32)
  (:export
    ;; the board (params.lisp, sched.lisp)
    #:+bus-hz+ #:+line-cycles+ #:+frame-lines+ #:*cycles* #:*frames* #:*insns* #:*nds-stop*
    #:nds-irq-raise #:*ime* #:*ie* #:*if*
    ;; the VRAM as the engines see it (vram.lisp): the GPU's interface
    #:nds-vram-read #:nds-vram-write #:nds-pal-read #:nds-oam-read
    #:+vram-bga+ #:+vram-obja+ #:+vram-bgb+ #:+vram-objb+ #:+vram-lcdc+ #:+vram-tex+ #:+vram-texpal+
    #:+vram-bgexta+ #:+vram-objexta+ #:+vram-bgextb+ #:+vram-objextb+
    ;; the GPU's side (gpustub.lisp; the ndsgpu branch's files define them)
    #:nds-gpu-io-read #:nds-gpu-io-write #:nds-gpu-line #:nds-gpu-vblank #:nds-gx-fifo-wants-dma
    ;; the card (card.lisp), the boot (boot.lisp), the run (cpu.lisp)
    #:nds-load-card #:nds-card-say #:nds-boot #:nds-run-frame #:nds-say-summary
    #:nds-keys-update #:nds-display-hash #:*cpu* #:say-trail #:nds-power-on #:*frame-done*
    #:*opt-saves* #:*nds-deterministic* #:+main-base+ #:+main-size+))
