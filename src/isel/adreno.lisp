;;;; adreno.lisp - the a6xx host layer: the registers of a state group solved together, by SAT, for the state a plan wants.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The a6xx is a graphics host below its API: what reaches a state group of the abstract graphics
;;;; state (src/core/gfx.lisp) is a set of registers, each described by DEFA6XX
;;;; (src/isa/adreno/host.lisp) as the places it writes and their values over its fields. A plan
;;;; wants a group in a given state; A6XX-SOLVE-GROUP finds the values of all the registers that
;;;; write the group at once (the maintainer's call for #586: one search over the group, not one per
;;;; register), so a register whose clauses read the state another writes (the scissor's corner and
;;;; extent) is solved with it:
;;;;
;;;;  - the inputs are the fields of every register of the group, each its own variable (REG/FIELD);
;;;;  - each wanted place gives the constraint "the expression of the register that writes it equals
;;;;    the value", a (STATE place) in it replaced by the expression of the group's register that
;;;;    writes that place (its values are what the same write sets);
;;;;  - PROVE-SAME (prove.lisp: bit-blasting and CDCL) is asked whether "every constraint holds" is
;;;;    always false: a counterexample is the fields' values that satisfy them all, and a proof that it
;;;;    is always false means no values do, which is refused, naming the places and the registers;
;;;;  - the answer is run back: the registers' values, written in their order through A6XX-APPLY on a
;;;;    fresh state, must give every wanted value, or the search and the semantics disagree (an error).
;;;;
;;;; A place whose element a register's value chooses (an attribute writes the rate of the binding its
;;;; IDX names) is wanted of every writer that chooses it, and one must unless the wanted value is what
;;;; a fresh state holds. A place of the group a plan does not name is free: the values found may set
;;;; it to anything the registers allow. Floats are not bit-blasted (docs/meta.md, "Floats"): a group whose clauses compute
;;;; IEEE values is refused here, with the place that does.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun a6xx-group-registers (group)
    "the registers whose clauses write a place of GROUP, in the order they were described"
    (remove-if-not (lambda (s) (some (lambda (c) (string= (symbol-name (first (first c))) (symbol-name group)))
                                     (fourth s)))
                   (isa.adreno:a6xx-sems)))

  (defun a6xx-field-var (reg field)
    (intern (format nil "~A/~A" (second reg) (if (stringp field) field (symbol-name field))) :isel))

  (defun a6xx-place-equal (a b)
    (and (= (length a) (length b))
         (every (lambda (x y) (if (symbolp x) (and (symbolp y) (string= (symbol-name x) (symbol-name y))) (eql x y))) a b)))

  (defun a6xx-writer (regs place)
    "the register of REGS whose clauses write PLACE, and the clause"
    (let ((hits (loop for r in regs
                      for c = (find-if (lambda (c) (a6xx-place-equal (first c) place)) (fourth r))
                      when c collect (list r c))))
      (when (cdr hits)
        (error "the places ~S are written by ~{~A~^ and ~}: a search needs one writer" place
               (mapcar (lambda (h) (second (first h))) hits)))
      (first hits)))

  (defun a6xx-dynamic-writers (regs place)
    "((register clause) ...) of REGS whose clause writes PLACE's group and field at an element its value
     chooses (host.lisp's dynamic places: an attribute's rate, written to the binding its IDX names)"
    (loop for r in regs
          append (loop for c in (fourth r)
                       when (and (isa.adreno:a6xx-dynamic-place-p (first c))
                                 (string= (symbol-name (first (first c))) (symbol-name (first place)))
                                 (string= (symbol-name (third (first c))) (symbol-name (car (last place)))))
                         collect (list r c))))

  (defun a6xx-target-constraint (regs place value)
    "the constraint that PLACE holds VALUE after REGS are written: its writer's expression equals VALUE; for
     an element its writers choose, every writer that chooses it writes VALUE, and one does unless VALUE is
     what a fresh state holds there"
    (let ((w (a6xx-writer regs place)) (dyn (a6xx-dynamic-writers regs place)))
      (cond
        ((and w dyn)
         (error "~S is written by ~A and, at an element its value chooses, by ~{~A~^ and ~}: a search needs one kind ~
                 of writer" place (second (first w)) (mapcar (lambda (d) (second (first d))) dyn)))
        (w `(= ,(a6xx-rename (second (second w)) (first w) regs 0) ,value))
        (dyn
         (let* ((k (second place))
                (picks (mapcar (lambda (d) (a6xx-rename (second (first (second d))) (first d) regs 0)) dyn))
                (each (mapcar (lambda (d e)
                                `(or (= (if (= ,e ,k) 1 0) 0) (= ,(a6xx-rename (second (second d)) (first d) regs 0) ,value)))
                              dyn picks))
                (default (isa.adreno:a6xx-state-value (make-gfx) place)))
           (if (eql default value)
               `(and ,@each)
               `(and ,@each (or ,@(mapcar (lambda (e) `(= ,e ,k)) picks))))))
        (t nil))))

  (defun a6xx-rename (x reg regs depth)
    "X, a clause's expression of REG, over the search's variables: REG's fields as REG/FIELD, a (STATE place)
     as the expression of the register of REGS that writes it"
    (cond ((and (symbolp x) x (not (eq x t)) (find (symbol-name x) (third reg) :key #'first :test #'string-equal))
           (a6xx-field-var reg (symbol-name x)))
          ((atom x) x)
          ((eq (car x) 'wrap) `(ldb (byte ,(second x) 0) ,(a6xx-rename (third x) reg regs depth)))
          ((eq (car x) 'isa.adreno::state)
           (let ((w (a6xx-writer regs (second x))))
             (unless w
               (error "~A's clauses read the state ~S, which no register of the group writes" (second reg) (second x)))
             (when (> depth 8) (error "the state ~S is read through more than 8 writers" (second x)))
             (a6xx-rename (second (second w)) (first w) regs (1+ depth))))
          ((member (car x) '(isa.adreno::fadd isa.adreno::fsub isa.adreno::fmul))
           (error "~A's clauses compute an IEEE value (~S): floats are not bit-blasted (docs/meta.md, \"Floats\")"
                  (second reg) x))
          (t (cons (car x) (mapcar (lambda (y) (a6xx-rename y reg regs depth)) (cdr x)))))))

(defun a6xx-solve-group (group targets)
  "the values ((register-name offset value width) ...) of every register that writes state group GROUP, such that
   each (place . value) of TARGETS holds after they are written in order; refused when none do"
  (let* ((regs (a6xx-group-registers group))
         (fields (loop for r in regs
                       append (mapcar (lambda (f) (cons (a6xx-field-var r (first f)) (third f))) (third r))))
         (constraints
           (mapcar (lambda (tg)
                     (let ((place (car tg)))
                       (unless (string= (symbol-name (first place)) (symbol-name group))
                         (error "the place ~S is not of the group ~(~A~)" place group))
                       (or (a6xx-target-constraint regs place (cdr tg))
                           (error "no register described writes ~S (the group's registers: ~{~A~^ ~})" place
                                  (mapcar #'second regs)))))
                   targets))
         (answer (prove-same `(if (and ,@constraints) 1 0) 0 :fields fields :reg-width 32)))
    (case (first answer)
      (:proved
       (error "no values of ~{~A~^, ~} give ~{~S~^, ~}"
              (remove-duplicates (loop for tg in targets
                                       append (let ((w (a6xx-writer regs (car tg))))
                                                (if w (list (second (first w)))
                                                    (mapcar (lambda (d) (second (first d)))
                                                            (a6xx-dynamic-writers regs (car tg))))))
                                 :test #'equal)
              targets))
      (:refuted
       (let* ((cex (second answer))
              (values (mapcar (lambda (r)
                                (list (second r) (first r)
                                      (let ((v 0))
                                        (dolist (f (third r) v)
                                          (let ((x (or (cdr (assoc (a6xx-field-var r (first f)) cex)) 0)))
                                            (setq v (dpb x (byte (third f) (second f)) v)))))
                                      (sixth r)))
                              regs))
              (gfx (make-gfx)))
         ;; run back: the values through the register semantics, in order
         (dolist (v values) (isa.adreno:a6xx-apply gfx (second v) (third v)))
         (dolist (tg targets)
           (let ((got (isa.adreno:a6xx-state-value gfx (car tg))))
             (unless (eql got (cdr tg))
               (error "the search's values give ~S = ~S, not ~S: the search and the semantics disagree" (car tg) got
                      (cdr tg)))))
         values))
      (t (error "the search over ~{~A~^, ~} for ~{~S~^, ~} gave ~S" (mapcar #'second regs) targets answer)))))
