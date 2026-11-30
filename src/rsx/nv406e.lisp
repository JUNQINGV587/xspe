;;;; nv406e.lisp - NV406E (the channel's DMA class): reference, semaphores; and the GCM driver methods.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A semaphore is a 32-bit word in the label area (or any DMA object's
;;;; memory). ACQUIRE stalls the FIFO until the word equals the value;
;;;; RELEASE writes it. RSX-RUN returns with status +RSX-BLOCKED+ on an
;;;; acquire that does not hold, and retries the whole command next time.

(in-package :lps3.rsx)

(define-rsx-registers
  (NV406E_SET_CONTEXT_DMA_SEMAPHORE #x0060)
  (NV406E_SEMAPHORE_OFFSET #x0064))

(defmethod-rsx NV406E_SET_REFERENCE #x0050 (value)
  "the value at REF of the control registers (once everything before is done)"
  (mem-write 32 (+ (rsx-control rsx) 8) value))

(defun rsx-semaphore-406e (rsx)
  (declare (type rsx rsx))
  (rsx-address rsx (reg NV406E_SET_CONTEXT_DMA_SEMAPHORE) (reg NV406E_SEMAPHORE_OFFSET)))

(defmethod-rsx NV406E_SEMAPHORE_ACQUIRE #x0068 (value)
  (unless (= (mem-read 32 (rsx-semaphore-406e rsx)) value)
    (setf (rsx-status rsx) +rsx-blocked+)))

(defmethod-rsx NV406E_SEMAPHORE_RELEASE #x006C (value)
  (mem-write 32 (rsx-semaphore-406e rsx) value))

;;; ---- the GCM driver's methods (the hypervisor's, in the real system) --------------------------------

(define-rsx-registers
  (GCM_SET_DRIVER_OBJECT #xE000)
  (GCM_DRIVER_QUEUE (#xE940 8 4) "TODO: display-buffer preparation")
  (GCM_SET_USER_COMMAND #xEB00 "TODO: raises the user interrupt (cellGcmSetUserHandler)"))

(defun rsx-flip (rsx buffer)
  "show display buffer BUFFER: the flip is done, label 1 (what cellGcmSetWaitFlip
   waits on) is cleared, the flip handler is owed a call, the presenter is told"
  (declare (type rsx rsx) (type u32 buffer))
  (setf (rsx-flip-buffer rsx) (ldb (byte 3 0) buffer)
        (rsx-flips rsx) (wrap 32 (+ (rsx-flips rsx) 1))
        (rsx-flip-status rsx) 0
        (rsx-flip-handlers rsx) (wrap 32 (+ (rsx-flip-handlers rsx) 1)))
  (unless (= (rsx-label-base rsx) 0)
    (dotimes (i 4)
      (mem-write 32 (+ (rsx-label-base rsx) #x10 (* 4 i)) 0)))
  (rsx-event rsx +rsx-event-flip+))

(defmethod-rsx GCM_FLIP_HEAD (#xE920 2 4) (value i)
  "flip head I to display buffer VALUE (bits 0..2)"
  (rsx-flip rsx value))

(defmethod-rsx GCM_FLIP_COMMAND #xFEAC (value)
  "the flip that cellGcmSetFlipCommand writes: display buffer VALUE"
  (rsx-flip rsx value))
