;;;; run.lisp - translating blocks, the block cache, and the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (rec-run cpu stop max) is a drop-in for (ppu-run cpu stop max)
;;;; (src/ppu/exec.lisp), with the same contract: run until pc = STOP, an
;;;; exception is pending, or MAX instructions ran; -> the number run. It
;;;; runs recompiled blocks where that keeps the contract (STOP is not inside
;;;; the block, the block fits in what is left of MAX) and steps the
;;;; interpreter otherwise.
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

(in-package :lps3.rec)

(defconstant +rec-max-insns+ 64)
(defconstant +rec-slots+ 65536)

(declaim (type (simple-array u64 (65536)) *rec-tag*)
         (type (simple-array u32 (65536)) *rec-entry*)
         (type (simple-array u8 (65536)) *rec-len*)
         (type u64 *rec-blocks* *rec-native* *rec-fallback* *rec-entered*))

(defparameter *rec-tag* (make-array 65536 :element-type '(unsigned-byte 64) :initial-element 0)
  "the guest address + 1 of the block in each slot (0: none)")
(defparameter *rec-entry* (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 0)
  "the block's entry, an offset in the code region")
(defparameter *rec-len* (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 0)
  "the block's guest instructions")
(defparameter *rec-blocks* 0 "blocks translated")
(defparameter *rec-native* 0 "guest instructions translated to native code")
(defparameter *rec-fallback* 0 "guest instructions translated to interpreter calls")
(defparameter *rec-entered* 0 "blocks run")

;; the interpreter for one instruction, called from recompiled code: one
;; step at (ppu-pc cpu); true when the block must be left (an exception,
;; or the instruction went elsewhere than the next one)
(define-entry rec-step "lps3_rec_step" (cpu)
  (declare (type ppu cpu))
  (let ((pc (ppu-pc cpu)))
    (ppu-step cpu)
    (or (/= (ppu-exc cpu) 0) (/= (ppu-pc cpu) (wrap 64 (+ pc 4))))))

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
      (let ((insn (mem-read 32 (+ pc (* 4 n)))))
        (if (and (> n 0) (rec-hook-p insn))
            (setq end t)                ; a hook starts its own block
            (progn
              (rec-native insn nil)
              (setq end (rec-ends-block-p insn))
              (setq n (+ n 1))))))
    (rec-choose-hot)
    ;; pass 2: the code
    (let ((entry (rec-emit-prologue)))
      (dotimes (i n)
        (let* ((at (wrap 64 (+ pc (* 4 i)))) (insn (mem-read 32 at)))
          (rec-begin-insn)
          (if (rec-native insn t)
              (setq *rec-native* (+ *rec-native* 1))
              (progn (rec-emit-fallback at i)
                     (setq *rec-fallback* (+ *rec-fallback* 1))))))
      (rec-emit-end (wrap 64 (+ pc (* 4 n))) n)
      (let ((at (host-code-commit *rec-code* *rec-pos*)))
        (when (= at +code-full+)
          (rec-reset)
          (setq at (host-code-commit *rec-code* *rec-pos*)))
        (setf (aref *rec-tag* slot) (wrap 64 (+ pc 1))
              (aref *rec-entry* slot) (+ at entry)
              (aref *rec-len* slot) n)
        (setq *rec-blocks* (+ *rec-blocks* 1))
        slot))))

(defun rec-lookup (pc)
  "the slot of the block at PC, translated if need be"
  (declare (type u64 pc))
  (let ((slot (rec-slot pc)))
    (if (= (aref *rec-tag* slot) (wrap 64 (+ pc 1)))
        slot
        (rec-translate pc))))

(defun rec-run-one (cpu stop max)
  "run the block at pc, or one instruction when the block would pass STOP
   or MAX (> 0) -> the instructions run"
  (declare (type ppu cpu) (type u64 stop) (type u32 max))
  (let* ((pc (ppu-pc cpu)) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
    (if (and (<= len max) (not (and (> stop pc) (< stop (+ pc (* 4 len))))))
        (progn
          (setq *rec-entered* (+ *rec-entered* 1))
          (host-code-run (aref *rec-entry* slot) cpu))
        (progn
          (ppu-step cpu)
          1))))

(defun rec-run (cpu stop max)
  "ppu-run's contract, with recompiled blocks"
  (declare (type ppu cpu) (type u64 stop) (type u32 max))
  (let ((n 0))
    (declare (type u32 n))
    (loop
      (when (or (= (ppu-pc cpu) stop) (/= (ppu-exc cpu) 0) (>= n max)) (return n))
      (setq n (+ n (rec-run-one cpu stop (- max n)))))))

;; the reference of host-code-run (hosts.lisp): what the block's code does,
;; by the interpreter, for a Lisp that cannot run machine code
(defun rec-reference-run (entry cpu)
  (let* ((slot (rec-slot (ppu-pc cpu))) (len (aref *rec-len* slot)) (n 0))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (ppu-pc cpu) entry))
    (loop
      (when (>= n len) (return n))
      (setq n (+ n 1))
      (when (rec-step cpu) (return n)))))

;;; ---- the HLE scheduler's step ---------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: the scheduler interprets, as without src/rec")

;; when the HLE is part of the build, its scheduler's step (sched-step, in
;; src/hle/sched.lisp: the ordinary instructions at pc) runs a block
(defmacro define-sched-step ()
  (let ((name (and (find-package :lps3.hle) (find-symbol "SCHED-STEP" :lps3.hle))))
    (when name
      `(defun ,name (cpu max)
         (declare (type ppu cpu) (type u64 max))
         (if (= *rec-enabled* 0)
             (progn (ppu-step cpu) 1)
             (rec-run-one cpu #xFFFFFFFFFFFFFFFF (min max #xFFFFFFFF)))))))

(define-sched-step)
