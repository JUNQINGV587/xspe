;;;; exec.lisp - RV64 as a guest: the executor, decoder, step and run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after every file with DEFRVs. The same shape as the PowerPC's
;;;; (src/isa/ppc/exec.lisp): one step fetches the 32-bit little-endian word
;;;; at pc, sets npc to pc + 4, runs the instruction (a taken branch
;;;; overwrites npc) and moves npc to pc. An exception is left in rv64-exc
;;;; with pc at the instruction; the run loop's caller decides what to do.

(in-package :isa.rv64)

(defun rv64-illegal (cpu insn)
  (declare (type rv64 cpu) (type (unsigned-byte 32) insn) (ignore insn))
  (setf (rv64-exc cpu) +exc-illegal+))

;; (rv64-execute cpu insn) and (rv64-decode insn) -> the instruction's index
;; or -1, decision trees made from the DEFRV encodings (src/core/isa.lisp)
(define-executor rv64-execute rv64 :illegal rv64-illegal)
(define-decoder rv64-decode rv64)

(defun rv64-fetch (addr)
  "the instruction word at ADDR: 32 bits, little-endian"
  (declare (type (unsigned-byte 64) addr))
  (rv-load 32 addr))

(defun rv64-step (cpu)
  (declare (type rv64 cpu))
  (let ((insn (rv64-fetch (rv64-pc cpu))))
    (setf (rv64-npc cpu) (wrap 64 (+ (rv64-pc cpu) 4)))
    (rv64-execute cpu insn)
    (when (= (rv64-exc cpu) 0)
      (setf (rv64-pc cpu) (rv64-npc cpu)))))

;; step until pc = STOP, an exception is pending, or MAX steps ran; -> the
;; number of steps (the contract of ppu-run, which a recompiler's run loop
;; replaces, docs/rec.md)
(defun rv64-run (cpu stop max)
  (declare (type rv64 cpu) (type (unsigned-byte 64) stop) (type (unsigned-byte 32) max))
  (let ((n 0))
    (declare (type (unsigned-byte 32) n))
    (loop
      (when (or (= (rv64-pc cpu) stop) (/= (rv64-exc cpu) 0) (>= n max)) (return n))
      (rv64-step cpu)
      (setq n (+ n 1)))))
