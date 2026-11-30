;;;; regmap.lisp - the fixed host register map of recompiled PPU code.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One table says what every x86-64 register is for inside recompiled code
;;;; (docs/rec.md). Changing a role is a one-line change here; the emitters,
;;;; the trampolines and the checks below read it at build time.
;;;;
;;;;   :membase    guest memory: the unix resolute maps the PS3's 4 GiB
;;;;               effective address space flat, so its base is a one-level
;;;;               page table (fast-path loads and stores are [membase + ea])
;;;;   :context    the runtime context: the PPU state struct (state.lisp);
;;;;               guest registers that are not hot live there
;;;;   :gpr-alias  hot guest GPRs of a block, chosen per block by use count
;;;;   :vec-scratch  pinned for x86 forms that need a fixed vector operand
;;;;   :vec-alias  hot guest vector registers (VMX/FPR; no emitter uses them yet)
;;;;   :scratch    the allocator's temporaries, dead at the end of each
;;;;               guest instruction, taken in this order (the caller-saved
;;;;               first: a block saves rbx and rbp only when it needs that
;;;;               many); rax and rdi are also the call sequence's
;;;;
;;;; The user's list named r10 both as the runtime pointer and as the first
;;;; hot alias; r10 is the runtime pointer only, so the aliases start at r11.

(in-package :lps3.rec)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defparameter *rec-regmap*
    '((:membase r9)
      (:context r10)
      (:gpr-alias r11 r12 r13 r14 r15)
      (:vec-scratch xmm0)
      (:vec-alias xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15)
      (:scratch rax rcx rdx rsi rdi r8 rbx rbp)))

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

  (defun regmap-numbers (role) (mapcar #'host-reg-number (regmap role)))

  ;; the map's invariants: the GPR roles do not overlap, RSP has none, the
  ;; call sequence's registers (rax: the callee's address and the result;
  ;; rdi: the argument) are scratch
  (let ((gprs (append (regmap :membase) (regmap :context) (regmap :gpr-alias) (regmap :scratch))))
    (unless (= (length (remove-duplicates (mapcar #'symbol-name gprs) :test #'string=)) (length gprs))
      (error "*rec-regmap*: a GPR has two roles"))
    (when (member "RSP" gprs :key #'symbol-name :test #'string=)
      (error "*rec-regmap*: RSP has a role"))
    (dolist (r '("RAX" "RDI"))
      (unless (member r (regmap :scratch) :key #'symbol-name :test #'string=)
        (error "*rec-regmap*: ~A must be scratch" r)))
    (when (< (length (regmap :scratch)) 6)
      (error "*rec-regmap*: plans need at least 6 scratch registers"))))

(defmacro rec-reg (role &optional (i 0))
  "the number of the I-th register of ROLE (a constant)"
  (nth i (regmap-numbers role)))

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

(define-regmap-tables)
