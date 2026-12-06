;;;; sm86uni.lisp - which SM86 effects are the same in each lane of a warp (isel_sm86uni).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Switch 2 plan's H2: a write that reads only the uniform datapath
;;;; (the :uniform files UGPR and UPR, src/isa/sm86/state.lisp) is the same in
;;;; each lane, so a cover may keep it once for the warp. GUEST-UNIFORM-VALUE-P
;;;; (src/isel/front.lisp) tells this from the effects that the generic front
;;;; reads from the description, with no table of uniform instructions: the
;;;; uniform ALU forms are uniform, a lane's form with a uniform operand is
;;;; not (only its operand is), and R2UR is not. ULOP3 is read with a
;;;; constant table and its predicate operand !PT; symexec folds the table
;;;; (core's lut3, the plan's H7: 0xC0 is an AND). With a run-time table it
;;;; is the table's sum of minterms, uniform too. The front gives no effects
;;;; where the predicate operand is not fixed (a refused value is possible),
;;;; for ULDC (a constant buffer's read) and for S2UR (it can read the
;;;; lane's own system registers), so no cover takes them.
(in-package :isel)

(defparameter *isa* 'isa.sm86::sm86)

(format t "uniform files: ~(~S~)~%" (guest-uniform-files *isa*))

;; a subterm of X that reads the file UGPR, or nil
(defun ugpr-read (x)
  (cond ((atom x) nil)
        ((and (eq (car x) :rf) (eq (guest-slot-sym (second x)) (guest-slot-sym 'ugpr))) x)
        (t (or (ugpr-read (car x)) (ugpr-read (cdr x))))))

(dolist (x '(isa.sm86::uiadd3-rr isa.sm86::uiadd3-ri (isa.sm86::ulop3-rr (isa.sm86::lut . #xc0) (isa.sm86::pred-s-all . 15))
             (isa.sm86::ulop3-rr (isa.sm86::pred-s-all . 15)) isa.sm86::ulop3-rr
             isa.sm86::uisetp-rr isa.sm86::umov-ir isa.sm86::uldc isa.sm86::s2ur isa.sm86::r2ur isa.sm86::iadd3-ur
             isa.sm86::iadd3-rr))
  (let* ((n (if (consp x) (car x) x))
         (insn (find-insn *isa* n))
         (effs (guest-effects *isa* insn (append (if (consp x) (cdr x)) (guest-assumptions insn))))
         (*print-pretty* nil))
    (if (not (listp effs))
        (format t "~(~A~)~@[ ~(~S~)~]: no effects (~(~S~))~%" n (and (consp x) (cdr x)) effs)
        (progn
          (format t "~(~A~)~@[ ~(~S~)~]: ~D writes, ~A~%" n (and (consp x) (cdr x)) (length effs)
                  (if (every (lambda (e) (and (guest-uniform-value-p *isa* (car e))
                                              (guest-uniform-value-p *isa* (cdr e))))
                             effs)
                      "each the same in each lane"
                      "not the same in each lane"))
          (dolist (e effs)
            (format t "  ~(~S~)~%    target ~:[a lane's~;uniform~], value ~:[a lane's~;uniform~]~@[, its uniform operand ~(~S~)~]~%"
                    (car e) (guest-uniform-value-p *isa* (car e)) (guest-uniform-value-p *isa* (cdr e))
                    (and (not (guest-uniform-value-p *isa* (car e))) (ugpr-read (cdr e))
                         (guest-uniform-value-p *isa* (ugpr-read (cdr e))) (ugpr-read (cdr e)))))))))

;; the fold of ULOP3's table 0xC0 in its write
(let* ((insn (find-insn *isa* 'isa.sm86::ulop3-rr))
       (effs (guest-effects *isa* insn (append '((isa.sm86::lut . #xc0) (isa.sm86::pred-s-all . 15))
                                               (guest-assumptions insn))))
       (*print-pretty* nil))
  (format t "ulop3 0xc0 writes ~(~S~)~%" (cdr (first effs))))
