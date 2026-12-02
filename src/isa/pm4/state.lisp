;;;; state.lisp - the Liverpool machine: its registers, the command processor's own state, its events.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GPU reads its command buffers and every resource straight from the
;;;; guest's memory (the PS4 has one memory for the CPU and the GPU; its
;;;; addresses are the guest's own, below 2^32 here: src/sys/ps4/params.lisp).
;;;; The state is:
;;;;
;;;;   regs    the last value written to each register of the 64 Ki dword
;;;;           space (regs.lisp names the spaces)
;;;;   gfx     the abstract graphics state the registers derive (docs/gfx.md)
;;;;   draw    what the draw packets set that no register holds (the index
;;;;           buffer's base and size, the instance count) and the last draw
;;;;   irq     interrupts raised and not yet taken by the machine (bit 0: end
;;;;           of pipe, EVENT_WRITE_EOP/RELEASE_MEM with an interrupt); the
;;;;           machine (src/sys/ps4) takes them after each submission
;;;;
;;;; Events. Each draw and dispatch calls (PM4-EVENT lvp kind) once the
;;;; state is that of the draw. Here it does nothing; a consumer (the
;;;; presenter's pair, src/isel/pm4vk*.lisp) defines it again, as the RSX's
;;;; rsx-event (src/isa/rsx/state.lisp).

(in-package :isa.pm4)

(defconstant +lvp-ok+ 0)
(defconstant +lvp-error+ 1)            ; a malformed packet: the buffer's rest is skipped

(defconstant +pm4-event-draw+ 1)
(defconstant +pm4-event-dispatch+ 2)
(defconstant +pm4-event-eop+ 3)

(defconstant +irq-eop+ 1)              ; the graphics end-of-pipe interrupt (Gnm event #x40)
(defconstant +irq-flip+ 2)

(defstruct (lvp (:conc-name lvp-))
  (regs (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (65536)))
  (gfx (make-gfx) :type gfx)
  (status 0 :type u8)
  (ib-depth 0 :type u8)                  ; indirect buffers being run
  (ib-at (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)   ; the callers' places
   :type (simple-array (unsigned-byte 32) (4)))
  (ib-end (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  ;; draws
  (index-base 0 :type u64)
  (index-size 0 :type u32)
  (index-type 0 :type u32)               ; 0 16-bit, 1 32-bit (VGT_INDEX_TYPE)
  (instances 1 :type u32)
  (draw-count 0 :type u32)               ; the last draw's vertex or index count
  (draw-index 0 :type u1)                ; 1: the last draw was indexed
  (draw-first 0 :type u32)               ; its first index (DRAW_INDEX_OFFSET_2's offset)
  (dispatch-x 0 :type u32) (dispatch-y 0 :type u32) (dispatch-z 0 :type u32)
  (indirect-base 0 :type u64)            ; SET_BASE's (base index 1): DISPATCH_INDIRECT's arguments
  ;; interrupts not yet taken
  (irq 0 :type u32)
  ;; the GPU's clock (EOP timestamps): the machine sets it before a submission
  (clock 0 :type u64)
  ;; counters
  (packets 0 :type u64)
  (draws 0 :type u64)
  (dispatches 0 :type u64)
  (unknown 0 :type u64)                  ; packets of an opcode the processor does not run
  (irq-count 0 :type u64)
  (eop-count 0 :type u64)
  (event-count 0 :type u64)
  (waits-failed 0 :type u64)             ; WAIT_REG_MEM whose condition did not hold (not waited for)
  (last-op 0 :type u32))

(declaim (type lvp *lvp*))
(defvar *lvp* (make-lvp))

(defmacro pm4-reg (lvp r) `(aref (lvp-regs ,lvp) ,r))

(defun pm4-clear-state (lvp)
  "CLEAR_STATE: the context registers back to their reset values (0)"
  (declare (type lvp lvp))
  (let ((r (lvp-regs lvp)))
    (loop for i from +reg-context+ below (+ +reg-context+ 1024) do (setf (aref r i) 0)))
  nil)

(defun pm4-reset (lvp)
  (declare (type lvp lvp))
  (let ((r (lvp-regs lvp)))
    (dotimes (i 65536) (setf (aref r i) 0)))
  (setf (lvp-status lvp) +lvp-ok+ (lvp-ib-depth lvp) 0 (lvp-index-base lvp) 0 (lvp-index-size lvp) 0
        (lvp-index-type lvp) 0 (lvp-instances lvp) 1 (lvp-irq lvp) 0)
  nil)

(declaim (notinline pm4-event))
(defun pm4-event (lvp kind)
  "a draw, dispatch or end-of-pipe event while the state is that of the event (a consumer defines it again)"
  (declare (type lvp lvp) (type u8 kind) (ignorable lvp kind))
  nil)
