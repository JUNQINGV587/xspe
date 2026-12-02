;;;; step.lisp - the x86 guest role's step (src/isa/x86/guest.lisp), after sem.lisp's checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Only where x86 is a guest (XSPE_GUESTS has x86: the PS4, the PS5), which
;;;; is when guest.lisp and its X86-STEP are loaded. Loaded after sem.lisp,
;;;; whose CPU, FRESH, GPR and CHECK it uses.

(in-package :isa.x86)

;;; AH..BH through the step (guest.lisp's X86-HI-IN/-OUT): an instruction whose destination is the
;;; byte register's own base register keeps what it wrote (MOVZX EAX, AH: 0F B6 C4)
(defun step-bytes (at &rest bytes)
  (let ((a at)) (dolist (b bytes) (mem-write 8 a b :le) (setq a (+ a 1))))
  (setf (x86-rip *cpu*) at)
  (x86-step *cpu*))
(fresh #x0102)
(check "movzx eax, ah steps" (step-bytes #x1000 #x0F #xB6 #xC4) +x86-ok+)
(check "movzx eax, ah" (gpr 0) 1)
(fresh #x0102 #x0304)
(check "xchg al, ch steps" (step-bytes #x1010 #x86 #xE8) +x86-ok+)
(check "xchg al, ch" (list (gpr 0) (gpr 1)) (list #x0103 #x0204))

(format t "~D checks, ~D failed~%" *checks* *failed*)
(unless (= *failed* 0) (error "~D x86 step checks failed" *failed*))
