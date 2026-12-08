;;;; pica.lisp - the PICA200 as a host: lane expressions covered by its instructions, run in its interpreter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; src/isel/pica.lisp makes the PICA's tiles from its lane semantics.
;;;; Each expression here is covered (PICA-COVER), its plan assembled
;;;; (PICA-PROGRAM), and the program run in the PICA's own interpreter
;;;; (src/isa/pica/exec.lisp) on random lanes: its output equals the
;;;; expression evaluated (EVAL-LANE) in every lane, each sample. The
;;;; operand reach is the encoding's: a uniform only in a 7-bit source field.

(in-package :isel)

(defvar *cpu* (isa.pica:make-pica))
;; *SEED* is tile.lisp's (isel, loaded first: a DEFVAR here never set it), so these samples continue its sequence
(defun rnd32 ()
  (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648))
  ;; a float of moderate size, both signs: exponent 120-135
  (logior (ash (ldb (byte 1 7) *seed*) 31) (ash (+ 120 (mod (ash *seed* -8) 16)) 23) (ldb (byte 23 0) (* *seed* 7))))

(defun lane-value (expr env)
  "EXPR, an f32 lane expression of the core vocabulary, on the bits ENV ((leaf . bits) ...): evaluated"
  (eval (sublis env expr)))

(defun try (name expr classes inputs uniforms)
  (multiple-value-bind (cost plan) (pica-cover expr classes)
    (if (null plan)
        (format t "~A: no cover~%" name)
        (multiple-value-bind (words desc) (pica-program plan 0 inputs uniforms)
          (let ((ok 0) (n 20))
            (dotimes (s n)
              (isa.pica:pica-reset *cpu*)
              (setf (aref (isa.pica:pica-opdesc *cpu*) 0) desc)
              (loop for w in words for i from 0 do (setf (aref (isa.pica:pica-code *cpu*) i) w))
              (let ((env nil) (want (make-list 4)))
                (dolist (c classes)
                  (let ((lanes (loop repeat 4 collect (rnd32))))
                    (push (cons (car c) lanes) env)
                    (if (assoc (car c) inputs)
                        (isa.pica:pica-set-input *cpu* (cdr (assoc (car c) inputs))
                                                 (vec4 (bits-f32 (first lanes)) (bits-f32 (second lanes))
                                                       (bits-f32 (third lanes)) (bits-f32 (fourth lanes))))
                        (isa.pica:pica-set-unif *cpu* (cdr (assoc (car c) uniforms))
                                                (vec4 (bits-f32 (first lanes)) (bits-f32 (second lanes))
                                                      (bits-f32 (third lanes)) (bits-f32 (fourth lanes)))))))
                (dotimes (k 4)
                  (setf (nth k want) (lane-value expr (mapcar (lambda (e) (cons (car e) (nth k (cdr e)))) env))))
                (isa.pica:pica-run *cpu* 0 100)
                (let ((got (loop for k below 4 collect (lane 32 (isa.pica:pica-out-ref *cpu* 0) k))))
                  (when (equal got want) (incf ok)))))
            (format t "~A: cost ~D, ~{~A~^; ~}: verified ~D/~D~%" name cost
                    (mapcar #'isa.pica:pica-disassemble words) ok n))))))

(format t "pica: ~D tiles:~{ ~(~A~)~}~%" (length (pica-tiles)) (mapcar (lambda (tl) (getf tl :op)) (pica-tiles)))
(try "p * k + q (MAD)" '(fadd :f32 :rne (isa.pica::pica-mul-lane p k) q)
     '((p . :input) (k . :uniform) (q . :input)) '((p . 0) (q . 1)) '((k . 0)))
(try "p * k + b, two uniforms (MUL, ADD)" '(fadd :f32 :rne (isa.pica::pica-mul-lane p k) b)
     '((p . :input) (k . :uniform) (b . :uniform)) '((p . 0)) '((k . 0) (b . 1)))
(try "b + p (ADD, swapped)" '(fadd :f32 :rne b p) '((p . :input) (b . :uniform)) '((p . 0)) '((b . 3)))
(try "max(p, q)" '(if (= (flt :f32 q p) 1) p q) '((p . :input) (q . :input)) '((p . 0) (q . 1)) nil)
(try "floor(p) * k" '(isa.pica::pica-mul-lane (fround-int :f32 :rdn p) k)
     '((p . :input) (k . :uniform)) '((p . 2)) '((k . 7)))
