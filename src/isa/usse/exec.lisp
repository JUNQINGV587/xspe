;;;; exec.lisp - the USSE as a guest: the decoder, the executor, the guard predicate, one step, a program's run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after every file with DEFUSSEs. Where encodings overlap (VBW's
;;;; "01 op:3" holds VPCK's, VTST's and VTSTMSK's opcodes; SPEC holds the
;;;; special instructions), the decoder takes the most specific one, which
;;;; is the order of usse.decode's groups (checked by usse_enc).
;;;;
;;;; The guard of an instruction (USSE-PREDICATE) is ScarletNX's predicate()
;;;; (Vita3K's usse_program_analyzer.cpp get_predicate) [SCARLETNX]
;;;; [VITA3K]: 0 none, 1-4 P0-P3, 5 !P0, 6 !P1, 7 PN, 8 !P2. PN and !P2 are
;;;; refused (:unsupported): no source says what PN is.
;;;;
;;;; A program is a run of 64-bit little-endian words in the USSE's memory (USSE-MEM: the guest's, or
;;;; the device memory where the SGX is the GPU host); it
;;;; runs from its first word until the pc passes its last (USSE-RUN). A
;;;; branch's target counts from the branch (BR, semm.lisp).

(in-package :isa.usse)

(defun usse-illegal (cpu insn)
  (declare (type usse cpu) (type (unsigned-byte 64) insn) (ignore insn))
  (with-isa (usse) (raise :illegal)))

(define-executor usse-execute usse :illegal usse-illegal)
(define-decoder usse-decode usse)

(defun usse-predicate (insn)
  "the guard of INSN: 0 none, 1-4 P0-P3, 5 !P0, 6 !P1, 7 PN, 8 !P2 (ScarletNX predicate())"
  (declare (type (unsigned-byte 64) insn))
  (let ((op (ldb (byte 5 59) insn)))
    (cond ((= op 0) (ldb (byte 2 56) insn))
          ((<= op 3) (case (ldb (byte 3 56) insn) (0 0) (1 1) (2 2) (3 3) (4 5) (5 6) (6 8) (otherwise 0)))
          ((<= op 5) (case (ldb (byte 2 56) insn) (0 0) (1 1) (2 5) (otherwise 7)))
          ((and (>= op #x10) (<= op #x15)) (case (ldb (byte 2 57) insn) (0 0) (1 1) (2 2) (otherwise 5)))
          ((= op #x1F)
           (let ((category (ldb (byte 2 52) insn)) (extra (ldb (byte 1 54) insn)) (op2 (ldb (byte 3 56) insn)))
             (cond ((= category 0) (if (= extra 1) 0 op2))
                   ((and (= category 3) (= op2 1)) (case (ldb (byte 2 41) insn) (0 0) (1 5) (2 6) (otherwise 1)))
                   ((and (= category 2) (= op2 4)) (ldb (byte 3 41) insn))
                   ((and (= category 3) (= op2 3)) (case (ldb (byte 2 41) insn) (0 0) (1 1) (2 2) (otherwise 5)))
                   (t 0))))
          (t (ldb (byte 3 56) insn)))))

(defun usse-guard (cpu pred)
  "1 when the guard PRED holds"
  (declare (type usse cpu) (type (unsigned-byte 4) pred))
  (with-isa (usse)
    (cond ((= pred 0) 1)
          ((<= pred 4) (reg-field pred p (- pred 1)))
          ((<= pred 6) (logxor 1 (reg-field pred p (- pred 5))))
          (t (setf (usse-why cpu) +why-encoding+) (raise :unsupported) 0))))

(defun usse-step (cpu insn)
  "one instruction at the pc: its guard, then its semantics; the pc then the next one or the branch's target"
  (declare (type usse cpu) (type (unsigned-byte 64) insn))
  (with-isa (usse)
    (setf (usse-npc cpu) (wrap 32 (+ (usse-pc cpu) 1)) (usse-exc cpu) 0)
    (when (= (usse-guard cpu (usse-predicate insn)) 1)
      (usse-execute cpu insn))
    (when (= (usse-exc cpu) 0)
      (setf (usse-pc cpu) (usse-npc cpu))))
  nil)

(defun usse-run (cpu address count limit)
  "run the program of COUNT words at ADDRESS from its first, until the pc passes it, a kill, an exception or
   LIMIT steps -> the steps run"
  (declare (type usse cpu) (type (unsigned-byte 32) address count limit))
  (setf (usse-pc cpu) 0)
  (loop
    (when (or (>= (usse-pc cpu) count) (/= (usse-exc cpu) 0) (= (usse-killed cpu) 1) (>= (usse-steps cpu) limit))
      (return))
    (usse-step cpu (usse-mem 64 (wrap 32 (+ address (* 8 (usse-pc cpu))))))
    (setf (usse-steps cpu) (+ (usse-steps cpu) 1)))
  (usse-steps cpu))
