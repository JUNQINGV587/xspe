;;;; gpu.lisp - the PS5's GPU in the machine: submissions to the graphics ring, flips, interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The command processor (src/isa/pm4, with gfx10's packets) runs a
;;;; submitted command buffer at once, whole, as the PS4's does
;;;; (src/sys/ps4/gpu.lisp): the GPU is synchronous with the CPU, its clock the
;;;; guest's (the CPU's instructions at 1.6 GHz, halved). What the machine
;;;; adds is the PS5's flip: libSceAgc writes it into the command buffer as a
;;;; tag in SQ_THREAD_TRACE_USERDATA_2 (bits 31:24 #xC7, the flip mode in
;;;; 11:8, the buffer in 7:3, #x1F none), the flip argument in
;;;; SQ_THREAD_TRACE_USERDATA_3, then a RELEASE_MEM that writes the buffer's
;;;; label and interrupts (KytyPS5's src/libs/agc.cpp, set_flip, and
;;;; src/graphics/guest_gpu/pm4.h [KYTYPS5]). The tag marks a flip pending;
;;;; the end of pipe after it queues it on the display (src/sys/orbis/display.lisp).
;;;; Interrupts wait in *lvp* until the machine's libraries take them
;;;; (gpu-take-irq). Nothing here depends on the HLE.

(in-package :sys.ps5)

(defconstant +flip-tag+ #xC7)

(declaim (type u64 *gpu-submits* *gpu-flip-index* *gpu-flips*) (type u8 *gpu-flip-pending*))
(defparameter *gpu-submits* 0)
(defparameter *gpu-flip-pending* 0)
(defparameter *gpu-flip-index* 0)
(defparameter *gpu-flips* 0)

(defun gpu-submit (addr dwords)
  "run the command buffer of DWORDS dwords at ADDR -> its status (+lvp-ok+, +lvp-error+)"
  (declare (type u64 addr dwords))
  (let ((g *lvp*))
    ;; the first submission finds the registers in their power-on state: the clear state
    (when (= *gpu-submits* 0) (pm4-reset g))
    (setf (lvp-clock g) (floor *cpu-insns* 2))
    (setq *gpu-submits* (+ *gpu-submits* 1))
    (let ((r (pm4-run g (wrap 32 addr) (wrap 32 dwords))))
      (say 2 "gpu: submit " (hex addr 8) " " (udec dwords) " dwords: packets " (udec (lvp-packets g))
           " draws " (udec (lvp-draws g)) " unknown " (udec (lvp-unknown g)) " waits failed "
           (udec (lvp-waits-failed g)))
      r)))

(defun gpu-take-irq ()
  "the interrupts raised since the last call (bits +irq-eop+ ...), cleared"
  (let ((i (lvp-irq *lvp*)))
    (setf (lvp-irq *lvp*) 0)
    i))

(defun pm4-event (lvp kind)
  (declare (type lvp lvp) (type u8 kind))
  (cond ((= kind +pm4-event-userdata+)
         (let ((v (pm4-reg lvp +reg-userdata-2+)))
           (when (= (ldb (byte 8 24) v) +flip-tag+)
             (setq *gpu-flip-pending* 1 *gpu-flip-index* (ldb (byte 5 3) v)))))
        ((and (= kind +pm4-event-eop+) (= *gpu-flip-pending* 1))
         (setq *gpu-flip-pending* 0 *gpu-flips* (+ *gpu-flips* 1))
         (say 2 "gpu: flip to " (udec *gpu-flip-index*) " argument " (hex (lvp-userdata lvp) 1))
         ;; buffer #x1F: none (a flip that shows nothing, -1)
         (display-queue-flip (if (= *gpu-flip-index* #x1F) #xFFFFFFFF *gpu-flip-index*) (lvp-userdata lvp))))
  nil)
