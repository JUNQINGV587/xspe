;;;; exec.lisp - the PICA200 shader unit as a guest: the decoder, the executor, one step and its scopes, a run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after sem.lisp. A run (PICA-RUN) starts at an entry word and
;;;; ends at END; the last word of the program memory is always an END
;;;; (Azahar's guard against unterminated geometry shaders) [SCARLETNX]. A
;;;; word that matches no encoding (the opcodes nihstro does not name) does
;;;; nothing, as ScarletNX's decoder does, and is counted (PICA-UNKNOWN)
;;;; *(unverified on hardware)*.
;;;;
;;;; After each step the scopes close, in the order CALL, IF, LOOP, as in
;;;; ScarletNX's snx_ctr_shader_run (Azahar's RunInterpreter) [SCARLETNX]
;;;; [AZAHAR]:
;;;;  - CALL: while the innermost call's end is the word after this one, it
;;;;    returns (up to four at once; the fourth leaves the pc as it is,
;;;;    which Azahar says the hardware does);
;;;;  - IF: when the innermost IF's else part starts after this word, the
;;;;    run skips to its end;
;;;;  - LOOP: at the innermost loop's last word, or on a BREAK, aL grows by
;;;;    the increment; the body runs again while its count lasts, else the
;;;;    run goes on after it (aL taken back only inside an outer loop).
;;;; A jump at the end of a scope is therefore not taken: the scope's end
;;;; is compared with the word after the jump, not with its target.

(in-package :isa.pica)

(defun pica-illegal (cpu insn)
  (declare (type pica cpu) (type u32 insn) (ignore insn))
  (setf (pica-unknown cpu) (wrap 32 (+ (pica-unknown cpu) 1)))
  nil)

(define-executor pica-execute pica :illegal pica-illegal)
(define-decoder pica-decode pica)

(defun pica-close-scopes (cpu old)
  "the scopes that end after the word OLD close (CALL, IF, LOOP); the pc moves as they say"
  (declare (type pica cpu) (type u32 old))
  (let ((next (wrap 32 (+ old 1))) (stop 0))
    (declare (type u32 next) (type (unsigned-byte 1) stop))
    (dotimes (i 4)
      (if (and (= stop 0) (> (pica-calls cpu) 0) (= (aref (pica-call-end cpu) (- (pica-calls cpu) 1)) next))
          (progn
            (when (< i 3)
              (setf (pica-pc cpu) (aref (pica-call-ret cpu) (- (pica-calls cpu) 1)))
              (setq next (pica-pc cpu)))
            (setf (pica-calls cpu) (- (pica-calls cpu) 1)))
          (setq stop 1))))
  (when (and (> (pica-ifs cpu) 0) (= (aref (pica-if-else cpu) (- (pica-ifs cpu) 1)) (wrap 32 (+ old 1))))
    (setf (pica-pc cpu) (aref (pica-if-end cpu) (- (pica-ifs cpu) 1))
          (pica-ifs cpu) (- (pica-ifs cpu) 1)))
  (when (and (> (pica-loops cpu) 0)
             (or (= (aref (pica-loop-end cpu) (- (pica-loops cpu) 1)) (wrap 32 (+ old 1))) (= (pica-brk cpu) 1)))
    (let ((n (- (pica-loops cpu) 1)))
      (setf (aref (pica-addr cpu) 2) (wrap 32 (+ (aref (pica-addr cpu) 2) (aref (pica-loop-inc cpu) n))))
      (if (and (= (pica-brk cpu) 0) (> (aref (pica-loop-down cpu) n) 0))
          (setf (aref (pica-loop-down cpu) n) (- (aref (pica-loop-down cpu) n) 1)
                (pica-pc cpu) (aref (pica-loop-entry cpu) n))
          (progn
            (setf (pica-pc cpu) (aref (pica-loop-end cpu) n))
            (when (> (pica-loops cpu) 1)
              (setf (aref (pica-addr cpu) 2) (aref (pica-loop-prev cpu) n)))
            (setf (pica-loops cpu) n)))))
  nil)

(defun pica-step (cpu)
  "the word at the pc (END past the program memory's last word), then the scopes that end after it"
  (declare (type pica cpu))
  (let* ((old (pica-pc cpu))
         (insn (if (< old (- +pica-code-words+ 1)) (aref (pica-code cpu) old) (ash #x22 26))))
    (declare (type u32 old insn))
    (setf (pica-brk cpu) 0 (pica-npc cpu) (wrap 32 (+ old 1)))
    (pica-execute cpu insn)
    (setf (pica-pc cpu) (pica-npc cpu))
    (when (= (pica-exc cpu) 0)
      (pica-close-scopes cpu old)))
  nil)

(defun pica-run (cpu entry limit)
  "run the program from word ENTRY until END, an exception or LIMIT steps -> the steps run. The registers and
   uniforms are as the caller left them (the inputs loaded)"
  (declare (type pica cpu) (type u32 entry limit))
  (pica-reset-registers cpu)
  (setf (pica-pc cpu) entry)
  (loop
    (when (or (= (pica-done cpu) 1) (/= (pica-exc cpu) 0) (>= (pica-steps cpu) limit))
      (return))
    (pica-step cpu)
    (setf (pica-steps cpu) (+ (pica-steps cpu) 1)))
  (pica-steps cpu))
