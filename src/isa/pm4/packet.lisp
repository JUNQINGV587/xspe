;;;; packet.lisp - PM4 packets: the command processor's instructions, and the processor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A command buffer is a sequence of PM4 packets, little-endian dwords. The
;;;; header's bits 31:30 give the type:
;;;;
;;;;   type 0  [15:0] a register, [29:16] count - 1: that many registers from it
;;;;   type 2  a one-dword filler
;;;;   type 3  [15:8] the opcode (IT_*), [29:16] the body's dwords - 1, [1] the
;;;;           shader type (compute), [0] predicated; a NOP of count #x3FFF is
;;;;           one dword
;;;;
;;;; Each type-3 opcode is a (defpm4 NAME OPCODE body): BODY runs with LVP,
;;;; A (the body's address) and N (its dwords) bound; (arg i) reads the
;;;; body's dword I. PM4-RUN runs a buffer to its end; INDIRECT_BUFFER runs
;;;; another (a stack of 4, not recursion: the command processor's own
;;;; nesting, the graphics ring calling an IB which may call one more).
;;;;
;;;; Memory written by packets (WRITE_DATA, EOP fences, DMA_DATA) is the
;;;; guest's. Waits (WAIT_REG_MEM) are not waited for: the processor runs a
;;;; submission whole, at once, so a condition that does not hold now never
;;;; will in it; it is counted (lvp-waits-failed) and the buffer goes on.
;;;;
;;;; Sources: the packet formats of AMD's "Sea Islands" PM4 programming
;;;; (the CP's IT_* opcodes and fields as Mesa's src/amd/common/sid.h
;;;; spells them, MIT) and shadPS4's src/video_core/amdgpu/pm4_cmds.h,
;;;; pm4_opcodes.h and liverpool.cpp [SHADPS4] (facts only, no code).

(in-package :isa.pm4)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *pm4-ops* nil "(name opcode fn), newest first"))

(defmacro defpm4 (name opcode &body body)
  (let ((fn (intern (format nil "PM4/~A" name) :isa.pm4)))
    (setq *pm4-ops* (cons (list name opcode fn) (remove opcode *pm4-ops* :key #'second)))
    `(defun ,fn (lvp a n)
       (declare (type lvp lvp) (type u32 a n) (ignorable lvp a n))
       (macrolet ((arg (i) `(mem-read 32 (wrap 32 (+ a (* 4 ,i))) :le)))
         ,@body)
       nil)))

