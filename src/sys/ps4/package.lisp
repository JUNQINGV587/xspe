;;;; package.lisp - the SYS.PS4 package: the PlayStation 4 machine.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS4's own parts (src/sys/ps4/README.md), on top of the Orbis
;;;; family's shared area (SYS.ORBIS): its display (display.lisp), its GPU's
;;;; submissions (gpu.lisp, the command processor being src/isa/pm4), its
;;;; libraries' HLE (hle/: VideoOut, Gnm), the run loop.

(defpackage :sys.ps4
  (:use :cl :core :lib :sys.orbis :isa.pm4)
  (:export
    #:display-register #:display-flip #:display-show #:display-tick #:+display-labels+ #:*dsp-flips* #:*dsp-shown*
    #:*dsp-current* #:*dsp-vblanks* #:*dsp-flip-arg*
    #:display-queue-flip #:display-vblank-due #:+dsp-refresh-insns+ #:*dsp-next-vblank* #:*dsp-q-count* #:*dsp-rate*
    #:gpu-submit #:gpu-take-irq #:*gpu-submits*))
