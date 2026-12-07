;;;; guest-mips.lisp - MIPS as an isel guest: what an instruction writes, for every pair onto any host.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest side that every pair of src/isa/mips shares (mipsmips.lisp,
;;;; mipsi386.lisp): an instruction's one result (a GPR, or a store), its
;;;; trap conditions, and a load's value in flight on the R3000A (its load
;;;; delay: mipsmips.lisp's header). A pair puts the result in its host's
;;;; terms; this file knows nothing of the host. files.cmake loads it before
;;;; each pair of a MIPS guest (guest-<isa>.lisp, an ISA's guest side).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(mips-writes mips-guest-raw mips-xlen vr4300-branch-info vr4300-load-info))

  (defun mips-model-key (isa) (intern (symbol-name isa) :keyword))

  (defun mips-xlen (isa) (isa.mips:mips-model-prop :xlen (mips-model-key isa)))

  (defun mips-writes (insn &optional (assume (guest-assumptions insn)))
    "what INSN writes when no trap condition holds, latest first, and its trap
     conditions: GUEST-WRITES with the traps apart"
    (guest-writes insn assume :traps t))

  (defun drop-place-reads (w)
    "the writes W without the accessor calls symexec records for the places
     of (setf (accessor cpu) ...) (an (:effect f) whose value is (f cpu)
     when (:place (f cpu)) is written)"
    (remove-if (lambda (x)
                 (and (consp (car x)) (eq (car (car x)) :effect) (consp (cdr x))
                      (assoc (list :place (cdr x)) w :test #'equal)))
               w))

  (defun mips-guest-raw (insn)
    "-> the register field INSN writes (nil for a store), its value, its
     trap conditions, all in the guest's terms; nil when it writes anything
     else, or reads a register other than a GPR. A load in flight (the
     R3000A's mips-ldr/mips-ldv) counts as writing its register."
    (multiple-value-bind (w traps) (mips-writes insn)
      (let* ((w (drop-place-reads w))
             (ldr (find '(:place (isa.mips:mips-ldr cpu)) w :key #'car :test #'equal))
             (ldv (find '(:place (isa.mips:mips-ldv cpu)) w :key #'car :test #'equal)))
        (unless (or (member :unknown traps) (some (lambda (p) (reads-other-state-p (cdr p))) w)
                    (some #'reads-other-state-p traps))
          (cond
            ((and ldr ldv (= (length w) 2) (symbolp (cdr ldr)) (not (eq (cdr ldv) :unknown)))
             (values (cdr ldr) (cdr ldv) traps t))
            ((and (= (length w) 1) (not (eq (cdr (first w)) :unknown)) (consp (car (first w))))
             (let ((key (car (first w))) (e (cdr (first w))))
               (cond ((and (eq (car key) :reg) (symbolp (second key))) (values (second key) e traps t))
                     ((and (eq (car key) :effect) (eq (second key) 'mem-write) (consp e))
                      (values nil e traps t)))))))))))

;; The VR4300's branches and loads as a block holds them, whatever the host:
;; what each pair (mipsi386.lisp, mipsx86.lisp) covers in its own terms.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vr4300-place-name (target)
    "the state accessor's name of a (:place (accessor cpu)) target, else nil"
    (and (consp target) (eq (car target) :place) (consp (second target)) (symbol-name (car (second target)))))

  (defun vr4300-branch-info (insn)
    "for a branch or jump of the VR4300 whose target is static in a block:
     (:cond C :target V :links ((field-or-number . value) ...) :likely L),
     C the condition (t: always), V the 64-bit target address and the link
     values as expressions of the fields and (mips-npc cpu), L true for a
     likely branch (NULLIFY); nil for any other instruction"
    (multiple-value-bind (w traps) (mips-writes insn)
      (let ((jmp nil) (nnpc nil) (links nil) (likely nil) (ok (null traps)))
        (dolist (x w)
          (let ((k (car x)) (v (cdr x)))
            (cond ((equal (vr4300-place-name k) "MIPS-JMP") (setq jmp v))
                  ((equal (vr4300-place-name k) "MIPS-NNPC") (setq nnpc v))
                  ((and (consp k) (eq (car k) :reg)) (push (cons (second k) v) links))
                  ((and (consp k) (eq (car k) :effect)
                        (member (symbol-name (second k)) '("MIPS-NPC" "VR4300-PC-TARGET") :test #'string=)))
                  ((and (consp k) (eq (car k) :effect) (string= (symbol-name (second k)) "NULLIFY"))
                   (setq likely t))
                  (t (setq ok nil)))))
        (labels ((reads-reg-p (e) (cond ((atom e) nil) ((eq (car e) :reg) t) (t (some #'reads-reg-p e))))
                 (target-of (e)
                   ;; (wrap 32 (vr4300-pc-target cpu V)) -> V
                   (and (consp e) (eq (car e) 'wrap) (eql (second e) 32) (consp (third e))
                        (string= (symbol-name (car (third e))) "VR4300-PC-TARGET")
                        (third (third e)))))
          (let* ((cnd (cond ((eql jmp 1) t)
                            ((and (consp jmp) (eq (car jmp) 'if) (eql (third jmp) 1)) (second jmp))))
                 (v (cond ((eq cnd t) (target-of nnpc))
                          ((and (consp nnpc) (eq (car nnpc) 'if) (equal (second nnpc) cnd)) (target-of (third nnpc))))))
            (when (and ok cnd v (not (reads-reg-p v)) (notany (lambda (l) (reads-reg-p (cdr l))) links))
              (list :cond cnd :target v :links links :likely likely)))))))

  ;; The VR4300's loads in a block (src/rec/mipsi386.lisp, mipsx86.lisp).
  ;; What a load writes (symexec): rt as (if (= exc 0) V rt), V a value of
  ;; one (mem-read N (wrap 32 (vr4300-translate cpu VA 0 N VA))). Where the
  ;; machine's host map gives VA's bytes directly (the N64: KSEG0 and KSEG1
  ;; RDRAM, src/sys/n64/rdram.lisp), the read is a host load, and the rest
  ;; is the description's: a pair's plans give the address and V, the read
  ;; as the register (:reg 64).
  (defun vr4300-load-info (insn)
    "for a load of the VR4300 that writes one register from one memory read
     at its address: (:dest field :n bits :va expression :value V with
     the read as (:reg 64)); nil for another instruction"
    (multiple-value-bind (w traps) (mips-writes insn)
      (let ((rt nil) (ok (null traps)))
        (dolist (x w)
          (let ((k (car x)))
            (cond ((and (consp k) (eq (car k) :reg) (null rt)) (setq rt x))
                  ((and (consp k) (eq (car k) :effect)
                        (member (symbol-name (second k)) '("MIPS-EXC" "VR4300-TRANSLATE") :test #'string=)))
                  ;; the bus read's own effect: a device's, never RDRAM's (the
                  ;; host map's, which alone the native way reads)
                  ((and (consp k) (eq (car k) :effect) isa.mips::*mips-bus*
                        (eql 0 (search (format nil "~A-READ" (symbol-name isa.mips::*mips-bus*))
                                       (symbol-name (second k))))))
                  (t (setq ok nil)))))
        (when (and ok rt)
          (let ((v (cdr rt)) (reads nil))
            (when (and (consp v) (eq (car v) 'if) (equal (fourth v) (car rt)))
              (labels ((bus-bits (e)
                         ;; a read of the machine's bus (src/isa/mips/state.lisp's
                         ;; *MIPS-BUS*): (PREFIX-READn a), n bits as the CPU sees them
                         (and (symbolp (car e)) isa.mips::*mips-bus* (= (length e) 2)
                              (loop for n in '(8 16 32 64)
                                    thereis (and (string= (symbol-name (car e))
                                                          (format nil "~A-READ~D" (symbol-name isa.mips::*mips-bus*) n))
                                                 n))))
                       (walk (e)
                         (cond ((atom e))
                               ((and (eq (car e) 'mem-read) (integerp (second e))) (push (list (second e) (third e) e) reads))
                               ((bus-bits e) (push (list (bus-bits e) (second e) e) reads))
                               (t (mapc #'walk e)))))
                (walk (third v)))
              (when (= (length reads) 1)
                (destructuring-bind (n a form) (first reads)
                  (when (and (consp a) (eq (car a) 'wrap) (eql (second a) 32) (consp (third a))
                             (string= (symbol-name (car (third a))) "VR4300-TRANSLATE"))
                    (destructuring-bind (va acc size fault) (cddr (third a))
                      (when (and (eql acc 0) (eql (* 8 size) n) (equal va fault))
                        (list :dest (second (car rt)) :n n :va va
                              :value (subst (if (= n 64) '(:reg 64) `(wrap ,n (:reg 64)))
                                            form (third v)
                                            :test #'equal)))))))))))))

  (defun vr4300-base (va)
    "the base register field of address VA, (wrap 64 (+ (:reg f) static)),
     else nil"
    (and (consp va) (eq (car va) 'wrap) (eql (second va) 64)
         (consp (third va)) (eq (car (third va)) '+) (= (length (third va)) 3)
         (consp (second (third va))) (eq (car (second (third va))) :reg)
         (static-p (third (third va)))
         (second (second (third va))))))
