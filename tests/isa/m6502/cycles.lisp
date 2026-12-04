;;;; cycles.lisp - the cycle facts (cost.lisp) against the interpreter's cycles, every opcode of every model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each loaded model and opcode: one step from a state where no page
;;;; is crossed and D is clear (X = Y = 0, the operands $10, $0300, +2),
;;;; and its CYC compared with the base count of M6502-INSN-CYCLES, one
;;;; more when a branch with :taken went to its target. A JAM has no
;;;; count; WAI and STP count their own 3. Test m6502_cycles.

(in-package :isa.m6502)

(defvar *cpu* (make-m6502))
(declaim (type m6502 *cpu*))

;; per model: the base counts (255: none) and 1 where :taken applies
(defmacro define-facts ()
  `(progn
     ,@(loop for m in (m6502-models)
             for base = (make-list 256 :initial-element 255)
             for taken = (make-list 256 :initial-element 0)
             do (dolist (o (m6502-model-opcodes m))
                  (multiple-value-bind (c extras) (m6502-insn-cycles m o)
                    (when c
                      (setf (nth (m6502-op-opcode o) base) c)
                      (when (member :taken extras) (setf (nth (m6502-op-opcode o) taken) 1)))))
             append `((defparameter ,(intern (format nil "*BASE-~A*" m) :isa.m6502)
                        (coerce ',base '(simple-array (unsigned-byte 8) (256))))
                      (defparameter ,(intern (format nil "*TAKEN-~A*" m) :isa.m6502)
                        (coerce ',taken '(simple-array (unsigned-byte 8) (256))))))))
(define-facts)

(defun cyc-init (op)
  (declare (type (unsigned-byte 8) op))
  (let ((cpu *cpu*))
    (setf (aref (m6502-r cpu) 0) #x11 (aref (m6502-r cpu) 1) 0 (aref (m6502-r cpu) 2) 0
          (m6502-p cpu) #x24 (m6502-s cpu) #xF0 (m6502-pc cpu) #x200 (m6502-npc cpu) #x200
          (m6502-halt cpu) 0 (m6502-irq cpu) 0 (m6502-nmi cpu) 0 (m6502-rst cpu) 0
          (m6502-ipoll cpu) 0 (m6502-exc cpu) 0 (m6502-cyc cpu) 0)
    (mem-write 8 #x200 op) (mem-write 8 #x201 #x10) (mem-write 8 #x202 #x03)
    ;; the zero-page pointer $10/$11 -> $0300
    (mem-write 8 #x10 #x00) (mem-write 8 #x11 #x03)
    (mem-write 8 #xFFFE #x00) (mem-write 8 #xFFFF #x04))
  nil)

(defmacro check-models ()
  `(progn
     ,@(loop for m in (m6502-models)
             for base = (intern (format nil "*BASE-~A*" m) :isa.m6502)
             for taken = (intern (format nil "*TAKEN-~A*" m) :isa.m6502)
             collect `(let ((n 0) (bad 0))
                        (declare (type (unsigned-byte 32) n bad))
                        (dotimes (op 256)
                          (when (/= (aref ,base op) 255)
                            (cyc-init op)
                            (,(m6502-sym (m6502-model-isa m) "STEP") *cpu*)
                            (let ((want (+ (aref ,base op)
                                           (if (and (= (aref ,taken op) 1)
                                                    (/= (m6502-pc *cpu*)
                                                        (+ #x200 (,(m6502-sym (m6502-model-isa m) "LENGTH") op))))
                                               1 0))))
                              (setq n (+ n 1))
                              (unless (= want (m6502-cyc *cpu*))
                                (setq bad (+ bad 1))
                                (host-write-string ,(format nil "~(~A~) opcode " m))
                                (host-write-hex op 2)
                                (host-write-string " facts ")
                                (host-write-dec want)
                                (host-write-string " ran ")
                                (host-write-dec (m6502-cyc *cpu*))
                                (host-newline)))))
                        (host-write-string ,(format nil "~(~A~): " m))
                        (host-write-dec n)
                        (host-write-string " opcodes with a count, ")
                        (host-write-dec bad)
                        (host-write-string " differ")
                        (host-newline)))))

(define-entry main "main" ()
  (check-models))

#-ctil (main)
