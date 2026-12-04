;;;; exec.lisp - the VAX guest role: per model the executor, decoder, step and run; the opcodes without semantics refused.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Per model M (DEFINE-VAX-CPU): M-EXECUTE (cpu insn) runs the instruction
;;;; of INSN (the first byte of the stream in bits 15-8, the second in 7-0),
;;;; M-DECODE (insn) its index, M-STEP (cpu) one step, M-RUN (cpu n) up to N
;;;; steps.
;;;;
;;;; A step [VAXARM], "Exceptions and Interrupts" *(unverified)*:
;;;;   1. the highest interrupt request above PSL<IPL> (the machine's level
;;;;      irq with its vector ivec, or SISR's highest bit) is taken (exc.lisp);
;;;;   2. else, with PSL<TP> set, TP is cleared and a trace fault taken;
;;;;   3. else one instruction runs: the opcode byte read at pc (a fault is
;;;;      the instruction's), npc past it (step-begin 1), the semantics run
;;;;      (a two-byte opcode reads its second byte, defvax.lisp). With no
;;;;      exception pending pc <- npc, and PSL<TP> <- the T the instruction
;;;;      began with. A fault puts back the registers and the PSL as the
;;;;      instruction found them (its autoincrements undone), so that it runs
;;;;      again; a trap keeps what the instruction wrote. Then the exception
;;;;      is delivered (exc.lisp).
;;;; PSL<CM> (compatibility mode, the PDP-11's instructions) is refused.
;;;;
;;;; The decoder sees the second byte too. It is read without a fault (a
;;;; one-byte opcode may end a page): a failed read gives 0, and the
;;;; two-byte opcodes read it again, with the fault. An opcode of the table
;;;; without semantics yet is refused (+refused-undescribed+); a byte
;;;; outside the table is a reserved instruction fault [VAXARM].
;;;;
;;;; stop: 0 running, 1 halted (HALT), 2 refused (vax-refused says what).

(in-package :isa.vax)

(defmacro define-vax-cpu (m)
  (let* ((isa (vax-model-isa m))
         (missing (let ((have (mapcar #'insn-name (isa-insn-list isa))))
                    (remove-if (lambda (e) (member (first e) have)) (vax-encodings))))
         (execute (vax-sym m 'execute)) (decode (vax-sym m 'decode))
         (illegal (vax-sym m 'illegal)) (run (vax-sym m 'run)))
    `(progn
       ;; the table's opcodes without semantics: refused (header)
       ,@(mapcar (lambda (e)
                   `(definsn ,isa ,(first e) ,(second e) (:doc "not described yet: refused")
                      (block vax-sem (refuse +refused-undescribed+) 0)))
                 missing)
       (defun ,illegal (cpu insn)
         (declare (type vax cpu) (type (unsigned-byte 16) insn) (ignore insn))
         (with-isa (,isa)
           (block vax-sem (raise :illegal) 0)))
       (define-executor ,execute ,isa :illegal ,illegal)
       (define-decoder ,decode ,isa)
       (defvaxfn-1 ,m execute-one ()
         (let ((pc (vax-pc cpu)))
           (setf (aref (vax-r cpu) 15) pc)
           (let* ((b0 (rd 8 pc))
                  (b1 (mcall peek8 (wrap 32 (+ pc 1)))))
             (step-begin 1)
             (,execute cpu (logior (ash b0 8) b1))
             0)))
       (defvaxfn-1 ,m step ()
         (cond
           ((>= (vax-stop cpu) 1) 0)
           ((= (reg-field psl cm) 1) (setf (vax-refused cpu) +refused-compat+ (vax-stop cpu) 2))
           (t
            (let* ((sw (- (integer-length (logand (vax-sisr cpu) #xFFFE)) 1))
                   (hw (vax-irq cpu))
                   (lvl (max sw hw)))
              (cond
                ((> lvl (reg-field psl ipl))
                 (if (> hw sw)
                     (mcall interrupt hw (vax-ivec cpu))
                     (progn
                       (setf (vax-sisr cpu) (logand (vax-sisr cpu) (lognot (ash 1 sw))))
                       (mcall interrupt sw (+ #x80 (* 4 sw)))))
                 (delivery-check))
                ((= (reg-field psl tp) 1)
                 (set-reg-field psl tp 0)
                 (mcall exception +exc-trace+)
                 (delivery-check))
                (t
                 (let ((traced (reg-field psl tbit)))
                   (dotimes (i 16) (setf (aref (vax-sr cpu) i) (reg r i)))
                   (setf (vax-spsl cpu) (reg psl))
                   (mcall execute-one)
                   (let ((code (vax-exc cpu)))
                     (cond
                       ((= code 0)
                        (step-end)
                        (when (= traced 1) (set-reg-field psl tp 1)))
                       ((= code +exc-refused+)
                        (setf (vax-stop cpu) 2))
                       ((= code +exc-halt+)
                        (setf (vax-exc cpu) 0 (vax-stop cpu) 1 (vax-halts cpu) (+ (vax-halts cpu) 1))
                        (step-end))
                       (t
                        (setf (vax-exc cpu) 0)
                        (when (and (= (bit-at code 12) 0) (= (bit-at code 15) 0))
                          (dotimes (i 15) (set-reg r i (aref (vax-sr cpu) i)))
                          (set-reg psl (vax-spsl cpu)))
                        (mcall exception code)
                        (delivery-check))))))))))
         0)
       (defun ,run (cpu n)
         "up to N steps; -> the steps made (fewer when halted or refused)"
         (declare (type vax cpu) (type (unsigned-byte 32) n))
         (let ((k 0))
           (declare (type (unsigned-byte 32) k))
           (loop while (and (< k n) (= (vax-stop cpu) 0))
                 do (,(vax-sym m 'step) cpu) (setq k (+ k 1)))
           k)))))

;; after an exception's frame: a fault there is refused (exc.lisp)
(defmacro delivery-check ()
  `(when (/= (vax-exc cpu) 0)
     (when (/= (vax-exc cpu) +exc-refused+)
       (setf (vax-refused cpu) +refused-nested+))
     (setf (vax-exc cpu) 0 (vax-stop cpu) 2)))

;; DEFVAXFN for model M alone
(defmacro defvaxfn-1 (m name args &body body)
  `(defun ,(vax-sym m name) (cpu ,@args)
     (declare (type vax cpu))
     (with-isa (,(vax-model-isa m))
       (block vax-sem ,@body 0))))

;; a byte read that does not fault: 0 when it would (header)
(defvaxfn (peek8 (unsigned-byte 8)) ((a (unsigned-byte 32)))
  (let ((v (mcall read8 a (reg-field psl cur))))
    (if (= (vax-exc cpu) 0)
        v
        (progn (setf (vax-exc cpu) 0 (vax-refused cpu) 0 (vax-unpred cpu) 0) 0))))

(defmacro define-vax-cpus ()
  `(progn ,@(mapcar (lambda (m) `(define-vax-cpu ,m)) (vax-models))))
(define-vax-cpus)

;; start CPU at PC in kernel mode on the interrupt stack at IPL 31, SP the
;; interrupt stack's, memory management off, nothing pending (a test's
;; reset; the console's power-up state [VAXARM], "Processor Restart"
;; *(unverified)*)
(defun vax-reset (cpu pc sp)
  (declare (type vax cpu) (type (unsigned-byte 32) pc sp))
  (setf (vax-pc cpu) pc (vax-npc cpu) pc (vax-psl cpu) #x041F0000 (vax-exc cpu) 0
        (vax-stop cpu) 0 (vax-refused cpu) 0 (vax-unpred cpu) 0 (vax-irq cpu) 0
        (vax-mapen cpu) 0 (vax-sisr cpu) 0 (vax-isp cpu) sp)
  (setf (aref (vax-r cpu) 14) sp)
  cpu)
