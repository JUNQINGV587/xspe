;;;; Wasm binary integer operations on register hosts, checked against the stack interpreter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isel)

;; At a known depth the two inputs are fixed registers. The result replaces the deeper one.
;; Use the same numeric production as DEFINSN and leave the actual stack update to the guest.
(defun check-wasm-binop (host name depth)
  (let* ((row (gethash name isa.wasm::*by-name*))
         (effect (isa.wasm::wasm-number (fifth row)))
         (base (- depth 2))
         (args (list `(:reg ,base) `(:reg ,(1+ base))))
         (body (sublis (pairlis (second effect) args) (let-inline (third effect))))
         (insn (find-insn 'isa.wasm:wasm (intern (string-upcase name) :isa.wasm)))
         (*uwidth-leaf* (lambda (x) (when (member x args :test #'equal) 64)))
         (memo (make-hash-table :test 'equal)))
    (with-isel-host (host)
      (let ((plan (nth-value 1 (cover (simp body) :i64 nil memo)))
            (sp (nth-value 1 (cover (1- depth) :i64 nil memo))))
        (unless (and plan sp) (error "no cover for ~A at depth ~D" name depth))
        (multiple-value-bind (ok applied)
            (verify-plans insn (list (cons `(:gpr ,base) plan) (cons '(:slot isa.wasm::sp 32) sp)) 16
                          :host host :slots '((isa.wasm::sp . 32)) :registers depth
                          :slot-value (lambda (slot value) (declare (ignore slot value)) depth))
          (unless (= ok applied 16)
            (error "~A at depth ~D: ~D of ~D samples held" name depth ok applied)))))))

(dolist (key '(:a64 :ppc :x86))
  (let ((host (isel-host key)))
    (dolist (name '("i64.add" "i64.sub" "i64.and" "i64.or" "i64.xor"))
      (dolist (depth '(2 5)) (check-wasm-binop host name depth)))))
