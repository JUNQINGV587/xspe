;; A field of a state register committed from a temporary another commit of the instruction reads again (pinned:
;; gen.lisp computes a repeated subplan once, as MOVS's N and C with a rotated immediate, both its bit 31): the
;; commit works on a copy of it, so the next one reads the value (src/rec/emit.lisp, REC-STATE-FIELD-OUT). Two
;; commits of one pinned temporary, then one of a temporary no other reads, which is shifted in place; their
;; forms decoded with x86-decode, and which of them write the temporary.
(in-package :rec)

(defvar *names* (let ((v (make-array isa.x86::+x86-forms+ :initial-element nil)))
                  (dolist (f (x86-form-list) v) (setf (aref v (x86f-index f)) (x86f-name f)))))
(defvar *reg-names* '("rax" "rcx" "rdx" "rbx" "rsp" "rbp" "rsi" "rdi" "r8" "r9" "r10" "r11" "r12" "r13" "r14" "r15"))

(defun decoded (start end)
  "the forms of the bytes of *rec-code* from START to END: ((name reg rm mem) ...)"
  (let ((x (make-x86-insn)) (p start) (out nil))
    (loop while (< p end)
          do (let ((f (x86-decode *rec-code* p x)))
               (when (< f 0) (push (list :bad (aref *rec-code* p)) out) (return))
               (push (list (aref *names* f) (x86i-reg x) (x86i-rm x) (x86i-mem x)) out)
               (setq p (+ p (x86i-len x)))))
    (nreverse out)))

(defun dest (d)
  "the general register the decoded form D writes: an r/m form's r/m (AND, SAL, MOV r/m64 r64), MOV r64 r/m64's reg;
   nil for one that writes guest state ([mem])"
  (let ((n (symbol-name (first d))))
    (cond ((= (fourth d) 1) nil)
          ((member n '("MOV.R64.R/M64" "MOV.R32.R/M32") :test #'string=) (second d))
          (t (third d)))))

(defun commit (what r pos)
  (let ((start *rec-pos*))
    (rec-state-field-out 64 pos 1 r 0)
    (let ((forms (decoded start *rec-pos*)))
      (format t "~A, bit ~D:~{ ~(~A~)~}; writes ~A: ~A~%" what pos
              (mapcar (lambda (d) (cond ((eq (car d) :bad) "BAD")
                                        ((dest d) (format nil "~A->~A" (first d) (nth (dest d) *reg-names*)))
                                        (t (format nil "~A->[state]" (first d)))))
                      forms)
              (nth r *reg-names*) (if (some (lambda (d) (eql (dest d) r)) forms) "yes" "no")))))

(setq *rec-pos* 0)
(rec-begin-insn)
(let ((r (rec-temp)))
  (rec-pin r)
  (commit "a pinned temporary, the first commit" r 31)
  (commit "the same temporary, the second commit" r 29)
  (rec-unpin r)
  (commit "a temporary no other commit reads" r 28))
