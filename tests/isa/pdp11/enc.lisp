;;;; enc.lisp - the PDP-11 host role: every encoder against the assembler, and the timing tables' prices.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each encoder (enc.lisp) with its fields set to a pattern gives the
;;;; encoding's match bits with the fields in place. The prices
;;;; (cost.lisp) of a few rows per model, in ns, "-" without a fact
;;;; ([PDP11PH] (1979) Appendix B, [LSI11PH], [PDP1145H] and [KDJ11AUG]
;;;; for the LSI-11, the 11/45 and the J-11): the 11/34A's ADD X(R),Y(R)
;;;; is 2.57 + 3.10 + 2.03 usec; the 11/70's is 0.60 + 0.60 + 1.20, where
;;;; the handbook's worked example of 2.55 is PC-relative (its note C adds
;;;; 0.15 for a DST of R7, not added here, cost.lisp); the LSI-11's is
;;;; 4.20 + 4.90 + 4.20; the J-11's 1068 + 1335 + 267 ns. A model's table
;;;; prices an instruction it lacks too (the LSI-11's MUL is the KEV11's).

(in-package :isa.pdp11)

(defvar *enc-wrong* 0)
(defvar *enc-done* 0)

(dolist (m (pdp11-models))
  (dolist (i (isa-insn-list (pdp11-model-isa m)))
    (let* ((vals (mapcar (lambda (f) (ldb (byte (third f) 0) #o52525)) (insn-fields i)))
           (w (apply (symbol-function (pdp11-encoder-name (insn-name i))) vals))
           (spec (logior (insn-match i)
                         (reduce #'logior (mapcar (lambda (f v) (ash v (second f))) (insn-fields i) vals)
                                 :initial-value 0))))
      (incf *enc-done*)
      (unless (= w spec)
        (incf *enc-wrong*)
        (format t "~(~A ~A~): ~6,'0O, want ~6,'0O~%" m (insn-name i) w spec)))))
(format t "~D encoders checked, ~D wrong~%" *enc-done* *enc-wrong*)

(dolist (m (pdp11-models))
  (format t "~(~8A~) add ~A add 6,6 ~A movb ~A br ~A/~A jsr ~A mul ~A~%"
          m (or (pdp11-insn-cost-units m 'add) "-") (or (pdp11-insn-time m 'add :src 6 :dst 6) "-")
          (or (pdp11-insn-cost-units m 'movb) "-") (or (pdp11-insn-time m 'br) "-")
          (or (pdp11-insn-time m 'br :taken nil) "-")
          (or (pdp11-insn-cost-units m 'jsr) "-") (or (pdp11-insn-cost-units m 'mul) "-")))
