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
    ;; the first submission finds the registers in their power-on state: the clear state
    (when (= *gpu-submits* 0) (pm4-reset g))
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

;;; ---- the GPU's events ------------------------------------------------------------------------
;;; The machine is the consumer of the command processor's events
;;; (isa.pm4's pm4-event, defined again here as the PS3's present.lisp does
;;; rsx-event). For now: at --log 3, each program a draw or dispatch uses
;;; is listed once (its GCN instructions' names, src/isa/gcn's decoder) to
;;; the log, to see what a game's shaders need. The presenter's draws come
;;; here with the GCN -> SPIR-V translation (TODO).

(declaim (type (simple-array u64 (256)) *gpu-listed*) (type u32 *gpu-listed-count*))
(defparameter *gpu-listed* (make-array 256 :element-type 'u64 :initial-element 0))
(defparameter *gpu-listed-count* 0)

(defun gpu-list-program (kind address)
  "list the GCN program at ADDRESS once (to the log)"
  (declare (type u32 kind) (type u64 address))
  (when (or (= address 0) (>= *gpu-listed-count* 256)) (return-from gpu-list-program nil))
  (dotimes (i *gpu-listed-count*)
    (when (= (aref *gpu-listed* i) address) (return-from gpu-list-program nil)))
  (setf (aref *gpu-listed* *gpu-listed-count*) address)
  (setq *gpu-listed-count* (+ *gpu-listed-count* 1))
  (host-write-string (case kind (0 "gcn: vs ") (1 "gcn: ps ") (otherwise "gcn: cs "))) (host-write-hex address 8)
  (host-write-string ":")
  (let ((at (wrap 32 address)) (n 0))
    (declare (type u32 at n))
    (loop
      (when (>= n 2048) (return))
      (let* ((lo (mem-read 32 at :le)) (hi (mem-read 32 (+ at 4) :le)) (op (isa.gcn:gcn-decode lo hi)))
        (host-write-string " ")
        (isa.gcn:gcn-say-op op)
        ;; the size with a literal (v_madmk/v_madak's K too: src/isel/amdspvt.lisp)
        (setq at (wrap 32 (+ at (* 4 (isel::gcn-insn-dwords lo))))
              n (+ n 1))
        (when (or (= lo #xBF810000) (< (isa.gcn::gcn-format-of lo) 0)) (return))))
    (host-newline)
    ;; the program's words (for an outside disassembler: llvm-mc -triple=amdgcn -mcpu=bonaire --disassemble)
    (host-write-string "gcn-words ") (host-write-hex address 8) (host-write-string ":")
    (let ((p (wrap 32 address)))
      (declare (type u32 p))
      (loop
        (when (>= p at) (return))
        (host-write-string " 0x") (host-write-hex (mem-read 32 p :le) 8)
        (setq p (wrap 32 (+ p 4))))))
  (host-newline)
  nil)

(defun pm4-event (lvp kind)
  (declare (type lvp lvp) (type u8 kind))
  ;; the draw on the device (src/isel/pm4vk.lisp), when the presenter is open
  (when (= kind +pm4-event-draw+)
    (let ((skips pm4vk:*ps4-skips*))
      (pm4vk:present-ps4-draw lvp)
      (unless (= skips pm4vk:*ps4-skips*)
        (say 2 "gpu: draw " (udec (lvp-draws lvp)) " skipped: why " (udec pm4vk:*ps4-why*)
             " failed op " (hex pm4vk:*ps4-failed-op* 1) " walks " (udec (isel:gw-why pm4vk::*vs-walk*))
             " " (udec (isel:gw-why pm4vk::*ps-walk*)))
        ;; the opcode a translation failed on, by name
        (when (and (>= *fmt-verbose* 2) (> pm4vk:*ps4-failed-op* 0) (< pm4vk:*ps4-failed-op* #x10000))
          (host-write-string "gpu: failed opcode ")
          (isa.gcn:gcn-say-op (- pm4vk:*ps4-failed-op* 1))
          (host-newline)))))
  ;; a compute dispatch on the device (src/isel/pm4vkwg.lisp)
  (when (= kind +pm4-event-dispatch+)
    (let ((skips pm4vk:*ps4-dispatch-skips*))
      (pm4vk:present-ps4-dispatch lvp)
      (say 2 "gpu: dispatch " (udec (lvp-dispatches lvp)) " " (udec (lvp-dispatch-x lvp)) "x" (udec (lvp-dispatch-y lvp))
           "x" (udec (lvp-dispatch-z lvp)) " threads " (hex (pm4-reg lvp #x2E07) 1) " " (hex (pm4-reg lvp #x2E08) 1)
           " " (hex (pm4-reg lvp #x2E09) 1) " rsrc2 " (hex (pm4-reg lvp #x2E13) 1)
           " skips " (udec (- pm4vk:*ps4-dispatch-skips* skips)) " why " (udec pm4vk::*ps4-dispatch-why*)
           " failed op " (hex pm4vk:*ps4-failed-op* 1) " walk " (udec (isel:gw-why pm4vk::*cs-walk*)))))
  (when (>= *fmt-verbose* 2)
    (let ((gfx (lvp-gfx lvp)))
      (cond ((= kind +pm4-event-draw+)
             (gpu-list-program 0 (gs program (gfx-code shade-stage vertex) identity))
             (gpu-list-program 1 (gs program (gfx-code shade-stage fragment) identity)))
            ((= kind +pm4-event-dispatch+)
             (gpu-list-program 2 (ash (logior (pm4-reg lvp #x2E0C) (ash (ldb (byte 8 0) (pm4-reg lvp #x2E0D)) 32)) 8))))))
  nil)
