;;;; run.lisp - the command processor: a type-3 opcode's dispatch, a buffer run with its indirect buffers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; After every file that defines packets (packet.lisp, gfx10.lisp): the dispatch is made from
;;;; *PM4-OPS* as they left it.

(in-package :isa.pm4)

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
