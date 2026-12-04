;;;; host.lisp - the Alpha host role: every encoder against its table entry and binutils' words, alpha-emit32, the latencies and prices.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (1) each table entry's encoder (enc.lisp) gives its match word with
;;;; its fields all 0 and all 1; (2) the encoders give the words binutils'
;;;; gas assembled (enc.lisp's test, *binutils-words*, repeated here for
;;;; the encoders); (3) alpha-emit32 writes little-endian; (4) per model
;;;; the latencies (lat.lisp's facts) and the prices (cost.lisp) of a few
;;;; instructions.

(in-package :isa.alpha)

(defun fields-mask (i)
  (let ((v 0))
    (loop for (nil pos width) in (insn-fields i) do (setq v (dpb -1 (byte width pos) v)))
    v))

(defparameter *host-words*
  ;; (word form) from binutils 2.44's ld/testsuite/ld-alpha/tlsbin.dd and
  ;; tlspic.dd and gas/testsuite/gas/alpha/unop.d [BINUTILS]
  '((#x42000400 (addq 16 0 0)) (#x43c2141e (addq.i 30 #x10 30)) (#x43c2153e (subq.i 30 #x10 30))
    (#x47e00409 (or 31 0 9)) (#x6b5b4000 (jsr 26 27 0)) (#x6bfa8001 (ret 31 26 1))
    (#x221d8040 (lda 16 29 -32704)) (#x27ba0002 (ldah 29 26 2)) (#xa61d8008 (ldq 16 29 -32760))
    (#xb53e0008 (stq 9 30 8)) (#x0000009e (call_pal #x9e)) (#x2ffe0000 (ldq_u 31 30 0))))

(let ((n 0) (bad 0) (seen nil))
  (dolist (m (alpha-models))
    (dolist (i (isa-insn-list (alpha-model-isa m)))
      (unless (member (insn-name i) seen)
        (push (insn-name i) seen)
        (incf n)
        (let ((f (symbol-function (alpha-encoder-name (insn-name i)))))
          (unless (and (= (apply f (mapcar (lambda (x) (declare (ignore x)) 0) (insn-fields i))) (insn-match i))
                       (= (apply f (mapcar (lambda (x) (declare (ignore x)) -1) (insn-fields i)))
                          (logior (insn-match i) (fields-mask i))))
            (incf bad)
            (format t "~(~A~): the encoder is wrong~%" (insn-name i)))))))
  (loop for (w form) in *host-words*
        do (incf n)
           (let ((got (apply (symbol-function (alpha-encoder-name (first form))) (rest form))))
             (unless (= got w)
               (incf bad)
               (format t "~(~A~): ~8,'0X, binutils ~8,'0X~%" form got w))))
  (format t "~D encoders and binutils words, ~D wrong~%" n bad)
  (incf *checks* n) (incf *fails* bad))

(let ((code (make-array 16384 :element-type '(unsigned-byte 8) :initial-element 0)))
  (want :all "alpha-emit32 returns pos + 4" (alpha-emit32 code 8 #x6bfa8001) 12)
  (want :all "alpha-emit32 little-endian" (logior (aref code 8) (ash (aref code 9) 8) (ash (aref code 10) 16)
                                                  (ash (aref code 11) 24))
        #x6bfa8001)
  (want :all "alpha-emit32 byte 0" (aref code 8) 1))

(dolist (m (alpha-models))
  (format t "~(~5A~) cycles:~{ ~(~A~) ~@[~D~]~}~%" m
          (loop for name in '(addq sll cmoveq mulq umulh ldq stq beq ret addt divt/sud sqrtt ctpop perr ftoit)
                append (list name (alpha-insn-cycles m name))))
  (format t "~(~5A~) prices:~{ ~(~A~) ~@[~D~]~}~%" m
          (loop for name in '(addq sll mulq ldq stq beq addt divt sqrtt)
                append (list name (alpha-insn-cost-units m name)))))
(summary)
