;;;; block.lisp - translating blocks, and the block table.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What the guest provides (its pair glue, ppcx86.lisp): (rec-fetch addr) its instruction
;;;; word at ADDR, (rec-native insn emit) its emitters (gen.lisp),
;;;; (rec-ends-block-p insn), (rec-hook-p insn) (an instruction its run loop
;;;; dispatches itself, which only starts a block), and the hooks emit.lisp
;;;; lists.
;;;;
;;;; A block is the straight run of guest instructions from its address up
;;;; to the first that may change the flow of control (rec-ends-block-p), at
;;;; most +rec-max-insns+. Its translation takes two passes: one counts the
;;;; guest GPRs the native instructions use and gives the most used ones the
;;;; alias registers, the other writes the code. Blocks are kept in a
;;;; direct-mapped table keyed by guest address; a block that is replaced
;;;; stays in the code region until the region is full, when everything is
;;;; dropped. Guest code is assumed not to change once run (no
;;;; invalidation yet; rec-reset drops every block).

(in-package :rec)

(defconstant +rec-max-insns+ 64)
(defconstant +rec-slots+ 65536)

(declaim (type (simple-array u64 (65536)) *rec-tag*)
         (type (simple-array u32 (65536)) *rec-entry*)
         (type (simple-array u8 (65536)) *rec-len*)
         (type (simple-array u64 (65536)) *rec-mask*)
         (type u64 *rec-blocks* *rec-native* *rec-fallback* *rec-entered* *rec-ran* *rec-ran-native*))

(defparameter *rec-tag* (make-array 65536 :element-type '(unsigned-byte 64) :initial-element 0)
  "the guest address + 1 of the block in each slot (0: none)")
(defparameter *rec-entry* (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 0)
  "the block's entry, an offset in the code region")
(defparameter *rec-len* (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 0)
  "the block's guest instructions")
(defparameter *rec-mask* (make-array 65536 :element-type '(unsigned-byte 64) :initial-element 0)
  "which of the block's guest instructions are native (bit i: the i-th)")
(defparameter *rec-blocks* 0 "blocks translated")
(defparameter *rec-native* 0 "guest instructions translated to native code")
(defparameter *rec-fallback* 0 "guest instructions translated to interpreter calls")
(defparameter *rec-entered* 0 "blocks run")
(defparameter *rec-ran* 0 "guest instructions run by blocks")
(defparameter *rec-ran-native* 0 "of those, natively")

(defun rec-reset ()
  "drop every block"
  (dotimes (i +rec-slots+) (setf (aref *rec-tag* i) 0))
  (host-code-reset)
  nil)

(defun rec-slot (pc)
  (declare (type u64 pc))
  (ldb (byte 16 2) pc))

(defun rec-translate (pc)
  "translate the block at guest address PC into slot (rec-slot pc)"
  (declare (type u64 pc))
  (let ((n 0) (end nil) (slot (rec-slot pc)))
    (declare (type u32 n))
    ;; pass 1: the block's extent and its register uses
    (dotimes (g 32) (setf (aref *rec-uses* g) 0))
    (setq *rec-temps-max* 0)
    (loop
      (when (or end (>= n +rec-max-insns+)) (return))
      (let ((insn (rec-fetch (wrap 64 (+ pc (* 4 n))))))
        (if (and (> n 0) (rec-hook-p insn))
            (setq end t)                ; a hook starts its own block
            (progn
              (setq *rec-insn-pc* (wrap 64 (+ pc (* 4 n))))
              (rec-native insn nil)
              (setq end (rec-ends-block-p insn))
              (setq n (+ n 1))))))
    (rec-choose-hot)
    ;; pass 2: the code
    (let ((entry (rec-emit-prologue)) (mask 0))
      (declare (type u64 mask))
      (dotimes (i n)
        (let* ((at (wrap 64 (+ pc (* 4 i)))) (insn (rec-fetch at)))
          (rec-begin-insn)
          (setq *rec-insn-pc* at)
          (if (rec-native insn t)
              (setq *rec-native* (+ *rec-native* 1) mask (logior mask (ash 1 i)))
              (progn (rec-emit-fallback at i insn)
                     (setq *rec-fallback* (+ *rec-fallback* 1))))))
      (rec-emit-end (wrap 64 (+ pc (* 4 n))) n)
      (let ((at (host-code-commit *rec-code* *rec-pos*)))
        (when (= at +code-full+)
          (rec-reset)
          (setq at (host-code-commit *rec-code* *rec-pos*)))
        (setf (aref *rec-tag* slot) (wrap 64 (+ pc 1))
              (aref *rec-entry* slot) (+ at entry)
              (aref *rec-len* slot) n
              (aref *rec-mask* slot) mask)
        (setq *rec-blocks* (+ *rec-blocks* 1))
        slot))))

(defun rec-count-run (slot n)
  "count a run of block SLOT that ran N guest instructions (the first N)"
  (declare (type u32 n))
  (setq *rec-ran* (+ *rec-ran* n)
        *rec-ran-native* (+ *rec-ran-native*
                            (logcount (if (>= n 64)
                                          (aref *rec-mask* slot)
                                          (logand (aref *rec-mask* slot) (- (ash 1 n) 1))))))
  n)

(defun rec-lookup (pc)
  "the slot of the block at PC, translated if need be"
  (declare (type u64 pc))
  (let ((slot (rec-slot pc)))
    (if (= (aref *rec-tag* slot) (wrap 64 (+ pc 1)))
        slot
        (rec-translate pc))))

