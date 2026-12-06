;;;; exec.lisp - the 6502 family as a guest: per model, the executor, decoder, step, reset and run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after every DEFOP. For each model M of the build DEFINE-M6502-CPUS
;;;; defines
;;;;
;;;;   (M-execute cpu insn)  run the instruction word INSN (a decision tree
;;;;                         over M's opcodes; the word is the opcode and the
;;;;                         bytes after it, little-endian)
;;;;   (M-decode insn)       its instruction's index in M, or -1
;;;;   (M-length opcode)     the bytes of OPCODE's instruction (defop.lisp)
;;;;   (M-step cpu)          one instruction, one interrupt sequence, the
;;;;                         reset sequence, or one cycle of a halted CPU
;;;;   (M-reset cpu)         the reset sequence
;;;;   (M-run cpu stop max)  steps until pc = STOP, an exception, or MAX
;;;;                         steps -> the steps run
;;;;
;;;; A step ([64DOC] "Instruction timing", "Interrupts"):
;;;;   - RESET asserted (rst): the reset sequence. A halted CPU (WAI, STP, an
;;;;     NMOS JAM) makes one cycle, until an interrupt line (WAI) or RESET
;;;;     frees it.
;;;;   - The poll latched before the last cycle of the previous instruction
;;;;     (ipoll, cycle.lisp TICK) says an interrupt is wanted: the interrupt
;;;;     sequence (seven cycles, as BRK's with B = 0, the instruction at pc
;;;;     not run).
;;;;   - Otherwise cycle 1 reads the opcode at pc; the step takes the bytes
;;;;     after it into the instruction word without a cycle (the
;;;;     instruction's own FETCH cycles read them on the bus: cycle.lisp), sets
;;;;     npc past the instruction and runs it; a taken branch or a jump wrote
;;;;     npc; pc <- npc.
;;;; An exception (:illegal: no model leaves an opcode undefined, so only a
;;;; description that refuses one) is left in exc with pc at the
;;;; instruction.
;;;;
;;;; The instruction word is read ahead from the memory (M6502-PEEK) and
;;;; not through the bus's read cycles, which the instruction makes itself;
;;;; the word's read is PEEK, the machine's side-effect-free read (bus.lisp).
;;;; Its opcode picks the instruction; on a machine's bus the operand bytes
;;;; are the ones its fetch cycles read (defop.lisp M6502-FETCH-FIELDS), so
;;;; one that changed between the two counts as the bus gave it.

(in-package :isa.m6502)

(defun m6502-illegal (cpu insn)
  (declare (type m6502 cpu) (ignore insn))
  (with-isa (m6502) (raise :illegal)))

;; the byte at logical address A as code: no cycle, no side effect
(defmacro m6502-peek (a)
  (let ((g (gensym "A")))
    `(let ((,g (wrap 16 ,a)))
       (port-read ,g ,(if *m6502-bus*
                          `(m6502-bus-peek8 (bus-address ,g))
                          `(mem 8 (bus-address ,g)))))))

;; the reset sequence [64DOC] "RESET": two reads at pc, three stack reads as
;; S counts down (the pushes of an interrupt, with no write), I set, the
;; 65C02's D cleared [W65C02S] 3.x, the vector read
(defmacro reset-sequence ()
  `(progn
     (bus-rd (insn-pc))
     (bus-rd (insn-pc))
     (dotimes (k 3)
       (stack-rd)
       (set-reg s (wrap 8 (- (reg s) 1))))
     (set-reg-field p i 1)
     (feature-case (:cmos (set-reg-field p d 0)))
     (let* ((lo (bus-rd +vector-reset+)) (hi (bus-rd (+ +vector-reset+ 1))))
       (setf (m6502-pc cpu) (logior lo (ash hi 8))
             (m6502-npc cpu) (logior lo (ash hi 8))
             (m6502-halt cpu) +halt-run+
             (m6502-rst cpu) 0
             (m6502-exc cpu) 0))))

;; a halted CPU's cycle: a jammed NMOS CPU reads $FFFF [SST65X02]; WAI and
;; STP stop the clock's work (an internal cycle)
(defmacro halt-cycle ()
  `(if (= (m6502-halt cpu) +halt-jam+) (progn (bus-rd #xFFFF) nil) (io)))

;; WAI ends when IRQ or NMI is asserted, whatever I holds [W65C02S] 7.x
(defmacro halt-released ()
  `(and (= (m6502-halt cpu) +halt-wai+)
        (or (/= (m6502-irq cpu) 0) (/= (m6502-nmi cpu) 0))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun m6502-sym (m suffix)
    (intern (concatenate 'string (symbol-name m) "-" suffix) :isa.m6502))

  (defun m6502-cpu-forms (m)
    (let ((isa (m6502-model-isa m))
          (lengths (let ((h nil))
                     (dolist (o (m6502-model-opcodes m) h)
                       (let* ((l (m6502-mode-length (m6502-op-mode o))) (c (assoc l h)))
                         (if c (push (m6502-op-opcode o) (cdr c)) (push (list l (m6502-op-opcode o)) h)))))))
      `((define-executor ,(m6502-sym isa "EXECUTE") ,isa :illegal m6502-illegal)
        (define-decoder ,(m6502-sym isa "DECODE") ,isa)
        (defun ,(m6502-sym isa "LENGTH") (op)
          (declare (type (unsigned-byte 8) op))
          (case op
            ,@(mapcar (lambda (c) `(,(sort (copy-list (cdr c)) #'<) ,(car c))) (sort (copy-list lengths) #'< :key #'car))
            (otherwise 1)))
        (defun ,(m6502-sym isa "RESET") (cpu)
          (declare (type m6502 cpu))
          (with-isa (,isa) (reset-sequence)))
        (defun ,(m6502-sym isa "STEP") (cpu)
          (declare (type m6502 cpu))
          (with-isa (,isa)
            (cond
              ((/= (m6502-rst cpu) 0) (reset-sequence))
              ((and (/= (m6502-halt cpu) +halt-run+) (not (halt-released))) (halt-cycle))
              (t
               (setf (m6502-halt cpu) +halt-run+)
               (if (/= (reg ipoll) 0)
                   (progn
                     (bus-rd (insn-pc))
                     (bus-rd (insn-pc))
                     (interrupt-sequence (insn-pc) 0)
                     (step-end))
                   (let* ((op (bus-rd (insn-pc)))
                          (insn (logior op
                                        ,@(loop for k from 1 below (floor (m6502-model-prop m :insn-bits) 8)
                                                collect `(ash (m6502-peek (+ (insn-pc) ,k)) ,(* 8 k))))))
                     (step-begin (,(m6502-sym isa "LENGTH") op))
                     (,(m6502-sym isa "EXECUTE") cpu insn)
                     (when (= (m6502-exc cpu) 0)
                       (step-end))))))
            nil))
        (defun ,(m6502-sym isa "RUN") (cpu stop max)
          (declare (type m6502 cpu) (type (unsigned-byte 16) stop) (type (unsigned-byte 32) max))
          (let ((n 0))
            (declare (type (unsigned-byte 32) n))
            (loop
              (when (or (= (m6502-pc cpu) stop) (/= (m6502-exc cpu) 0) (>= n max)) (return n))
              (,(m6502-sym isa "STEP") cpu)
              (setq n (+ n 1)))))))))

(defmacro define-m6502-cpus ()
  `(progn ,@(loop for m in (m6502-models) append (m6502-cpu-forms m))))

(define-m6502-cpus)
