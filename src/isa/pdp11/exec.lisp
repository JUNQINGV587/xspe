;;;; exec.lisp - the PDP-11 guest role: per model the executor, decoder, step and run; the reserved and not-described encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Per model M (DEFINE-PDP11-CPU): M-EXECUTE (cpu insn) runs the
;;;; instruction word INSN, M-DECODE (insn) gives its index, M-STEP (cpu)
;;;; makes one step, M-RUN (cpu n) up to N steps, M-START (cpu pc sp)
;;;; starts a test program (kernel mode, priority 7).
;;;;
;;;; A step, as [SIMH]'s loop: a trap request or an interrupt is served
;;;; (exc.lisp), and that is the step; else, unless WAIT waits, the T bit
;;;; requests its trap for after the instruction, MMR1 is cleared and MMR2
;;;; takes the PC (an MMU not frozen), the word is fetched at the PC in I
;;;; space (an odd PC is an odd address abort), R7 set past it (step-begin
;;;; 2) and the semantics run. A raise becomes a trap request; an abort
;;;; is backed out first (back-out: the registers and R7 as they were
;;;; before the instruction). The PC is R7 after the instruction (step-end).
;;;;
;;;; An encoding of the model's table without semantics is refused
;;;; (+refused-undescribed+): the step stops with stop 3 and pdp11-refused
;;;; names it. A word outside the table is a reserved instruction (vector
;;;; 10); on a model with the FP11, a word 170000-177777 outside the
;;;; table is the FP11's illegal opcode (fpp.lisp).
;;;;
;;;; stop: 0 running, 1 WAIT waits for an interrupt, 2 halted (HALT), 3
;;;; refused.

(in-package :isa.pdp11)

(defmacro define-pdp11-cpu (m)
  (let* ((isa (pdp11-model-isa m))
         (missing (let ((have (mapcar #'insn-name (isa-insn-list isa))))
                    (remove-if (lambda (e) (member (first e) have)) (pdp11-encodings m))))
         (execute (pdp11-sym m 'execute)) (decode (pdp11-sym m 'decode))
         (illegal (pdp11-sym m 'illegal)) (run (pdp11-sym m 'run)))
    `(progn
       ;; the table's encodings without semantics: refused (header)
       ,@(mapcar (lambda (e)
                   `(definsn ,isa ,(first e) ,(second e) (:doc "not described yet: refused")
                      (block pdp11-sem (refuse +refused-undescribed+) 0)))
                 missing)
       (defun ,illegal (cpu insn)
         (declare (type pdp11 cpu) (type (unsigned-byte 16) insn) (ignorable insn))
         (with-isa (,isa)
           (block pdp11-sem
             ,(if (eq (model-prop isa :fpu) :fp11)
                  `(if (= (bit-field insn 12 4) #xF) (fp-illegal) (raise :illegal))
                  `(raise :illegal))
             0)))
       (define-executor ,execute ,isa :illegal ,illegal)
       (define-decoder ,decode ,isa)
       (defpdp-1 ,m step ()
         (cond
           ((>= (pdp11-stop cpu) 2) 0)
           ((= (mcall serve) 1) 0)
           ((= (pdp11-stop cpu) 1) 0)
           (t
            (when (= (reg-field psw tbit) 1) (request-trap +exc-trc+))
            ,@(when (model-prop isa :mmu)
                '((when (mm-update-p)
                    (set-reg mmr1 0)
                    (set-reg mmr2 (pdp11-pc cpu)))))
            (setf (pdp11-npc cpu) (pdp11-pc cpu) (pdp11-undo cpu) 0)
            (let ((w (mcall read16 (pdp11-pc cpu) (space-i))))
              (when (= (pdp11-exc cpu) 0)
                (setf (pdp11-ir cpu) w)
                (step-begin 2)
                (,execute cpu w)))
            (let ((code (pdp11-exc cpu)))
              (cond
                ((= code +exc-refused+) (setf (pdp11-stop cpu) 3))
                (t (unless (= code 0)
                     (setf (pdp11-exc cpu) 0)
                     (when (<= code +exc-par+) (back-out))
                     (request-trap code))
                   (step-end)))))))
       (defun ,run (cpu n)
         "up to N steps; -> the steps made (fewer when halted or refused)"
         (declare (type pdp11 cpu) (type (unsigned-byte 32) n))
         (let ((k 0))
           (declare (type (unsigned-byte 32) k))
           (loop while (and (< k n) (< (pdp11-stop cpu) 2))
                 do (,(pdp11-sym m 'step) cpu) (setq k (+ k 1)))
           k)))))

;; an abort: the registers the addressing modes changed (undo, in MMR1's
;; form: a byte per change, the register in bits 2-0 and the signed
;; change in bits 7-3) set back, R7 back to the instruction (state.lisp,
;; "Exceptions")
(defmacro back-out ()
  `(let ((u (pdp11-undo cpu)))
     (dotimes (k 2)
       (let ((b (bit-field u (* 8 (- 1 k)) 8)))
         (unless (= b 0)
           (let ((rn (wrap 3 b)))
             (set-reg r rn (wrap 16 (- (reg r rn) (sext 5 (bit-field b 3 5)))))))))
     (setf (pdp11-undo cpu) 0 (pdp11-npc cpu) (pdp11-pc cpu))))

;; DEFPDPFN for model M alone
(defmacro defpdp-1 (m name args &body body)
  `(defun ,(pdp11-sym m name) (cpu ,@args)
     (declare (type pdp11 cpu))
     (with-isa (,(pdp11-model-isa m))
       (block pdp11-sem ,@body 0))))

(defmacro define-pdp11-cpus ()
  `(progn ,@(mapcar (lambda (m) `(define-pdp11-cpu ,m)) (pdp11-models))))
(define-pdp11-cpus)

;; start CPU at PC with the kernel SP = SP, kernel mode, priority 7, the
;; MMU off, nothing pending: a test's start (the machine's own start is
;; its console's or its boot ROM's)
(defpdpfn start (pc sp)
  (setf (pdp11-exc cpu) 0 (pdp11-stop cpu) 0 (pdp11-refused cpu) 0 (pdp11-treq cpu) 0
        (pdp11-irq cpu) 0)
  (mcall set-psw #o340)
  (set-reg mmr0 0)
  (set-reg mmr3 0)
  (set-reg-n 6 (wrap 16 sp))
  (setf (pdp11-pc cpu) (wrap 16 pc) (pdp11-npc cpu) (wrap 16 pc))
  0)
