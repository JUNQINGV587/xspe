;;;; regmap.lisp - the host register map mechanism of recompiled code.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One table per guest says what every x86-64 register is for inside its
;;;; recompiled code (docs/rec.md); (define-regmap table) installs it, checks
;;;; it, and makes the run-time tables the emitter reads. Roles:
;;;;
;;;;   :membase    guest memory: the base of the flat mapping of the guest's
;;;;               address space (a one-level page table); loads and stores
;;;;               are [membase + address]
;;;;   :context    the runtime context: the guest state struct; guest
;;;;               registers that are not hot live there
;;;;   :gpr-alias  hot guest GPRs of a block, chosen per block by use count
;;;;   :vec-scratch  pinned for x86 forms that need a fixed vector operand
;;;;   :vec-alias  hot guest vector registers
;;;;   :scratch    the allocator's temporaries, dead at the end of each
;;;;               guest instruction, taken in this order (the caller-saved
;;;;               first: a block saves rbx and rbp only when it needs that
;;;;               many); rax and rdi are also the call sequence's
;;;;   :gpr-bits   (not a role) the width of a guest GPR in its state struct,
;;;;               64 when absent; a narrower one is loaded zero-extended
;;;;   :pc-bits    (not a role) the width of its pc and npc, 64 when absent
;;;;   :slot-shift (not a role) the block table hashes the block's key from
;;;;               this bit (the instructions' alignment; 2 when absent: words)

(in-package :rec)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defvar *rec-regmap* nil "the guest's register map: ((role register...) ...)")

  (defparameter *x86-gpr-names*
    '("RAX" "RCX" "RDX" "RBX" "RSP" "RBP" "RSI" "RDI" "R8" "R9" "R10" "R11" "R12" "R13" "R14" "R15"))

  ;; SysV AMD64: what a called C function must preserve
  (defparameter *sysv-callee-saved* '("RBX" "RBP" "R12" "R13" "R14" "R15"))

  (defun host-reg-number (name)
    "the encoding number of x86-64 register NAME (a GPR or an xmm)"
    (let ((s (symbol-name name)))
      (or (position s *x86-gpr-names* :test #'string=)
          (and (> (length s) 3) (string= (subseq s 0 3) "XMM") (parse-integer s :start 3))
          (error "~S is not an x86-64 register" name))))

  (defun regmap (role)
    (or (cdr (assoc role *rec-regmap*)) (error "no register has role ~S" role)))

  (defun regmap-value (key default)
    "the guest's value KEY of the map (:gpr-bits: the width of its GPRs in
     its state, :pc-bits: of its pc and npc), DEFAULT when it gives none"
    (let ((e (assoc key *rec-regmap*))) (if e (second e) default)))

  (defvar *rec-statics* nil
    "the guest's static values besides its fields and PC, which its plans
     and guards name, as ((symbol form) ...): FORM, a run-time global the
     translator sets, gives the value when an instruction is translated
     (AArch32's ITSTATE)")

  (defun regmap-numbers (role) (mapcar #'host-reg-number (regmap role)))

  ;; the map's invariants: the GPR roles do not overlap, RSP has none, the
  ;; call sequence's registers (rax: the callee's address and the result;
  ;; rdi: the argument) are scratch
  (defun check-regmap ()
   (let ((gprs (append (regmap :membase) (regmap :context) (regmap :gpr-alias) (regmap :scratch))))
    (unless (= (length (remove-duplicates (mapcar #'symbol-name gprs) :test #'string=)) (length gprs))
      (error "*rec-regmap*: a GPR has two roles"))
    (when (member "RSP" gprs :key #'symbol-name :test #'string=)
      (error "*rec-regmap*: RSP has a role"))
    (dolist (r '("RAX" "RDI"))
      (unless (member r (regmap :scratch) :key #'symbol-name :test #'string=)
        (error "*rec-regmap*: ~A must be scratch" r)))
    (when (< (length (regmap :scratch)) 6)
      (error "*rec-regmap*: plans need at least 6 scratch registers")))))

(defmacro rec-reg (role &optional (i 0))
  "the number of the I-th register of ROLE (a constant)"
  (nth i (regmap-numbers role)))

(defmacro rec-gpr-bits ()
  "the width of a guest GPR in its state (a constant)"
  (regmap-value :gpr-bits 64))

(defmacro rec-slot-shift ()
  "the block table hashes a block's key from this bit on (the alignment of
   an instruction; 2 when the map gives none)"
  (regmap-value :slot-shift 2))

(defmacro rec-pc-bits ()
  "the width of the guest's pc and npc in its state (a constant)"
  (regmap-value :pc-bits 64))

(defmacro define-regmap (table)
  "install TABLE as the register map, check it, make its run-time tables"
  (setq *rec-regmap* table)
  (check-regmap)
  `(progn
     (eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *rec-regmap* ',table)
       (check-regmap))
     (define-regmap-tables)))

(defmacro define-regmap-tables ()
  (let ((aliases (regmap-numbers :gpr-alias)) (scratch (regmap-numbers :scratch)))
    `(progn
       (defconstant +rec-nalias+ ,(length aliases))
       (defconstant +rec-nscratch+ ,(length scratch))
       ;; a bit per scratch register, to tell a temporary from an alias
       (defconstant +rec-scratch-mask+ ,(reduce #'logior (mapcar (lambda (r) (ash 1 r)) scratch)))
       ;; the callee-saved registers the trampoline saves, in push order
       (declaim (type (simple-array u8 (,(length *sysv-callee-saved*))) *rec-saved*)
                (type (simple-array u8 (,(length aliases))) *rec-alias-regs*)
                (type (simple-array u8 (,(length scratch))) *rec-scratch*))
       (defparameter *rec-saved*
         (make-array ,(length *sysv-callee-saved*) :element-type '(unsigned-byte 8)
                     :initial-contents ',(mapcar (lambda (s) (position s *x86-gpr-names* :test #'string=))
                                                 *sysv-callee-saved*)))
       (defparameter *rec-alias-regs*
         (make-array ,(length aliases) :element-type '(unsigned-byte 8) :initial-contents ',aliases))
       (defparameter *rec-scratch*
         (make-array ,(length scratch) :element-type '(unsigned-byte 8) :initial-contents ',scratch)))))

