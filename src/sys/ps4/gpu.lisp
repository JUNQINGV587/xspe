;;;; gpu.lisp - the PS4's GPU in the machine: submissions to the graphics ring, its interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The command processor (src/isa/pm4) runs a submitted command buffer
;;;; at once, whole: the GPU is synchronous with the CPU here, so a fence
;;;; the GPU writes is there when the submitting call returns. Its clock is
;;;; the guest's (the CPU's instructions at 1.6 GHz, scaled to the GPU's
;;;; 800 MHz). Interrupts it raised wait in *lvp* until the machine's
;;;; libraries take them (gpu-take-irq): the HLE's Gnm turns the end of
;;;; pipe into its event queues' events (src/sys/ps4/hle/gnm.lisp).
;;;; Nothing here depends on the HLE.

(in-package :sys.ps4)

(declaim (type u64 *gpu-submits*))
(defparameter *gpu-submits* 0)

(defun gpu-submit (addr dwords)
  "run the command buffer of DWORDS dwords at ADDR -> its status (+lvp-ok+, +lvp-error+)"
  (declare (type u64 addr dwords))
  (let ((g *lvp*))
    (setf (lvp-clock g) (floor *cpu-insns* 2))
    (setq *gpu-submits* (+ *gpu-submits* 1))
    (let ((r (pm4-run g (wrap 32 addr) (wrap 32 dwords))))
      (say 2 "gpu: submit " (hex addr 8) " " (udec dwords) " dwords: packets " (udec (lvp-packets g))
           " draws " (udec (lvp-draws g)) " unknown " (udec (lvp-unknown g)))
      r)))

(defun gpu-take-irq ()
  "the interrupts raised since the last call (bits +irq-eop+ ...), cleared"
  (let ((i (lvp-irq *lvp*)))
    (setf (lvp-irq *lvp*) 0)
    i))