(defmacro pm4-header (opcode body-dwords &optional (compute 0))
  "a type-3 header"
  `(logior #xC0000000 (ash (- ,body-dwords 1) 16) (ash ,opcode 8) (ash ,compute 1)))

(defmacro pm4-nop-header (body-dwords) `(pm4-header #x10 ,body-dwords))

(defmacro addr64 (lo hi) `(wrap 32 (logior (logand ,lo #xFFFFFFFC) (ash (logand ,hi #xFFFF) 32))))

(defun gpu-write (addr v bytes)
  (declare (type u32 addr bytes) (type u64 v))
  (if (= bytes 8)
      (mem-write 64 addr v :le)
      (mem-write 32 addr (wrap 32 v) :le))
  nil)

(defun eop-signal (lvp addr data-sel int-sel data)
  "an end-of-pipe fence: DATA-SEL says what is written at ADDR, INT-SEL whether the interrupt is raised"
  (declare (type lvp lvp) (type u32 addr data-sel int-sel) (type u64 data))
  (case data-sel
    (1 (gpu-write addr data 4))
    (2 (gpu-write addr data 8))
    ((3 4) (gpu-write addr (lvp-clock lvp) 8)))
  (setf (lvp-eop-count lvp) (+ (lvp-eop-count lvp) 1))
  (unless (= int-sel 0)
    (setf (lvp-irq lvp) (logior (lvp-irq lvp) +irq-eop+) (lvp-irq-count lvp) (+ (lvp-irq-count lvp) 1)))
  (pm4-event lvp +pm4-event-eop+)
  nil)

;;; ---- registers ------------------------------------------------------------------------------

(defun set-regs (lvp base a n)
  "SET_*_REG: the body's first dword is the offset from BASE, the rest the values"
  (declare (type lvp lvp) (type u32 base a n))
  (let ((r (+ base (logand (mem-read 32 a :le) #xFFFF))))
    (declare (type u32 r))
    (loop for i from 1 below n do
      (when (< (+ r i -1) 65536)
        (setf (aref (lvp-regs lvp) (+ r i -1)) (mem-read 32 (wrap 32 (+ a (* 4 i))) :le)))))
  nil)

(defpm4 set-config-reg #x68 (set-regs lvp +reg-config+ a n))
(defpm4 set-context-reg #x69 (set-regs lvp +reg-context+ a n))
(defpm4 set-sh-reg #x76 (set-regs lvp +reg-sh+ a n))
(defpm4 set-uconfig-reg #x79 (set-regs lvp +reg-uconfig+ a n))
(defpm4 clear-state #x12 (pm4-clear-state lvp))
(defpm4 context-control #x28)

;;; ---- draws and dispatches -------------------------------------------------------------------

(defun draw (lvp count indexed &optional (start 0))
  (declare (type lvp lvp) (type u32 count start) (type u1 indexed))
  (setf (lvp-draw-count lvp) count (lvp-draw-index lvp) indexed (lvp-draw-first lvp) start
        (lvp-draws lvp) (+ (lvp-draws lvp) 1))
  (pm4-derive lvp)
  (gfx-draw (lvp-gfx lvp) (if (= indexed 1) (gfx-code draw-kind indexed) (gfx-code draw-kind direct))
            count (lvp-instances lvp) 0 0 0)
  (pm4-trace-draw lvp)
  (pm4-event lvp +pm4-event-draw+)
  nil)

(defpm4 index-base #x26 (setf (lvp-index-base lvp) (addr64 (arg 0) (arg 1))))
(defpm4 index-buffer-size #x13 (setf (lvp-index-size lvp) (arg 0)))
(defpm4 index-type #x2A
  (setf (lvp-index-type lvp) (logand (arg 0) 3) (pm4-reg lvp +vgt-index-type+) (logand (arg 0) 3)))
(defpm4 num-instances #x2F (setf (lvp-instances lvp) (max 1 (arg 0))))
;; max_size, base lo, base hi, count, initiator
(defpm4 draw-index-2 #x27
  (setf (lvp-index-base lvp) (addr64 (arg 1) (arg 2)) (lvp-index-size lvp) (arg 0))
  (draw lvp (arg 3) 1))
;; max_size, offset (indices), count, initiator
(defpm4 draw-index-offset-2 #x35
  (draw lvp (arg 2) 1 (arg 1)))
;; count, initiator
(defpm4 draw-index-auto #x2D (draw lvp (arg 0) 0))
;; x, y, z, initiator
(defpm4 dispatch-direct #x15
  (setf (lvp-dispatch-x lvp) (arg 0) (lvp-dispatch-y lvp) (arg 1) (lvp-dispatch-z lvp) (arg 2)
        (lvp-dispatches lvp) (+ (lvp-dispatches lvp) 1))
  (pm4-event lvp +pm4-event-dispatch+))
;; base index (1: the draw/dispatch indirect arguments), address lo, hi [SHADPS4] (pm4_cmds.h
;; PM4CmdSetBase, liverpool.cpp SetBase)
(defpm4 set-base #x11
  (when (= (ldb (byte 4 0) (arg 0)) 1)
    (setf (lvp-indirect-base lvp) (addr64 (arg 1) (logand (arg 2) #xFFFF)))))
;; data offset (bytes from SET_BASE's address: x, y, z dwords there), initiator
;; [SHADPS4] (pm4_cmds.h PM4CmdDispatchIndirect)
(defpm4 dispatch-indirect #x16
  (let ((at (wrap 32 (+ (lvp-indirect-base lvp) (arg 0)))))
    (setf (lvp-dispatch-x lvp) (mem-read 32 at :le) (lvp-dispatch-y lvp) (mem-read 32 (+ at 4) :le)
          (lvp-dispatch-z lvp) (mem-read 32 (+ at 8) :le) (lvp-dispatches lvp) (+ (lvp-dispatches lvp) 1))
    (pm4-event lvp +pm4-event-dispatch+)))

;;; ---- memory and synchronisation -------------------------------------------------------------

;; control (dst_sel [11:8]: 0 register, 1/2/5 memory; wr_one_addr [16]), address lo, hi, data...
(defpm4 write-data #x37
  (let* ((c (arg 0)) (dst (ldb (byte 4 8) c)) (one (ldb (byte 1 16) c)))
    (if (= dst 0)
        (loop for i from 3 below n do
          (let ((r (+ (logand (arg 1) #xFFFF) (if (= one 1) 0 (- i 3)))))
            (when (< r 65536) (setf (aref (lvp-regs lvp) r) (arg i)))))
        (let ((at (addr64 (arg 1) (arg 2))))
          (loop for i from 3 below n do
            (gpu-write (if (= one 1) at (wrap 32 (+ at (* 4 (- i 3))))) (arg i) 4))))))

;; control (function [2:0], mem_space [4]), address lo, hi, reference, mask, interval
(defpm4 wait-reg-mem #x3C
  (let* ((c (arg 0)) (f (ldb (byte 3 0) c))
         (v (logand (if (= (ldb (byte 1 4) c) 1)
                        (mem-read 32 (addr64 (arg 1) (arg 2)) :le)
                        (aref (lvp-regs lvp) (logand (arg 1) #xFFFF)))
                    (arg 4)))
         (ref (arg 3))
         (ok (case f (0 t) (1 (< v ref)) (2 (<= v ref)) (3 (= v ref)) (4 (/= v ref))
               (5 (>= v ref)) (6 (> v ref)) (otherwise t))))
    (unless ok (setf (lvp-waits-failed lvp) (+ (lvp-waits-failed lvp) 1)))))

;; event control, address lo, (address hi [15:0], int_sel [25:24], data_sel [31:29]), data lo, hi
(defpm4 event-write-eop #x47
  (let ((c (arg 2)))
    (eop-signal lvp (addr64 (arg 1) c) (ldb (byte 3 29) c) (ldb (byte 2 24) c)
                (logior (arg 3) (ash (arg 4) 32)))))

;; event, (dst_sel [17:16], int_sel [26:24], data_sel [31:29]), address lo, hi, data lo, hi
(defpm4 release-mem #x49
  (let ((c (arg 1)))
    (eop-signal lvp (addr64 (arg 2) (arg 3)) (ldb (byte 3 29) c) (ldb (byte 3 24) c)
                (logior (arg 4) (ash (arg 5) 32)))))

;; event control, address lo, (address hi [15:0], command [31:29]: 2 store the data), data
(defpm4 event-write-eos #x48
  (when (= (ldb (byte 3 29) (arg 2)) 2)
    (gpu-write (addr64 (arg 1) (arg 2)) (arg 3) 4)))

(defpm4 event-write #x46 (setf (lvp-event-count lvp) (+ (lvp-event-count lvp) 1)))

;; control (dst_sel [21:20], src_sel [30:29]: 2 the data dword), src lo or data, src hi, dst lo, dst hi,
;; command (byte count [20:0])
(defpm4 dma-data #x50
  (let* ((c (arg 0)) (src (ldb (byte 2 29) c)) (dst (ldb (byte 2 20) c))
         (count (ldb (byte 21 0) (arg 5))) (to (addr64 (arg 3) (arg 4))))
    (when (or (= dst 0) (= dst 3))
      (cond ((= src 2)
             (say 2 "pm4: fill " (hex to 8) " bytes " (udec count) " with " (hex (arg 1) 8))
             (pm4-meta-cleared lvp to)
             (loop for i from 0 below (floor count 4) do (gpu-write (wrap 32 (+ to (* 4 i))) (arg 1) 4)))
            ((or (= src 0) (= src 3))
             (guest-move to (addr64 (arg 1) (arg 2)) count))))))

(defpm4 acquire-mem #x58)
(defpm4 surface-sync #x43)
(defpm4 pfp-sync-me #x42)
(defpm4 nop #x10)

;;; ---- the processor ------------------------------------------------------------------------

(defmacro define-pm4-dispatch ()
  (let ((ops (reverse *pm4-ops*)))
    `(progn
       (defun pm4-op (lvp op a n)
         "run type-3 opcode OP -> 1, or 0 when the processor does not have it"
         (declare (type lvp lvp) (type u32 op a n))
         (case op
           ,@(mapcar (lambda (o) `(,(second o) (,(third o) lvp a n) 1)) ops)
           (otherwise 0)))
       (defun pm4-op-name (op)
         (declare (type u32 op))
         (case op
           ,@(mapcar (lambda (o) `(,(second o) (host-write-string ,(string-downcase (symbol-name (first o))))))
                     ops)
           (otherwise (host-write-string "op ") (host-write-hex op 2)))
         nil))))
(define-pm4-dispatch)

(defun pm4-run (lvp addr dwords)
  "run the command buffer of DWORDS dwords at ADDR, and the indirect buffers it calls -> +lvp-ok+ or +lvp-error+"
  (declare (type lvp lvp) (type u32 addr dwords))
  (let ((at-stack (lvp-ib-at lvp)) (end-stack (lvp-ib-end lvp))
        (depth 0) (at addr) (end (wrap 32 (+ addr (* 4 dwords)))) (status +lvp-ok+))
    (declare (type u32 depth at end) (type u8 status))
    (loop
      (when (>= at end)
        (when (= depth 0) (return))
        (setq depth (- depth 1) at (aref at-stack depth) end (aref end-stack depth)))
      (when (< at end)
        (let* ((h (mem-read 32 at :le)) (type (ldb (byte 2 30) h)))
          (setf (lvp-packets lvp) (+ (lvp-packets lvp) 1))
          (cond
            ((= type 3)
             (let* ((op (ldb (byte 8 8) h)) (count (ldb (byte 14 16) h))
                    (n (if (and (= op #x10) (= count #x3FFF)) 0 (+ count 1)))
                    (a (wrap 32 (+ at 4))))
               (setf (lvp-last-op lvp) op)
               (setq at (wrap 32 (+ a (* 4 n))))
               (cond ((> at end) (setq status +lvp-error+ at end))
                     ((or (= op #x3F) (= op #x33))         ; INDIRECT_BUFFER (_CONST: the CE's, skipped)
                      (when (and (= op #x3F) (< depth 4))
                        (setf (aref at-stack depth) at (aref end-stack depth) end)
                        (setq depth (+ depth 1))
                        (let ((ib (addr64 (mem-read 32 a :le) (mem-read 32 (+ a 4) :le))))
                          (setq at ib end (wrap 32 (+ ib (* 4 (ldb (byte 20 0) (mem-read 32 (+ a 8) :le)))))))))
                     ((= (pm4-op lvp op a n) 0)
                      (setf (lvp-unknown lvp) (+ (lvp-unknown lvp) 1))
                      (when (>= *fmt-verbose* 2)
                        (host-write-string "pm4: ") (pm4-op-name op) (host-write-string " skipped") (host-newline))))))
            ((= type 0)
             (let ((r (ldb (byte 16 0) h)) (n (+ (ldb (byte 14 16) h) 1)))
               (dotimes (i n)
                 (when (< (+ r i) 65536)
                   (setf (aref (lvp-regs lvp) (+ r i)) (mem-read 32 (wrap 32 (+ at 4 (* 4 i))) :le))))
               (setq at (wrap 32 (+ at 4 (* 4 n))))))
            ((= type 2) (setq at (wrap 32 (+ at 4))))
            (t (setq status +lvp-error+ at end))))))
    (setf (lvp-status lvp) status)
    status))
